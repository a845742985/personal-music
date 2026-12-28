#!/usr/bin/env python3
"""Validate a CycloneDX 1.5 SBOM against pinned CycloneDX specification 1.5 schemas.

Requires the optional third-party package jsonschema (tested with 4.26.0).
The generator itself remains stdlib-only. The schema files are pinned by
URL, git commit and SHA-256; pass --fetch to download them into --schema-dir.
"""
import argparse
import hashlib
import json
import sys
import tempfile
import urllib.request
import warnings
from pathlib import Path

warnings.filterwarnings('ignore', category=DeprecationWarning)

SPEC_TAG = '1.5'
SPEC_COMMIT = 'c320fc0f0b46873864927d9d5684eea7ba439728'
PINNED_SCHEMAS = {
    'bom-1.5.schema.json': '067f7824b08653839ea050ae9e09ca48375eadc2652b0e2a299476e7db90335b',
    'spdx.schema.json': '4f6e2b05c05d26a4f2dc5879fbc2fca94b0a28db46289d0c51345621b71cfbfc',
    'jsf-0.82.schema.json': '8bae002c25e723db7ee1f26afde680ae1a2b1a8f6b4b4b0fd65dc3becb090aae',
}
BASE_URL = 'https://raw.githubusercontent.com/CycloneDX/specification/' + SPEC_COMMIT + '/schema/'


def sha256_file(path):
    digest = hashlib.sha256()
    with open(path, 'rb') as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b''):
            digest.update(chunk)
    return digest.hexdigest()


def ensure_schemas(schema_dir, fetch):
    schema_dir.mkdir(parents=True, exist_ok=True)
    paths = {}
    for name, expected in PINNED_SCHEMAS.items():
        path = schema_dir / name
        if not path.is_file():
            if not fetch:
                raise RuntimeError('缺少 schema 文件：' + str(path) + '；可加 --fetch 按固定 commit 下载（需网络）')
            with urllib.request.urlopen(BASE_URL + name, timeout=30) as response:
                data = response.read()
            path.write_bytes(data)
        actual = sha256_file(path)
        if actual != expected:
            raise RuntimeError('schema SHA-256 不匹配：' + name + ' 实际 ' + actual + '，期望 ' + expected + '（请删除损坏/过期缓存后重试）')
        paths[name] = path
    return paths


def main(argv=None):
    repo_root = Path(__file__).resolve().parents[3]
    parser = argparse.ArgumentParser(description='Validate docs/release/sbom.cdx.json with pinned CycloneDX 1.5 schemas.')
    parser.add_argument('--sbom', type=Path, default=repo_root / 'docs' / 'release' / 'sbom.cdx.json')
    parser.add_argument('--schema-dir', type=Path, default=Path(tempfile.gettempdir()) / 'pm-cdx15-schema')
    parser.add_argument('--fetch', action='store_true', help='download missing schemas from the pinned commit (network required)')
    args = parser.parse_args(argv)
    try:
        schema_paths = ensure_schemas(args.schema_dir.expanduser(), args.fetch)
    except Exception as exc:
        print('[ERROR] ' + str(exc), file=sys.stderr)
        return 2
    for name, path in sorted(schema_paths.items()):
        print('schema ' + name + ' sha256=' + sha256_file(path))
    try:
        import jsonschema
    except ImportError:
        print('[ERROR] 缺少 jsonschema；例如：python -m pip install --target <临时目录> jsonschema 后把该目录加入 PYTHONPATH', file=sys.stderr)
        return 2
    from jsonschema import RefResolver
    base = args.schema_dir.expanduser().resolve()
    schema = json.loads((base / 'bom-1.5.schema.json').read_text(encoding='utf-8'))
    spdx = json.loads((base / 'spdx.schema.json').read_text(encoding='utf-8'))
    jsf = json.loads((base / 'jsf-0.82.schema.json').read_text(encoding='utf-8'))
    store = {
        'http://cyclonedx.org/schema/spdx.schema.json': spdx,
        'http://cyclonedx.org/schema/jsf-0.82.schema.json': jsf,
        (base / 'spdx.schema.json').as_uri(): spdx,
        (base / 'jsf-0.82.schema.json').as_uri(): jsf,
        (base / 'bom-1.5.schema.json').as_uri(): schema,
    }
    try:
        instance = json.loads(args.sbom.read_text(encoding='utf-8'))
    except Exception as exc:
        print('[ERROR] SBOM JSON 读取失败：' + str(exc), file=sys.stderr)
        return 2
    with warnings.catch_warnings():
        warnings.simplefilter('ignore')
        resolver = RefResolver(base_uri=base.as_uri() + '/', referrer=schema, store=store)
        validator = jsonschema.validators.validator_for(schema)(schema, resolver=resolver)
        errors = sorted(validator.iter_errors(instance), key=lambda error: list(error.absolute_path))
    print('cyclonedx_spec_tag=' + SPEC_TAG)
    print('cyclonedx_spec_commit=' + SPEC_COMMIT)
    print('jsonschema_version=' + jsonschema.__version__)
    print('schema_draft=' + str(schema.get('$schema')))
    print('spdx_schema_comment=' + str(spdx.get('$comment')))
    print('validation_errors=' + str(len(errors)))
    for error in errors[:20]:
        location = '/'.join(str(part) for part in error.absolute_path) or '<root>'
        print(' - ' + location + ': ' + error.message[:400])
    return 1 if errors else 0


if __name__ == '__main__':
    sys.exit(main())
