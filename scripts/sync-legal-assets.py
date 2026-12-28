#!/usr/bin/env python3
"""Copy the offline legal assets into the PC app and verify they are in sync.

Sources (never edited by this script):
  docs/release/legal/{learning,disclaimer,privacy,licenses}.md
  docs/release/THIRD_PARTY_NOTICES.md
Targets:
  apps/pc/assets/legal/<same file name>
  apps/pc/pubspec.yaml `flutter.assets` entries

Usage (stdlib Python 3 only, no network):
  python scripts/sync-legal-assets.py           # copy + update pubspec
  python scripts/sync-legal-assets.py --check   # exit 1 on drift, no writes
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
PC_ROOT = REPO_ROOT / 'apps' / 'pc'
TARGET_DIR = PC_ROOT / 'assets' / 'legal'
PUBSPEC = PC_ROOT / 'pubspec.yaml'

SOURCES = [
    REPO_ROOT / 'docs' / 'release' / 'legal' / 'learning.md',
    REPO_ROOT / 'docs' / 'release' / 'legal' / 'disclaimer.md',
    REPO_ROOT / 'docs' / 'release' / 'legal' / 'privacy.md',
    REPO_ROOT / 'docs' / 'release' / 'legal' / 'licenses.md',
    REPO_ROOT / 'docs' / 'release' / 'THIRD_PARTY_NOTICES.md',
]


def asset_path(name: str) -> str:
    return f'assets/legal/{name}'


def desired_entries() -> list[str]:
    return [asset_path(source.name) for source in SOURCES]


def pubspec_missing_entries(lines: list[str]) -> list[str]:
    """Return desired asset entries that are not listed under flutter.assets."""
    text = ''.join(lines)
    missing = []
    for entry in desired_entries():
        # Accept `- assets/legal/foo.md` with any surrounding whitespace/comment.
        if f'- {entry}' not in text and f"- '{entry}'" not in text and f'- "{entry}"' not in text:
            missing.append(entry)
    return missing


def _indent(line: str) -> int:
    return len(line) - len(line.lstrip(' '))


def _is_top_level_key(line: str) -> bool:
    stripped = line.strip()
    return bool(stripped) and not stripped.startswith('#') and _indent(line) == 0 and ':' in stripped


def add_assets_to_pubspec(lines: list[str]) -> list[str]:
    """Insert missing asset entries under flutter.assets, preserving the rest."""
    missing = pubspec_missing_entries(lines)
    if not missing:
        return lines
    # Find the top-level `flutter:` block.
    flutter_start = next((i for i, line in enumerate(lines) if line.rstrip() == 'flutter:'), None)
    if flutter_start is None:
        raise SystemExit(f'pubspec has no top-level flutter: block: {PUBSPEC}')
    flutter_end = len(lines)
    for i in range(flutter_start + 1, len(lines)):
        if _is_top_level_key(lines[i]):
            flutter_end = i
            break
    assets_index = next(
        (i for i in range(flutter_start + 1, flutter_end) if lines[i].strip() == 'assets:'),
        None,
    )
    if assets_index is None:
        # Append an assets block at the end of the flutter block.
        insert_at = flutter_end
        while insert_at > flutter_start + 1 and not lines[insert_at - 1].strip():
            insert_at -= 1
        new_lines = ['  assets:'] + [f'    - {entry}' for entry in missing]
        if insert_at > 0 and lines[insert_at - 1].strip():
            new_lines = [''] + new_lines
        return lines[:insert_at] + new_lines + lines[insert_at:]
    # Find the end of the assets list (next line at <= the assets indent).
    list_end = assets_index + 1
    while list_end < flutter_end:
        stripped = lines[list_end].strip()
        if stripped and not stripped.startswith('#') and _indent(lines[list_end]) <= 2:
            break
        list_end += 1
    insert_at = list_end
    # Keep the insertion directly after the last list item, before blank lines.
    while insert_at > assets_index + 1 and not lines[insert_at - 1].strip():
        insert_at -= 1
    additions = [f'    - {entry}' for entry in missing]
    return lines[:insert_at] + additions + lines[insert_at:]


def check() -> int:
    failures: list[str] = []
    for source in SOURCES:
        target = TARGET_DIR / source.name
        if not source.is_file():
            failures.append(f'missing source: {source.relative_to(REPO_ROOT)}')
            continue
        if not target.is_file():
            failures.append(f'missing asset: {target.relative_to(REPO_ROOT)}')
            continue
        if source.read_bytes() != target.read_bytes():
            failures.append(
                f'drift: {target.relative_to(REPO_ROOT)} != {source.relative_to(REPO_ROOT)}'
            )
    pubspec_lines = PUBSPEC.read_text(encoding='utf-8').splitlines(keepends=True)
    for entry in pubspec_missing_entries(pubspec_lines):
        failures.append(f'pubspec.yaml flutter.assets is missing: {entry}')
    if failures:
        print('legal assets are out of sync:')
        for failure in failures:
            print(f'  - {failure}')
        print('run: python scripts/sync-legal-assets.py')
        return 1
    print(f'legal assets in sync: {len(SOURCES)} files + pubspec entries')
    return 0


def sync() -> int:
    TARGET_DIR.mkdir(parents=True, exist_ok=True)
    changed = 0
    for source in SOURCES:
        if not source.is_file():
            print(f'error: missing source {source}', file=sys.stderr)
            return 1
        target = TARGET_DIR / source.name
        data = source.read_bytes()
        if target.is_file() and target.read_bytes() == data:
            print(f'unchanged {target.relative_to(REPO_ROOT)}')
            continue
        target.write_bytes(data)
        changed += 1
        print(f'copied {source.relative_to(REPO_ROOT)} -> {target.relative_to(REPO_ROOT)}')
    pubspec_lines = PUBSPEC.read_text(encoding='utf-8').splitlines(keepends=True)
    updated = add_assets_to_pubspec(pubspec_lines)
    if updated != pubspec_lines:
        PUBSPEC.write_text(''.join(updated), encoding='utf-8', newline='')
        print(f'updated {PUBSPEC.relative_to(REPO_ROOT)}')
    else:
        print('pubspec.yaml assets already list every legal asset')
    print(f'legal assets synced: {changed} file(s) copied')
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true', help='verify only; exit 1 on drift')
    args = parser.parse_args(argv)
    if args.check:
        return check()
    return sync()


if __name__ == '__main__':
    raise SystemExit(main())
