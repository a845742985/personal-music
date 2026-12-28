#!/usr/bin/env python3
"""Validate the A5 per-component license-text bundle against an SBOM.

Checks (stdlib only, no network):
  * manifest.json exists and is a pc-release license manifest;
  * manifest.components and SBOM.components match one-to-one by bomRef,
    name and version; the bound SBOM serialNumber matches;
  * every file listed in the manifest exists, is non-empty, matches its
    recorded byte size and SHA-256, and no unlisted/extra file exists;
  * every component has at least one license-role file and is not UNRESOLVED;
  * totals match; paths are relative and contain no traversal segments.

Usage:
  python docs/release/tools/validate_license_texts.py ^
      --sbom docs/release/sbom.cdx.json ^
      --license-texts docs/release/license-texts
Exit code: 0 pass, 1 validation errors, 2 unreadable input.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with open(path, 'rb') as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b''):
            digest.update(chunk)
    return digest.hexdigest()


def load_json(path: Path):
    return json.loads(path.read_text(encoding='utf-8-sig'))


def safe_relative(value: object) -> bool:
    if not isinstance(value, str) or not value:
        return False
    if value.startswith('/') or value.startswith('\\'):
        return False
    if len(value) >= 2 and value[1] == ':':
        return False
    parts = value.replace('\\', '/').split('/')
    return all(part not in ('', '.', '..') for part in parts)


def main(argv=None) -> int:
    repo_root = Path(__file__).resolve().parents[3]
    parser = argparse.ArgumentParser(description='Validate docs/release/license-texts against the SBOM.')
    parser.add_argument('--sbom', type=Path, default=repo_root / 'docs' / 'release' / 'sbom.cdx.json')
    parser.add_argument('--license-texts', type=Path, default=repo_root / 'docs' / 'release' / 'license-texts')
    parser.add_argument('--manifest', type=Path, default=None, help='manifest path (default: <license-texts>/manifest.json)')
    args = parser.parse_args(argv)

    bundle_dir = args.license_texts.expanduser().resolve()
    manifest_path = args.manifest.expanduser().resolve() if args.manifest else bundle_dir / 'manifest.json'
    errors: list[str] = []
    if not bundle_dir.is_dir():
        print('[ERROR] license-texts directory not found: ' + str(bundle_dir), file=sys.stderr)
        return 2
    if not manifest_path.is_file():
        print('[ERROR] manifest not found: ' + str(manifest_path), file=sys.stderr)
        return 2
    try:
        manifest = load_json(manifest_path)
        sbom = load_json(args.sbom.expanduser().resolve())
    except Exception as exc:
        print('[ERROR] cannot read JSON input: ' + str(exc), file=sys.stderr)
        return 2

    if not isinstance(manifest, dict) or not isinstance(sbom, dict):
        print('[ERROR] manifest/SBOM root is not a JSON object', file=sys.stderr)
        return 2
    if manifest.get('schemaVersion') != '1.0':
        errors.append('manifest.schemaVersion must be 1.0')
    scope = manifest.get('scope')
    if not isinstance(scope, dict) or scope.get('mode') != 'pc-release':
        errors.append('manifest.scope.mode must be pc-release')
    sbom_components = sbom.get('components')
    if not isinstance(sbom_components, list):
        print('[ERROR] SBOM has no components array', file=sys.stderr)
        return 2
    manifest_components = manifest.get('components')
    if not isinstance(manifest_components, list):
        print('[ERROR] manifest has no components array', file=sys.stderr)
        return 2
    manifest_sbom = manifest.get('sbom') or {}
    if str(manifest_sbom.get('serialNumber', '')) != str(sbom.get('serialNumber', '')):
        errors.append('manifest.sbom.serialNumber does not match SBOM serialNumber')
    if int(manifest_sbom.get('componentCount', -1)) != len(sbom_components):
        errors.append('manifest.sbom.componentCount does not match SBOM components count')

    sbom_by_ref: dict[str, dict] = {}
    for item in sbom_components:
        ref = str(item.get('bom-ref', ''))
        if not ref:
            errors.append('SBOM component without bom-ref: ' + str(item.get('name')))
            continue
        if ref in sbom_by_ref:
            errors.append('duplicate SBOM bom-ref: ' + ref)
        sbom_by_ref[ref] = item
    manifest_by_ref: dict[str, dict] = {}
    for entry in manifest_components:
        ref = str(entry.get('bomRef', ''))
        if not ref:
            errors.append('manifest component without bomRef: ' + str(entry.get('name')))
            continue
        if ref in manifest_by_ref:
            errors.append('duplicate manifest bomRef: ' + ref)
        manifest_by_ref[ref] = entry
    missing_in_manifest = sorted(set(sbom_by_ref) - set(manifest_by_ref))
    extra_in_manifest = sorted(set(manifest_by_ref) - set(sbom_by_ref))
    if missing_in_manifest:
        errors.append('SBOM components missing from manifest: ' + ', '.join(missing_in_manifest))
    if extra_in_manifest:
        errors.append('manifest components not in SBOM: ' + ', '.join(extra_in_manifest))

    listed_files: dict[str, dict] = {}
    total_files = 0
    total_bytes = 0
    fallback_components = 0
    missing_components = 0
    nested_files = 0
    nested_components = 0
    for entry in manifest_components:
        ref = str(entry.get('bomRef', ''))
        sbom_item = sbom_by_ref.get(ref)
        name = str(entry.get('name', ''))
        version = str(entry.get('version', ''))
        label = name + '@' + version
        if sbom_item is not None:
            if str(sbom_item.get('name')) != name or str(sbom_item.get('version')) != version:
                errors.append('manifest/SBOM name or version mismatch for ' + ref)
        else:
            errors.append('manifest component not in SBOM: ' + ref)
        directory = entry.get('directory', '')
        if not safe_relative(directory):
            errors.append('unsafe manifest component directory for ' + label + ': ' + str(directory))
        if entry.get('licenseStatus') == 'UNRESOLVED':
            errors.append('UNRESOLVED component in license bundle: ' + label)
        files = entry.get('files')
        if not isinstance(files, list):
            errors.append('files is not an array for ' + label)
            continue
        if not files:
            errors.append('empty license package: ' + label)
            missing_components += 1
            continue
        if not any(str(item.get('role')) == 'license' for item in files if isinstance(item, dict)):
            errors.append('no license-role file in package: ' + label)
        if any(isinstance(item, dict) and item.get('nested') is True for item in files):
            nested_components += 1
        if entry.get('fallback'):
            fallback_components += 1
            for item in files:
                if not isinstance(item, dict):
                    continue
                if item.get('origin') == 'canonical-license-fallback' and not item.get('fallbackSource'):
                    errors.append('fallback file lacks fallbackSource: ' + label)
        for item in files:
            if not isinstance(item, dict):
                errors.append('non-object file entry in ' + label)
                continue
            if item.get('nested') is True:
                nested_files += 1
            rel = item.get('path')
            if not safe_relative(rel):
                errors.append('unsafe file path in ' + label + ': ' + str(rel))
                continue
            rel_str = str(rel)
            if not rel_str.startswith(str(directory).rstrip('/') + '/'):
                errors.append('file path is outside its component directory: ' + rel_str)
            elif item.get('nested') is True and '/' not in rel_str[len(str(directory).rstrip('/')) + 1:]:
                errors.append('nested flag on a top-level file: ' + rel_str)
            if rel_str in listed_files:
                errors.append('duplicate file path in manifest: ' + rel_str)
                continue
            listed_files[rel_str] = item
            full = bundle_dir / Path(rel_str)
            if not full.is_file():
                errors.append('missing license file: ' + rel_str)
                continue
            actual_bytes = full.stat().st_size
            if actual_bytes <= 0:
                errors.append('empty license file: ' + rel_str)
            if int(item.get('bytes', -1)) != actual_bytes:
                errors.append('byte size mismatch for ' + rel_str + ': manifest ' + str(item.get('bytes')) + ', disk ' + str(actual_bytes))
            actual_sha = sha256_file(full)
            if str(item.get('sha256', '')) != actual_sha:
                errors.append('sha256 mismatch for ' + rel_str)
            for key in ('sourceRef', 'fallbackSource'):
                value = item.get(key)
                if value is not None and (not isinstance(value, str) or value.startswith('/') or (len(value) >= 2 and value[1] == ':')):
                    errors.append('absolute or invalid ' + key + ' for ' + rel_str)
            total_files += 1
            total_bytes += actual_bytes

    actual_files: set[str] = set()
    if bundle_dir.is_dir():
        for path in bundle_dir.rglob('*'):
            if not path.is_file():
                continue
            rel = path.relative_to(bundle_dir).as_posix()
            if rel == 'manifest.json':
                continue
            actual_files.add(rel)
    missing_on_disk = sorted(set(listed_files) - actual_files)
    extra_on_disk = sorted(actual_files - set(listed_files))
    if missing_on_disk:
        errors.append('listed files missing on disk: ' + ', '.join(missing_on_disk[:20]) + (' ...' if len(missing_on_disk) > 20 else ''))
    if extra_on_disk:
        errors.append('unlisted files on disk: ' + ', '.join(extra_on_disk[:20]) + (' ...' if len(extra_on_disk) > 20 else ''))

    totals = manifest.get('totals') or {}
    if int(totals.get('components', -1)) != len(manifest_components):
        errors.append('totals.components does not match manifest component count')
    if int(totals.get('files', -1)) != total_files:
        errors.append('totals.files does not match validated file count')
    if int(totals.get('bytes', -1)) != total_bytes:
        errors.append('totals.bytes does not match validated byte count')
    if int(totals.get('fallbackComponents', -1)) != fallback_components:
        errors.append('totals.fallbackComponents does not match components marked fallback')
    if int(totals.get('nestedFiles', -1)) != nested_files:
        errors.append('totals.nestedFiles does not match files marked nested')
    if int(totals.get('nestedComponents', -1)) != nested_components:
        errors.append('totals.nestedComponents does not match components with nested files')
    if int(totals.get('missingComponents', -1)) != 0 or missing_components:
        errors.append('manifest reports missing/empty license packages')

    print('sbom_components=' + str(len(sbom_components)))
    print('manifest_components=' + str(len(manifest_components)))
    print('files=' + str(total_files))
    print('bytes=' + str(total_bytes))
    print('nested_files=' + str(nested_files))
    print('nested_components=' + str(nested_components))
    print('fallback_components=' + str(fallback_components))
    print('missing_components=' + str(missing_components))
    print('validation_errors=' + str(len(errors)))
    for error in errors:
        print(' - ' + error)
    return 1 if errors else 0


if __name__ == '__main__':
    sys.exit(main())
