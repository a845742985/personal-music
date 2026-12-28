#!/usr/bin/env python3
# -*- coding: utf-8 -*-
'''Generate release compliance materials for personal-music (S5-02 / C2 / A5).

Default scope is the PC release scope (Windows x64): the runtime Dart dependency
graph of apps/pc, the normal Rust dependency graph of apps/pc/rust (pm_bridge,
the crate actually built by cargokit) and the PC FFmpeg sidecar. Dev/test/build
dependencies and Android/App artifacts are not part of the release scope.
`--scope full` reproduces the older lockfile-wide audit scope (not a release
scope) and must be written to a different output directory.

Reads locked dependency manifests, local dependency caches and (for release
scope) the dependency graphs produced by `flutter pub deps --json` and
`cargo metadata` for the Windows target. The generator never accesses the
network itself; `--dart-deps-json` / `--cargo-metadata-json` can supply
pre-generated graphs for offline, reproducible runs.

Outputs deterministic, UTF-8, stdlib-only artifacts:
  <out-dir>/THIRD_PARTY_NOTICES.md
  <out-dir>/sbom.cdx.json  (CycloneDX 1.5)
  <out-dir>/license-texts/<ecosystem>/<name>@<version>/... + manifest.json
  (the license-texts directory is generated for release scope only)

Environment tested: Python 3.12 on Windows; paths default to the project toolchain layout.
'''
from __future__ import annotations

import argparse
import datetime
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import uuid
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Iterable, Optional
from urllib.parse import quote as urlquote

GENERATOR_NAME = 'generate-release-compliance.py'
GENERATOR_VERSION = '2.1.0'
PROJECT_NAME = 'personal-music'
REPO_URL = 'https://github.com/a845742985/personal-music'
RELEASES_API_URL = REPO_URL + '/releases/latest'
LICENSE_HOLDER = 'a845742985'
UNRESOLVED = 'UNRESOLVED'

DEFAULT_PUB_CACHE = Path('D:/toolchains/cache/pub/hosted/pub.dev')
DEFAULT_CARGO_REGISTRY = Path('D:/toolchains/rust/cargo/registry/src')
DEFAULT_FFMPEG_COMPLIANCE_DIR = Path('D:/toolchains/ffmpeg-sidecar/compliance')
DEFAULT_RUSTUP_HOME = Path('D:/toolchains/rust/rustup')
DEFAULT_FLUTTER_ROOTS = (
    Path('D:/toolchains/flutter/flutter'),
    Path('D:/toolchains/flutter'),
)
DEFAULT_RELEASE_DART_DIR = 'apps/pc'
DEFAULT_RELEASE_CARGO_MANIFEST = 'apps/pc/rust/Cargo.toml'
RELEASE_TARGET = 'x86_64-pc-windows-msvc'
SCOPE_RELEASE = 'release'
SCOPE_FULL = 'full'
RELEASE_SCOPE_LABEL = 'PC release (Windows x64)'
FULL_SCOPE_LABEL = 'full lockfile audit (not a release scope)'
LEGAL_CORE_PREFIXES = ('LICENSE', 'COPYING', 'UNLICENSE')
LEGAL_COMPANION_PREFIXES = ('NOTICE', 'AUTHORS', 'PATENTS', 'COPYRIGHT')
NESTED_LEGAL_NAME_RE = re.compile(
    r'^(?:LICENSE|COPYING|UNLICENSE|NOTICE|AUTHORS|PATENTS|COPYRIGHT)|licen[sc]e',
    re.IGNORECASE,
)
MAX_NESTED_LEGAL_FILE_BYTES = 8 * 1024 * 1024
MAX_NESTED_LEGAL_FILES_PER_COMPONENT = 64
MAX_NESTED_SCAN_DEPTH = 16
CANONICAL_FALLBACK_LICENSE_IDS = ('Apache-2.0', 'MIT')
LICENSE_TEXTS_DIRNAME = 'license-texts'
LICENSE_MANIFEST_NAME = 'manifest.json'
LICENSE_TEXT_MANIFEST_SCHEMA = '1.0'

WORKSPACE_ROOTS = ('apps', 'packages', 'services', 'plugins', 'native')
PRUNE_DIR_NAMES = {
    '.git', '.dart_tool', '.gradle', '.idea', '.symlinks', 'node_modules',
    '__pycache__', 'build', 'target', 'ephemeral',
}

LICENSE_ORDER = (
    '0BSD', 'Apache-2.0', 'BSD-2-Clause', 'BSD-3-Clause', 'BSL-1.0',
    'CC0-1.0', 'CC-BY-4.0', 'ISC', 'MIT', 'MPL-2.0', 'OFL-1.1',
    'Unicode-3.0', 'Unicode-DFS-2016', 'Unlicense', 'WTFPL', 'Zlib',
)

# Pinned CycloneDX 1.5 schema (specification tag 1.5, commit c320fc0f0b46873864927d9d5684eea7ba439728;
# spdx.schema.json v1.0-3.21) does not include newer SPDX ids such as Unicode-3.0 in license.id enums.
CDX15_NON_ENUM_LICENSE_IDS = frozenset({'Unicode-3.0'})
FFMPEG_SOURCE_URL_TEMPLATE = 'https://ffmpeg.org/releases/ffmpeg-{version}.tar.xz'

GPLISH_RE = re.compile(
    r'\b(?:A?L?G?PL(?:[- ]?[0-9][A-Za-z0-9.+-]*)?|SSPL|EUPL|CeCILL|GNU (?:Lesser |Affero )?General Public License|nonfree|non-free)\b',
    re.IGNORECASE,
)
MPLISH_RE = re.compile(r'\b(?:MPL|EPL|CDDL|CPL|OSL|CC-BY-SA|SSPL)[- ]?[0-9A-Za-z.]*\b', re.IGNORECASE)
RAW_COPYLEFT_PATTERNS = (
    ('GPL-family license text', re.compile(r'\bGNU\s+(?:Lesser\s+|Affero\s+)?General\s+Public\s+License\b', re.IGNORECASE)),
    ('GPL-family identifier mention', re.compile(r'\b(?:AGPL|LGPL|GPL)(?:v?\s?[- ]?\d(?:\.\d)?)?\b', re.IGNORECASE)),
    ('SSPL/BUSL/Commons Clause', re.compile(r'\b(?:SSPL|Server Side Public License|Business Source License|Commons Clause)\b', re.IGNORECASE)),
)
RAW_COPYLEFT_BLOCKING_LABELS = frozenset({'GPL-family license text', 'SSPL/BUSL/Commons Clause'})


@dataclass
class LicenseFile:
    name: str
    size: int
    sha256: str
    detected_ids: list[str]
    notice: str
    path: Optional[Path] = field(default=None, repr=False, compare=False)
    raw_copyleft_hits: list[str] = field(default_factory=list)
    role: str = 'license'
    origin: str = 'component'
    source_ref: str = ''
    nested: bool = False


@dataclass
class Component:
    ecosystem: str  # 'dart' or 'rust'
    source_kind: str  # hosted | sdk | path | registry | local | other
    name: str
    version: str
    scope: str  # third-party | flutter-sdk | first-party
    license_ids: list[str] = field(default_factory=list)
    license_expression: Optional[str] = None
    license_display: str = UNRESOLVED
    license_resolution: str = ''
    license_files: list[LicenseFile] = field(default_factory=list)
    license_files_missing: bool = False
    source_url: str = ''
    cache_rel_dir: str = ''
    purl: Optional[str] = None
    purl_status: str = 'present'
    lockfiles: list[str] = field(default_factory=list)
    lockfile_deps: dict[str, set[str]] = field(default_factory=dict)
    unresolved_reason: Optional[str] = None
    notes: list[str] = field(default_factory=list)
    extra: dict[str, str] = field(default_factory=dict)
    license_guidance: str = ''
    bom_ref: str = ''
    hashes: list[dict[str, str]] = field(default_factory=list)
    bundle_files: list[LicenseFile] = field(default_factory=list)
    bundle_source_category: str = ''
    bundle_source_ref: str = ''
    bundle_fallback: bool = False

    @property
    def unresolved(self) -> bool:
        return self.license_display == UNRESOLVED

    @property
    def group_key(self) -> str:
        return self.source_kind


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with open(path, 'rb') as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b''):
            digest.update(chunk)
    return digest.hexdigest()


def read_text(path: Path) -> str:
    data = path.read_bytes()
    text = data.decode('utf-8-sig', errors='replace')
    return text.replace('\r\n', '\n').replace('\r', '\n')


def rel_posix(path: Path, start: Path) -> str:
    try:
        return path.resolve().relative_to(start.resolve()).as_posix()
    except Exception:
        return path.as_posix()


def display_project_path(path: Path, project_root: Path) -> str:
    """Repository-relative POSIX path for display; never leaks an absolute path."""
    try:
        return path.resolve().relative_to(project_root.resolve()).as_posix()
    except Exception:
        return path.name


def resolve_project_relative(value: Optional[Path], project_root: Path, default_rel: str) -> Path:
    if value is None:
        return (project_root / default_rel).resolve()
    path = value.expanduser()
    if path.is_absolute():
        return path.resolve()
    candidate = (project_root / path)
    if candidate.exists():
        return candidate.resolve()
    return (Path.cwd() / path).resolve()


def fmt_bytes(count: int) -> str:
    return format(count, ',') + ' B'


def first_meaningful_line(text: str, max_len: int = 160) -> str:
    for line in text.splitlines():
        stripped = re.sub(r'\s+', ' ', line).strip()
        if stripped:
            return stripped[:max_len]
    return ''


def copyright_line(text: str, max_len: int = 160) -> str:
    boilerplate = (
        'copyright notice', 'copyright owner', 'copyright holder', 'copyright license',
        'copyright law', 'copyright and permission', 'copyright (c) notice',
    )
    for line in text.splitlines():
        stripped = re.sub(r'\s+', ' ', line).strip()
        if not stripped:
            continue
        lower = stripped.lower()
        if lower.startswith(boilerplate):
            continue
        if re.match(r'^(?:portions\s+)?(?:copyright\b|\u00a9|\(c\))', lower) and (re.search(r'(?:19|20)\d{2}', stripped) or '\u00a9' in stripped):
            return stripped[:max_len]
    return ''


def notice_summary(info: LicenseFile) -> str:
    return info.notice if info.notice else '未找到版权行（需查看源码头/AUTHORS/NOTICE；不得据此推断版权人）'


def scan_raw_copyleft_text(text: str) -> list[str]:
    hits: list[str] = []
    for label, pattern in RAW_COPYLEFT_PATTERNS:
        if pattern.search(text):
            hits.append(label)
    return hits


def md_cell(value: Any, max_len: int = 240) -> str:
    text = '' if value is None else str(value)
    text = text.replace('\r', ' ').replace('\n', ' ')
    text = text.replace('|', chr(92) + '|')
    text = re.sub(r'[ \t]+', ' ', text).strip()
    if len(text) > max_len:
        text = text[: max_len - 1].rstrip() + '\u2026'
    return text


def md_table(headers: list[str], rows: list[list[Any]], max_len: int = 240) -> str:
    out = ['| ' + ' | '.join(headers) + ' |', '| ' + ' | '.join(['---'] * len(headers)) + ' |']
    for row in rows:
        out.append('| ' + ' | '.join(md_cell(cell, max_len) for cell in row) + ' |')
    return '\n'.join(out)


def license_sort_key(license_id: str) -> tuple[int, str]:
    try:
        return (LICENSE_ORDER.index(license_id), license_id)
    except ValueError:
        return (len(LICENSE_ORDER), license_id)


def sort_license_ids(ids: Iterable[str]) -> list[str]:
    return sorted(set(ids), key=license_sort_key)


def normalize_license_expression(raw: str) -> str:
    expression = re.sub(r'\s+', ' ', raw.strip())
    if '/' in expression and ' OR ' not in expression and ' AND ' not in expression:
        expression = expression.replace('/', ' OR ')
    expression = re.sub(r'\s+', ' ', expression).strip()
    return expression


def expression_ids(expression: str) -> list[str]:
    tokens = re.findall(r'[A-Za-z0-9][A-Za-z0-9.+-]*', expression)
    return [token for token in tokens if token.upper() not in {'OR', 'AND', 'WITH'}]


def detect_license_ids(text: str) -> list[str]:
    raw = text.lower()
    for old, new in (('\u2019', "'"), ('\u2018', "'"), ('\u201c', '"'), ('\u201d', '"'), ('\u2013', '-'), ('\u2014', '-')):
        raw = raw.replace(old, new)
    flat = re.sub(r'\s+', ' ', raw)
    ids: set[str] = set()
    if 'permission is hereby granted, free of charge, to any person obtaining a copy' in flat and (
        'the above copyright notice and this permission notice shall be included' in flat or 'mit license' in flat
    ):
        ids.add('MIT')
    if 'apache license' in flat and 'version 2.0' in flat and (
        'terms and conditions for use, reproduction, and distribution' in flat
        or 'http://www.apache.org/licenses/' in flat
        or 'licensed under the apache license' in flat
    ):
        ids.add('Apache-2.0')
    if 'redistribution and use in source and binary forms' in flat:
        if 'neither the name' in flat or 'may not be used to endorse or promote products' in flat:
            ids.add('BSD-3-Clause')
        else:
            ids.add('BSD-2-Clause')
    if 'mozilla public license' in flat and 'version 2.0' in flat:
        ids.add('MPL-2.0')
    if 'permission to use, copy, modify, and/or distribute this software for any purpose with or without fee' in flat:
        if 'provided that the above copyright notice and this permission notice appear in all copies' in flat:
            ids.add('ISC')
        else:
            ids.add('0BSD')
    if "this software is provided 'as-is'" in flat and 'altered source versions must be plainly marked' in flat:
        ids.add('Zlib')
    if 'this is free and unencumbered software released into the public domain' in flat:
        ids.add('Unlicense')
    if 'unicode license v3' in flat or 'unicode license, version 3' in flat or 'unicode license version 3' in flat:
        ids.add('Unicode-3.0')
    elif 'unicode, inc. license agreement - data files and software' in flat or (
        'copyright and permission notice' in flat and 'unicode, inc.' in flat
    ):
        ids.add('Unicode-DFS-2016')
    if 'creative commons zero' in flat or 'cc0 1.0 universal' in flat:
        ids.add('CC0-1.0')
    if 'creative commons attribution 4.0' in flat:
        ids.add('CC-BY-4.0')
    if 'sil open font license' in flat and 'version 1.1' in flat:
        ids.add('OFL-1.1')
    if 'boost software license' in flat and 'version 1.0' in flat:
        ids.add('BSL-1.0')
    if 'do what the fuck you want' in flat:
        ids.add('WTFPL')
    return sort_license_ids(ids)


def find_license_files(package_dir: Path) -> list[Path]:
    try:
        entries = sorted(package_dir.iterdir(), key=lambda p: p.name.lower())
    except OSError:
        return []
    result = []
    for entry in entries:
        upper = entry.name.upper()
        if entry.is_file() and upper.startswith(('LICENSE', 'COPYING', 'UNLICENSE')):
            result.append(entry)
    return result


def legal_file_role(name: str) -> str:
    upper = name.upper()
    if upper.startswith(LEGAL_CORE_PREFIXES):
        return 'license'
    if upper.startswith('NOTICE'):
        return 'notice'
    if upper.startswith('AUTHORS'):
        return 'authors'
    if upper.startswith('PATENTS'):
        return 'patents'
    if upper.startswith('COPYRIGHT'):
        return 'copyright'
    if re.search(r'licen[sc]e', name, re.IGNORECASE):
        return 'license'
    return 'other'


def list_legal_files(directory: Path) -> tuple[list[Path], list[Path]]:
    """Return (license texts, companion legal files) directly under a directory.

    Companion files (NOTICE/AUTHORS/PATENTS/COPYRIGHT) are bundled verbatim but
    are deliberately never fed to the license-identification heuristic.
    """
    try:
        entries = sorted(directory.iterdir(), key=lambda p: (p.name.lower(), p.name))
    except OSError:
        return [], []
    licenses: list[Path] = []
    companions: list[Path] = []
    for entry in entries:
        if not entry.is_file():
            continue
        upper = entry.name.upper()
        if upper.startswith(LEGAL_CORE_PREFIXES):
            licenses.append(entry)
        elif upper.startswith(LEGAL_COMPANION_PREFIXES):
            companions.append(entry)
    return licenses, companions


def nested_legal_sniff_problem(path: Path) -> Optional[str]:
    """Return why a nested legal-like candidate is not a usable text file, or None."""
    try:
        data = path.read_bytes()
    except OSError as exc:
        return '读取失败: ' + str(exc)
    if not data:
        return '空文件'
    if b'\x00' in data[:8192]:
        if data.startswith(b'\xff\xfe') or data.startswith(b'\xfe\xff'):
            try:
                data.decode('utf-16')
                return None
            except UnicodeDecodeError:
                return '二进制/UTF-16 解码失败'
        return '二进制文件（含 NUL 字节）'
    try:
        data.decode('utf-8-sig')
        return None
    except UnicodeDecodeError:
        sample = data[:8192]
        controls = sum(1 for byte in sample if byte < 32 and byte not in (9, 10, 12, 13))
        if controls * 50 > len(sample):
            return '二进制文件（控制字节比例过高）'
        # Non-UTF-8 legacy text (e.g. cp1252): accept bytes verbatim; copying does
        # not depend on decoding, and the manifest never stores decoded content.
        return None


def discover_nested_legal_files(root: Path) -> tuple[list[Path], list[str]]:
    """Recursively find nested legal-like text files below a package root.

    Only basenames that start with a legal prefix (LICENSE/COPYING/UNLICENSE/
    NOTICE/AUTHORS/PATENTS/COPYRIGHT) or contain "license"/"licence" are
    candidates. Paths are confined to the package root (no symlink following,
    no top-level files), bounded by depth/count/size, and files with binary
    content or unusable empty content are skipped with a warning. Returned
    paths are absolute and deterministically sorted.
    """
    root = root.resolve()
    if not root.is_dir():
        return [], []
    candidates: list[tuple[str, Path]] = []
    warnings: list[str] = []
    for current, dirnames, filenames in os.walk(root, followlinks=False):
        current_path = Path(current)
        try:
            depth = len(current_path.relative_to(root).parts)
        except ValueError:
            continue
        kept: list[str] = []
        for dirname in sorted(dirnames):
            child = current_path / dirname
            if child.is_symlink():
                warnings.append('跳过目录符号链接: ' + rel_posix(child, root))
                continue
            if dirname in ('.git', '.svn', '.hg'):
                continue
            if depth >= MAX_NESTED_SCAN_DEPTH:
                continue
            kept.append(dirname)
        dirnames[:] = kept
        for filename in sorted(filenames):
            path = current_path / filename
            rel = path.relative_to(root)
            if len(rel.parts) < 2:
                continue
            if not NESTED_LEGAL_NAME_RE.search(filename):
                continue
            if path.is_symlink():
                warnings.append('跳过符号链接文件: ' + rel.as_posix())
                continue
            try:
                resolved = path.resolve()
                resolved.relative_to(root)
            except (OSError, ValueError):
                warnings.append('跳过越界路径: ' + rel.as_posix())
                continue
            if not path.is_file():
                continue
            candidates.append((rel.as_posix(), path))
    candidates.sort(key=lambda item: (item[0].casefold(), item[0]))
    if len(candidates) > MAX_NESTED_LEGAL_FILES_PER_COMPONENT:
        warnings.append(
            '嵌套 legal-like 候选超过上限 ' + str(MAX_NESTED_LEGAL_FILES_PER_COMPONENT) +
            '，仅按路径排序取前 ' + str(MAX_NESTED_LEGAL_FILES_PER_COMPONENT) + ' 个'
        )
        candidates = candidates[:MAX_NESTED_LEGAL_FILES_PER_COMPONENT]
    accepted: list[Path] = []
    for rel, path in candidates:
        try:
            size = path.stat().st_size
        except OSError as exc:
            warnings.append('跳过无法 stat 的文件 ' + rel + ': ' + str(exc))
            continue
        if size <= 0:
            warnings.append('跳过空文件 ' + rel)
            continue
        if size > MAX_NESTED_LEGAL_FILE_BYTES:
            warnings.append(
                '跳过超过大小上限 ' + str(MAX_NESTED_LEGAL_FILE_BYTES) + ' 字节的文件 ' + rel +
                '（' + str(size) + ' 字节）'
            )
            continue
        problem = nested_legal_sniff_problem(path)
        if problem:
            warnings.append('跳过 ' + rel + ': ' + problem)
            continue
        accepted.append(path)
    return accepted, warnings


def safe_path_segment(value: str) -> str:
    return re.sub(r'[^A-Za-z0-9._+-]', '_', value)


def bundle_relative_dir(ecosystem: str, name: str, version: str) -> str:
    return ecosystem.lower() + '/' + safe_path_segment(name.lower()) + '@' + safe_path_segment(version)


def license_file_infos(paths: Iterable[Path], base: Path) -> tuple[list[LicenseFile], list[str]]:
    infos: list[LicenseFile] = []
    all_ids: list[str] = []
    for path in paths:
        text = read_text(path)
        ids = detect_license_ids(text)
        infos.append(LicenseFile(
            name=rel_posix(path, base),
            size=path.stat().st_size,
            sha256=sha256_file(path),
            detected_ids=ids,
            notice=copyright_line(text),
            path=path,
            raw_copyleft_hits=scan_raw_copyleft_text(text),
        ))
        all_ids.extend(ids)
    return infos, all_ids


def discover_lockfiles(project_root: Path, filename: str, include_build_tools: bool = False) -> tuple[list[Path], list[str]]:
    selected: list[Path] = []
    skipped: list[str] = []
    for top in WORKSPACE_ROOTS:
        base = project_root / top
        if not base.is_dir():
            continue
        for dirpath, dirnames, filenames in os.walk(base):
            current = Path(dirpath)
            kept = []
            for directory in sorted(dirnames):
                if directory in PRUNE_DIR_NAMES or directory.startswith('.'):
                    continue
                if directory == 'cargokit' and not include_build_tools:
                    for nested in sorted((current / directory).rglob(filename)):
                        skipped.append(rel_posix(nested, project_root))
                    continue
                kept.append(directory)
            dirnames[:] = kept
            if filename not in filenames:
                continue
            candidate = current / filename
            if filename == 'pubspec.lock' and not (current / 'pubspec.yaml').is_file():
                continue
            selected.append(candidate)
    return sorted(set(selected), key=lambda p: p.as_posix()), sorted(set(skipped))


def find_unlocked_pubspec_manifests(project_root: Path, include_build_tools: bool = False) -> list[str]:
    result: list[str] = []
    for top in ('apps', 'packages', 'services', 'plugins'):
        base = project_root / top
        if not base.is_dir():
            continue
        for dirpath, dirnames, filenames in os.walk(base):
            current = Path(dirpath)
            kept = []
            for directory in sorted(dirnames):
                if directory in PRUNE_DIR_NAMES or directory.startswith('.'):
                    continue
                if directory == 'cargokit' and not include_build_tools:
                    continue
                kept.append(directory)
            dirnames[:] = kept
            if 'pubspec.yaml' in filenames and 'pubspec.lock' not in filenames:
                result.append(rel_posix(current / 'pubspec.yaml', project_root))
    return sorted(set(result))


def parse_pubspec_lock(path: Path) -> list[dict[str, str]]:
    lines = read_text(path).splitlines()
    start = None
    for index, line in enumerate(lines):
        if line.rstrip() == 'packages:':
            start = index + 1
            break
    if start is None:
        raise ValueError('pubspec.lock 缺少 packages 段: ' + str(path))
    end = len(lines)
    for index in range(start, len(lines)):
        if lines[index] and not lines[index][0].isspace():
            end = index
            break
    blocks: list[tuple[str, list[str]]] = []
    current: Optional[list[Any]] = None
    block_re = re.compile(r'^  ([a-z0-9_]+):\s*$')
    for line in lines[start:end]:
        match = block_re.match(line)
        if match:
            if current is not None:
                blocks.append((current[0], current[1]))
            current = [match.group(1), []]
        elif current is not None:
            current[1].append(line)
    if current is not None:
        blocks.append((current[0], current[1]))
    entries: list[dict[str, str]] = []
    for key, block_lines in blocks:
        block = '\n'.join(block_lines)
        source_match = re.search(r'^    source:\s*(\S+)\s*$', block, re.M)
        version_match = re.search(r'^    version:\s*(.+?)\s*$', block, re.M)
        dependency_match = re.search(r'^    dependency:\s*(.+?)\s*$', block, re.M)
        if not source_match or not version_match:
            raise ValueError('pubspec.lock 条目缺少 source/version: ' + key + ' @ ' + str(path))
        def value(pattern: str) -> str:
            match = re.search(pattern, block, re.M)
            return match.group(1).strip().strip('"') if match else ''
        entries.append({
            'name': value(r'^      name:\s*(.+?)\s*$') or key,
            'version': version_match.group(1).strip().strip('"'),
            'source': source_match.group(1).strip(),
            'dependency': dependency_match.group(1).strip().strip('"') if dependency_match else '',
            'description_name': value(r'^      name:\s*(.+?)\s*$'),
            'description_url': value(r'^      url:\s*(.+?)\s*$'),
            'description_sha256': value(r'^      sha256:\s*(.+?)\s*$'),
            'description_path': value(r'^      path:\s*(.+?)\s*$'),
            'description_scalar': value(r'^    description:\s*(.+?)\s*$'),
            'lockfile_key': key,
        })
    return entries


def parse_cargo_lock(path: Path) -> list[dict[str, Any]]:
    text = read_text(path)
    blocks = re.findall(r'(?ms)^\[\[package\]\]\n(.*?)(?=^\[\[package\]\]|\Z)', text)
    entries: list[dict[str, Any]] = []
    for block in blocks:
        name = re.search(r'(?m)^name\s*=\s*"([^"]+)"', block)
        version = re.search(r'(?m)^version\s*=\s*"([^"]+)"', block)
        if not name or not version:
            continue
        source = re.search(r'(?m)^source\s*=\s*"([^"]+)"', block)
        checksum = re.search(r'(?m)^checksum\s*=\s*"([^"]+)"', block)
        dependencies_match = re.search(r'(?ms)^dependencies\s*=\s*\[(.*?)\]', block)
        dependencies = sorted({
            item.split()[0]
            for item in (re.findall(r'"([^"]+)"', dependencies_match.group(1)) if dependencies_match else [])
            if item.strip()
        })
        entries.append({
            'name': name.group(1),
            'version': version.group(1),
            'source': source.group(1) if source else None,
            'checksum': checksum.group(1) if checksum else None,
            'dependencies': dependencies,
        })
    if not entries:
        raise ValueError('Cargo.lock 未解析出任何 [[package]] 条目: ' + str(path))
    return entries


def find_cargo_crate_dir(cargo_registry: Path, name: str, version: str) -> Optional[Path]:
    if not cargo_registry.is_dir():
        return None
    target = name + '-' + version
    direct = cargo_registry / target
    if direct.is_dir():
        return direct
    for child in sorted((p for p in cargo_registry.iterdir() if p.is_dir()), key=lambda p: p.name):
        candidate = child / target
        if candidate.is_dir():
            return candidate
    return None


def make_purl(source_kind: str, name: str, version: str) -> Optional[str]:
    safe = '._-~'
    if source_kind == 'hosted':
        return 'pkg:pub/' + urlquote(name, safe=safe) + '@' + urlquote(version, safe=safe)
    if source_kind == 'registry':
        return 'pkg:cargo/' + urlquote(name, safe=safe) + '@' + urlquote(version, safe=safe)
    return None


def license_choices_for_ids(license_ids: Iterable[str]) -> list[dict[str, Any]]:
    choices: list[dict[str, Any]] = []
    for license_id in license_ids:
        if license_id in CDX15_NON_ENUM_LICENSE_IDS:
            choices.append({'license': {'name': license_id}})
        else:
            choices.append({'license': {'id': license_id}})
    return choices


def component_dependency_kinds(component: Component) -> list[str]:
    return sorted({dep for deps in component.lockfile_deps.values() for dep in deps if dep and dep != 'Cargo.lock'})


def direct_dev_only_dart(components: list[Component]) -> list[str]:
    return sorted({c.name + '@' + c.version for c in components if c.ecosystem == 'dart' and component_dependency_kinds(c) == ['direct dev']})


def mark_unresolved(component: Component, reason: str) -> None:
    component.license_ids = []
    component.license_expression = None
    component.license_display = UNRESOLVED
    component.license_resolution = 'UNRESOLVED: ' + reason
    component.unresolved_reason = reason


def check_repo_license(project_root: Path) -> dict[str, Any]:
    path = project_root / 'LICENSE'
    result: dict[str, Any] = {
        'path': 'LICENSE',
        'exists': path.is_file(),
        'ids': [],
        'holder': False,
        'year': '',
        'copyright_line': '',
        'pass': False,
        'problems': [],
        'info': None,
    }
    if not path.is_file():
        result['problems'].append('LICENSE 文件不存在')
        return result
    text = read_text(path)
    ids = detect_license_ids(text)
    result['ids'] = ids
    result['holder'] = LICENSE_HOLDER in text
    year_match = re.search(r'Copyright\s*\(c\)\s*(\d{4})\s+' + re.escape(LICENSE_HOLDER), text)
    if year_match:
        result['year'] = year_match.group(1)
    result['copyright_line'] = copyright_line(text)
    result['info'] = LicenseFile('LICENSE', path.stat().st_size, sha256_file(path), ids, result['copyright_line'], path=path, raw_copyleft_hits=scan_raw_copyleft_text(text))
    if 'MIT' not in ids:
        result['problems'].append('未识别为 MIT 许可证')
    if not result['holder']:
        result['problems'].append('未找到版权人 ' + LICENSE_HOLDER)
    result['pass'] = not result['problems']
    return result


def check_readme_consistency(project_root: Path) -> dict[str, Any]:
    path = project_root / 'README.md'
    issues: list[str] = []
    if not path.is_file():
        issues.append('README.md 不存在')
    else:
        text = read_text(path)
        if 'MIT' not in text:
            issues.append('README.md 未提及 MIT')
        if LICENSE_HOLDER not in text:
            issues.append('README.md 未提及版权人 ' + LICENSE_HOLDER)
        if 'docs/release' not in text and 'THIRD_PARTY_NOTICES' not in text:
            issues.append('README.md 未链接 docs/release 合规材料（通知/SBOM/四份法律文本）')
        if 'api.github.com' not in text and 'GitHub Releases' not in text and '更新检查' not in text:
            issues.append('README.md 未说明更新检查会访问 GitHub Releases API')
        if 'SHA-256' not in text and 'SHA256' not in text:
            issues.append('README.md 缺少下载包 SHA-256 核对说明')
        if '未签名' not in text and 'unsigned' not in text.lower():
            issues.append('README.md 缺少 Windows 安装包未签名披露')
    return {'path': 'README.md', 'exists': path.is_file(), 'pass': not issues, 'issues': issues}


def resolve_dart_hosted(component: Component, entries: list[dict[str, str]], pub_cache: Path) -> None:
    component.source_url = 'https://pub.dev/packages/' + component.name
    component.cache_rel_dir = 'pub.dev/' + component.name + '-' + component.version
    component.purl = make_purl('hosted', component.name, component.version)
    component.purl_status = 'present' if component.purl else 'MISSING: hosted package purl unavailable'
    shas = sorted({(entry.get('description_sha256') or '').lower() for entry in entries if entry.get('description_sha256')})
    hashes: list[dict[str, str]] = []
    for digest in shas:
        if re.fullmatch(r'[0-9a-f]{64}', digest):
            hashes.append({'alg': 'SHA-256', 'content': digest})
    component.hashes = hashes
    package_dir = pub_cache / (component.name + '-' + component.version)
    if not package_dir.is_dir():
        mark_unresolved(component, '本机 pub 缓存缺少 ' + component.name + '-' + component.version)
        return
    files = find_license_files(package_dir)
    infos, detected = license_file_infos(files, package_dir)
    component.license_files = infos
    component.license_files_missing = not files
    pub_license = ''
    pubspec_path = package_dir / 'pubspec.yaml'
    if pubspec_path.is_file():
        match = re.search(r'(?m)^license:\s*(.+?)\s*$', read_text(pubspec_path))
        if match:
            pub_license = match.group(1).strip().strip('"').strip("'")
    if pub_license:
        expression = normalize_license_expression(pub_license)
        ids = sort_license_ids(expression_ids(expression))
        if ids:
            component.license_expression = expression
            component.license_ids = ids
            component.license_display = expression
            component.license_resolution = 'pubspec.yaml license 字段'
            return
    if detected:
        component.license_ids = sort_license_ids(detected)
        component.license_display = ', '.join(component.license_ids)
        component.license_resolution = 'LICENSE* 文本自动识别（启发式，发布前需复核）'
        if len(component.license_ids) > 1:
            component.notes.append('本地许可证文件包含多个许可证家族：' + component.license_display)
        return
    if files:
        mark_unresolved(component, '本地 LICENSE* 文件存在但无法识别（需人工复核）')
    else:
        mark_unresolved(component, 'pub 缓存包内无 LICENSE*/COPYING* 文件，且 pubspec.yaml 无 license 字段')


def resolve_dart_sdk(component: Component, flutter_root: Optional[Path], flutter_version: str) -> None:
    sdk_version = flutter_version or 'unknown'
    component.source_url = 'Flutter SDK ' + sdk_version + ' (https://github.com/flutter/flutter)'
    component.extra['pm:flutter-sdk-version'] = sdk_version
    component.extra['pm:lockfile-version'] = '0.0.0 (SDK package)'
    component.purl = None
    component.purl_status = 'MISSING: Flutter SDK component has no standalone registry purl'
    if flutter_root is None:
        mark_unresolved(component, '未找到 Flutter SDK 根目录（可用 --flutter-root 指定；否则无法读取 SDK LICENSE）')
        return
    candidates: list[tuple[Path, str]] = []
    if component.name == 'flutter':
        candidates.append((flutter_root / 'packages' / 'flutter' / 'LICENSE', 'Flutter 框架包 LICENSE'))
    elif component.name == 'sky_engine':
        candidates.append((flutter_root / 'bin' / 'cache' / 'pkg' / 'sky_engine' / 'LICENSE', 'Flutter 引擎 sky_engine 合并许可证文件'))
    else:
        candidates.append((flutter_root / 'packages' / component.name / 'LICENSE', 'SDK 子包独立 LICENSE'))
        candidates.append((flutter_root / 'LICENSE', 'SDK 根 LICENSE（该子包无独立 LICENSE）'))
    chosen: Optional[tuple[Path, str]] = None
    for path, note in candidates:
        if path.is_file():
            chosen = (path, note)
            break
    if chosen is None:
        mark_unresolved(component, '未在 Flutter SDK 目录找到对应 LICENSE 文件')
        return
    license_path, note = chosen
    component.cache_rel_dir = rel_posix(license_path, flutter_root)
    component.notes.append('许可证依据：' + note + '（' + component.cache_rel_dir + '）')
    infos, detected = license_file_infos([license_path], flutter_root)
    component.license_files = infos
    component.license_files_missing = False
    if license_path.stat().st_size > 200000:
        component.notes.append('该 LICENSE 为 SDK 合并声明大文件（' + fmt_bytes(license_path.stat().st_size) + '），自动识别仅用于索引；以 SDK 原文件为准')
    if detected:
        component.license_ids = sort_license_ids(detected)
        component.license_display = ', '.join(component.license_ids)
        component.license_resolution = 'Flutter SDK LICENSE 文本自动识别（启发式，发布前需复核）'
        return
    mark_unresolved(component, 'Flutter SDK LICENSE 存在但无法识别（需人工复核）')


def resolve_dart_path(component: Component, path_value: Path, project_root: Path, repo_license: dict[str, Any]) -> None:
    component.scope = 'first-party'
    rel = rel_posix(path_value, project_root)
    component.source_url = 'path: ' + rel
    component.cache_rel_dir = rel
    component.extra['pm:path'] = rel
    component.purl = None
    component.purl_status = 'MISSING: first-party workspace package has no registry purl'
    component.license_files_missing = repo_license.get('info') is None
    if repo_license.get('info') is not None:
        component.license_files = [repo_license['info']]
    if 'MIT' in repo_license.get('ids', []):
        component.license_ids = ['MIT']
        component.license_display = 'MIT'
        component.license_resolution = '项目自有包，适用仓库根 LICENSE（MIT）'
    else:
        mark_unresolved(component, '仓库根 LICENSE 未识别为 MIT，无法确认项目自有包许可证')


def build_dart_components(
    project_root: Path,
    lockfile_paths: list[Path],
    pub_cache: Path,
    flutter_root: Optional[Path],
    flutter_version: str,
    repo_license: dict[str, Any],
) -> tuple[list[Component], list[dict[str, Any]]]:
    grouped: dict[tuple[str, ...], dict[str, Any]] = {}
    lock_stats: list[dict[str, Any]] = []
    for lockfile in lockfile_paths:
        rel = rel_posix(lockfile, project_root)
        entries = parse_pubspec_lock(lockfile)
        stats = {'lockfile': rel, 'total': len(entries), 'hosted': 0, 'sdk': 0, 'path': 0, 'other': 0}
        for entry in entries:
            source = entry['source']
            kind = source if source in ('hosted', 'sdk', 'path') else 'other'
            stats[kind] += 1
            name = entry['name']
            version = entry['version']
            if source == 'path':
                base = (lockfile.parent / entry['description_path']).resolve() if entry['description_path'] else lockfile.parent
                key: tuple[str, ...] = ('path', name, version, base.as_posix())
            elif source == 'sdk':
                key = ('sdk', name, version)
            elif source == 'hosted':
                key = ('hosted', name, version)
            else:
                key = ('other', source, name, version)
            record = grouped.setdefault(key, {'entries': [], 'lockfile_deps': {}})
            record['entries'].append(entry)
            record['lockfile_deps'].setdefault(rel, set()).add(entry['dependency'] or 'transitive')
        lock_stats.append(stats)
    components: list[Component] = []
    for key in sorted(grouped):
        record = grouped[key]
        entries = record['entries']
        source_kind = key[0]
        name = key[1]
        version = key[2]
        scope = {'hosted': 'third-party', 'sdk': 'flutter-sdk', 'path': 'first-party'}.get(source_kind, 'third-party')
        component = Component(
            ecosystem='dart',
            source_kind=source_kind,
            name=name,
            version=version,
            scope=scope,
            lockfiles=sorted(record['lockfile_deps'].keys()),
            lockfile_deps=record['lockfile_deps'],
        )
        if source_kind == 'hosted':
            resolve_dart_hosted(component, entries, pub_cache)
        elif source_kind == 'sdk':
            resolve_dart_sdk(component, flutter_root, flutter_version)
        elif source_kind == 'path':
            resolve_dart_path(component, Path(key[3]), project_root, repo_license)
        else:
            component.source_url = 'pub source: ' + key[1]
            component.purl = None
            component.purl_status = 'MISSING: unsupported pub source (' + key[1] + ')'
            mark_unresolved(component, '不支持的 pub source: ' + key[1])
        components.append(component)
    components.sort(key=lambda c: (c.source_kind, c.name.lower(), c.name, c.version, c.extra.get('pm:path', '')))
    return components, lock_stats


def resolve_rust_first_party(component: Component, repo_license: dict[str, Any]) -> None:
    component.scope = 'first-party'
    component.source_url = 'Cargo workspace package (local path)'
    component.purl = None
    component.purl_status = 'MISSING: first-party workspace crate has no registry purl'
    component.extra['pm:cargo-source'] = 'local (no source field in Cargo.lock)'
    if repo_license.get('info') is not None:
        component.license_files = [repo_license['info']]
    else:
        component.license_files_missing = True
    if 'MIT' in repo_license.get('ids', []):
        component.license_ids = ['MIT']
        component.license_display = 'MIT'
        component.license_resolution = '项目自有包，适用仓库根 LICENSE（MIT）'
    else:
        mark_unresolved(component, '仓库根 LICENSE 未识别为 MIT，无法确认项目自有 crate 许可证')


def resolve_rust_external(
    component: Component,
    entries: list[dict[str, Optional[str]]],
    cargo_registry: Path,
) -> None:
    source = entries[0].get('source') or ''
    crates_io = ('crates.io-index' in source) or ('index.crates.io' in source)
    component.extra['pm:cargo-source'] = source
    if crates_io:
        component.source_url = 'https://crates.io/crates/' + component.name
        component.purl = make_purl('registry', component.name, component.version)
        component.purl_status = 'present' if component.purl else 'MISSING: crates.io purl unavailable'
    else:
        component.source_url = 'cargo source: ' + source
        component.purl = None
        component.purl_status = 'MISSING: non-crates.io cargo source has no registry purl'
    checksums = sorted({(entry.get('checksum') or '').lower() for entry in entries if entry.get('checksum')})
    for checksum in checksums:
        if re.fullmatch(r'[0-9a-f]{64}', checksum):
            component.hashes.append({'alg': 'SHA-256', 'content': checksum})
    crate_dir = find_cargo_crate_dir(cargo_registry, component.name, component.version)
    if crate_dir is None:
        mark_unresolved(component, '本机 cargo registry 源码目录缺少 ' + component.name + '-' + component.version)
        return
    component.cache_rel_dir = rel_posix(crate_dir, cargo_registry)
    license_raw = ''
    license_file_rel = ''
    cargo_toml = crate_dir / 'Cargo.toml'
    if cargo_toml.is_file():
        toml_text = read_text(cargo_toml)
        match = re.search(r'(?m)^license\s*=\s*"([^"]*)"', toml_text)
        if match:
            license_raw = match.group(1).strip()
        match = re.search(r'(?m)^license-file\s*=\s*"([^"]*)"', toml_text)
        if match:
            license_file_rel = match.group(1).strip()
    files = find_license_files(crate_dir)
    infos, detected = license_file_infos(files, crate_dir)
    component.license_files = infos
    component.license_files_missing = not files
    if license_raw:
        expression = normalize_license_expression(license_raw)
        ids = sort_license_ids(expression_ids(expression))
        if ids:
            component.license_expression = expression
            component.license_ids = ids
            component.license_display = expression
            component.license_resolution = 'Cargo.toml license 字段'
            if '/' in license_raw and ' OR ' not in license_raw and ' AND ' not in license_raw:
                component.notes.append('Cargo.toml license 使用斜杠写法，SBOM 中规范化为 OR：' + license_raw)
            return
    if license_file_rel:
        license_path = crate_dir / license_file_rel
        if license_path.is_file():
            file_text = read_text(license_path)
            ids = detect_license_ids(file_text)
            rel_name = rel_posix(license_path, crate_dir)
            if not any(info.name == rel_name for info in component.license_files):
                component.license_files.append(LicenseFile(
                    name=rel_name,
                    size=license_path.stat().st_size,
                    sha256=sha256_file(license_path),
                    detected_ids=ids,
                    notice=copyright_line(file_text),
                    path=license_path,
                    raw_copyleft_hits=scan_raw_copyleft_text(file_text),
                ))
            if ids:
                component.license_ids = sort_license_ids(ids)
                component.license_display = ', '.join(component.license_ids)
                component.license_resolution = 'Cargo.toml license-file (' + license_file_rel + ') 文本自动识别（启发式，发布前需复核）'
                return
            mark_unresolved(component, 'Cargo.toml license-file 指向的文件存在但无法识别：' + license_file_rel)
            return
        mark_unresolved(component, 'Cargo.toml license-file 指向的文件不存在：' + license_file_rel)
        return
    if detected:
        component.license_ids = sort_license_ids(detected)
        component.license_display = ', '.join(component.license_ids)
        component.license_resolution = 'LICENSE* 文本自动识别（Cargo.toml 未声明 license/license-file，启发式）'
        return
    if files:
        mark_unresolved(component, '本地 LICENSE* 文件存在但无法识别，且 Cargo.toml 未声明许可证')
    else:
        mark_unresolved(component, 'Cargo.toml 未声明 license/license-file，且 crate 目录无 LICENSE*/COPYING* 文件')


def build_rust_components(
    project_root: Path,
    lockfile_paths: list[Path],
    cargo_registry: Path,
    repo_license: dict[str, Any],
) -> tuple[list[Component], list[dict[str, Any]]]:
    grouped: dict[tuple[str, str, str, str], dict[str, Any]] = {}
    lock_stats: list[dict[str, Any]] = []
    for lockfile in lockfile_paths:
        rel = rel_posix(lockfile, project_root)
        entries = parse_cargo_lock(lockfile)
        stats = {'lockfile': rel, 'total': len(entries), 'registry': 0, 'local': 0, 'other': 0}
        for entry in entries:
            source = entry.get('source') or ''
            if entry.get('source') is None:
                kind = 'local'
            elif ('crates.io-index' in source) or ('index.crates.io' in source):
                kind = 'registry'
            else:
                kind = 'other'
            stats[kind] += 1
            key = (kind, entry['name'] or '', entry['version'] or '', source)
            record = grouped.setdefault(key, {'entries': [], 'lockfile_deps': {}})
            record['entries'].append(entry)
            record['lockfile_deps'].setdefault(rel, set()).add('Cargo.lock')
        lock_stats.append(stats)
    components: list[Component] = []
    for key in sorted(grouped):
        record = grouped[key]
        kind, name, version, source = key
        entries = record['entries']
        component = Component(
            ecosystem='rust',
            source_kind=kind,
            name=name,
            version=version,
            scope='first-party' if kind == 'local' else 'third-party',
            lockfiles=sorted(record['lockfile_deps'].keys()),
            lockfile_deps=record['lockfile_deps'],
        )
        if kind == 'local':
            resolve_rust_first_party(component, repo_license)
        else:
            resolve_rust_external(component, entries, cargo_registry)
        components.append(component)
    components.sort(key=lambda c: (c.source_kind, c.name.lower(), c.name, c.version))
    return components, lock_stats


class ComplianceError(RuntimeError):
    pass


@dataclass
class DartReleaseGraph:
    root_name: str
    root_version: str
    root_direct: list[str]
    reachable: dict[str, str]
    excluded: list[str]
    candidates: int
    graph_sha256: str
    source_method: str
    lockfile: Path
    lock_total: int


@dataclass
class CargoReleaseGraph:
    root_name: str
    root_version: str
    reachable: list[tuple[str, str, str]]
    excluded: list[str]
    candidates: int
    graph_sha256: str
    source_method: str
    manifest: Path
    lockfile: Path
    lock_total: int
    lock_not_in_graph: int


def _tail_text(text: str, limit: int = 1500) -> str:
    stripped = (text or '').strip()
    if len(stripped) <= limit:
        return stripped
    return '...' + stripped[-limit:]


def _env_set(env: dict[str, str], name: str, value: str) -> None:
    for existing in list(env):
        if existing.upper() == name.upper():
            env[existing] = value
            return
    env[name] = value


def find_flutter_executable(explicit: Optional[Path], flutter_root: Optional[Path]) -> Path:
    if explicit is not None:
        path = resolve_user_path(explicit)
        if path.is_file():
            return path
        raise ComplianceError('--flutter-exe 不存在：' + str(path))
    candidates: list[Path] = []
    if flutter_root is not None:
        candidates.extend([flutter_root / 'bin' / 'flutter.bat', flutter_root / 'bin' / 'flutter'])
    for name in ('flutter.bat', 'flutter'):
        found = shutil.which(name)
        if found:
            candidates.append(Path(found))
    for candidate in candidates:
        if candidate.is_file():
            return candidate
    raise ComplianceError(
        '无法找到 Flutter 可执行文件，无法生成 Dart 发布依赖图。请先加载本机环境（. scripts/env.ps1）或使用 --flutter-exe，'
        '或用 --dart-deps-json 提供在 apps/pc 预先生成的 flutter pub deps --json 输出。生成器不会静默退回全量 lockfile 口径。'
    )


def build_flutter_env(flutter_root: Optional[Path], pub_cache: Path) -> dict[str, str]:
    env = dict(os.environ)
    if flutter_root is not None:
        _env_set(env, 'FLUTTER_ROOT', str(flutter_root))
    if len(pub_cache.parts) >= 2 and pub_cache.parts[-2:] == ('hosted', 'pub.dev'):
        _env_set(env, 'PUB_CACHE', str(pub_cache.parent.parent))
    entries: list[str] = []
    if flutter_root is not None:
        entries.extend([str(flutter_root / 'bin'), str(flutter_root / 'bin' / 'cache' / 'dart-sdk' / 'bin')])
    path_key = next((key for key in env if key.upper() == 'PATH'), 'PATH')
    entries.append(env.get(path_key, ''))
    env[path_key] = os.pathsep.join(part for part in entries if part)
    return env


def infer_cargo_home(cargo_registry: Path) -> Optional[Path]:
    if len(cargo_registry.parts) >= 2 and cargo_registry.name == 'src' and cargo_registry.parent.name == 'registry':
        return cargo_registry.parent.parent
    return None


def find_cargo_executable(explicit: Optional[Path], cargo_registry: Path) -> Path:
    if explicit is not None:
        path = resolve_user_path(explicit)
        if path.is_file():
            return path
        raise ComplianceError('--cargo-exe 不存在：' + str(path))
    candidates: list[Path] = []
    env_cargo_home = os.environ.get('CARGO_HOME')
    if env_cargo_home:
        candidates.append(Path(env_cargo_home) / 'bin' / 'cargo.exe')
    inferred = infer_cargo_home(cargo_registry)
    if inferred is not None:
        candidates.append(inferred / 'bin' / 'cargo.exe')
    candidates.append(Path('D:/toolchains/rust/cargo/bin/cargo.exe'))
    for name in ('cargo.exe', 'cargo'):
        found = shutil.which(name)
        if found:
            candidates.append(Path(found))
    for candidate in candidates:
        if candidate.is_file():
            return candidate
    raise ComplianceError(
        '无法找到 cargo 可执行文件，无法生成 Rust 发布依赖图。请先加载本机环境（. scripts/env.ps1）或使用 --cargo-exe，'
        '或用 --cargo-metadata-json 提供 cargo metadata 输出。生成器不会静默退回全量 lockfile 口径。'
    )


def build_cargo_env(cargo_registry: Path) -> dict[str, str]:
    env = dict(os.environ)
    cargo_home = infer_cargo_home(cargo_registry)
    if cargo_home is not None and cargo_home.is_dir():
        _env_set(env, 'CARGO_HOME', str(cargo_home))
        entries = [str(cargo_home / 'bin')]
        if not env.get('RUSTUP_HOME') and DEFAULT_RUSTUP_HOME.is_dir():
            _env_set(env, 'RUSTUP_HOME', str(DEFAULT_RUSTUP_HOME))
        path_key = next((key for key in env if key.upper() == 'PATH'), 'PATH')
        entries.append(env.get(path_key, ''))
        env[path_key] = os.pathsep.join(part for part in entries if part)
    return env


def run_tool_command(argv: list[str], cwd: Path, env: dict[str, str], timeout: int, label: str) -> str:
    try:
        result = subprocess.run(argv, cwd=str(cwd), env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=timeout)
    except FileNotFoundError as exc:
        raise ComplianceError(label + ' 无法执行：找不到可执行文件（' + str(exc) + '）')
    except subprocess.TimeoutExpired:
        raise ComplianceError(label + ' 超时（' + str(timeout) + ' 秒）')
    except OSError as exc:
        raise ComplianceError(label + ' 无法执行：' + str(exc))
    stdout = result.stdout.decode('utf-8', errors='replace')
    stderr = result.stderr.decode('utf-8', errors='replace')
    if result.returncode != 0:
        raise ComplianceError(
            label + ' 失败（退出码 ' + str(result.returncode) + '）：' + ' '.join(argv) +
            '；stderr: ' + (_tail_text(stderr) or '(empty)') + '；stdout: ' + (_tail_text(stdout, 400) or '(empty)')
        )
    return stdout


def read_pubspec_field(path: Path, field: str) -> str:
    if not path.is_file():
        return ''
    match = re.search(r'(?m)^' + re.escape(field) + r':\s*(.+?)\s*$', read_text(path))
    return match.group(1).strip().strip('"').strip("'") if match else ''


def read_pubspec_dependencies(path: Path) -> list[str]:
    """Return top-level dependency package names declared in a pubspec.yaml."""
    if not path.is_file():
        raise ComplianceError('Dart pubspec.yaml 不存在：' + str(path))
    names: list[str] = []
    in_dependencies = False
    key_indent: Optional[int] = None
    for raw in read_text(path).splitlines():
        line = raw.rstrip()
        stripped = line.strip()
        if not stripped or stripped.startswith('#'):
            continue
        indent = len(line) - len(line.lstrip(' '))
        if not in_dependencies:
            if indent == 0 and re.match(r'^dependencies\s*:\s*(?:#.*)?$', stripped):
                in_dependencies = True
            continue
        if indent == 0:
            break
        if key_indent is None:
            key_indent = indent
        if indent != key_indent:
            continue
        match = re.match(r'^([A-Za-z0-9_-]+)\s*:', stripped)
        if match:
            names.append(match.group(1))
    if not in_dependencies:
        raise ComplianceError('pubspec.yaml 缺少 dependencies 段：' + str(path))
    return sorted(set(names))


def load_dart_release_graph(
    args: argparse.Namespace,
    project_root: Path,
    app_dir: Path,
    flutter_root: Optional[Path],
    pub_cache: Path,
) -> DartReleaseGraph:
    lockfile = app_dir / 'pubspec.lock'
    if not lockfile.is_file():
        raise ComplianceError('发布口径缺少 Dart 锁文件：' + rel_posix(lockfile, project_root))
    if args.dart_deps_json:
        graph_path = resolve_user_path(args.dart_deps_json)
        if not graph_path.is_file():
            raise ComplianceError('--dart-deps-json 不存在：' + str(graph_path))
        try:
            data = json.loads(read_text(graph_path))
        except Exception as exc:
            raise ComplianceError('--dart-deps-json 不是合法 JSON：' + str(exc))
        source_method = '预生成 flutter pub deps --json 依赖图（通过 --dart-deps-json 提供；调用方须保证与 apps/pc 当前 pubspec.lock 一致）'
    else:
        flutter_exe = find_flutter_executable(args.flutter_exe, flutter_root)
        env = build_flutter_env(flutter_root, pub_cache)
        stdout = run_tool_command([str(flutter_exe), 'pub', 'deps', '--json'], app_dir, env, 300, 'flutter pub deps --json')
        try:
            data = json.loads(stdout)
        except Exception as exc:
            raise ComplianceError('flutter pub deps --json 输出不是合法 JSON：' + str(exc) + '；stdout: ' + _tail_text(stdout, 500))
        source_method = 'flutter pub deps --json（在 apps/pc 执行；读取现有 pubspec.lock/.dart_tool，不联网解析新版本）'
    if not isinstance(data, dict) or not isinstance(data.get('packages'), list):
        raise ComplianceError('Dart 依赖图缺少 packages 数组；请确认使用 flutter pub deps --json 的当前输出')
    packages: dict[str, dict[str, Any]] = {}
    for item in data['packages']:
        if not isinstance(item, dict) or not item.get('name') or not item.get('version'):
            raise ComplianceError('Dart 依赖图包含缺少 name/version 的包条目')
        name = str(item['name'])
        if name in packages:
            raise ComplianceError('Dart 依赖图中包名重复：' + name)
        packages[name] = item
    roots = [item for item in packages.values() if item.get('kind') == 'root']
    if len(roots) != 1:
        raise ComplianceError('Dart 依赖图必须恰好包含一个 kind=root 的包（实际 ' + str(len(roots)) + ' 个）')
    root = roots[0]
    root_name = str(root['name'])
    root_version = str(root['version'])
    graph_top_root = data.get('root')
    if isinstance(graph_top_root, str) and graph_top_root and graph_top_root != root_name:
        raise ComplianceError(
            'Dart 依赖图顶层 root ' + graph_top_root + ' 与 kind=root 包名 ' + root_name + ' 不一致；依赖图可能被篡改'
        )
    direct = root.get('directDependencies')
    if not isinstance(direct, list):
        raise ComplianceError('Dart 依赖图 root 缺少 directDependencies（需要包含运行期直接依赖的 pub deps --json 输出）；已拒绝退回全量口径')
    direct_names = sorted({str(name) for name in direct})
    pubspec_path = app_dir / 'pubspec.yaml'
    if not pubspec_path.is_file():
        raise ComplianceError('Dart 发布口径缺少 pubspec.yaml：' + rel_posix(pubspec_path, project_root))
    pubspec_rel = rel_posix(pubspec_path, project_root)
    pubspec_name = read_pubspec_field(pubspec_path, 'name')
    pubspec_version = read_pubspec_field(pubspec_path, 'version')
    if not pubspec_name:
        raise ComplianceError(pubspec_rel + ' 缺少 name，无法校验依赖图 root')
    if not pubspec_version:
        raise ComplianceError(pubspec_rel + ' 缺少 version，无法校验依赖图 root')
    if root_name != pubspec_name:
        raise ComplianceError('Dart 依赖图 root 名称 ' + root_name + ' 与 ' + pubspec_rel + ' 的 name ' + pubspec_name + ' 不一致')
    if root_version != pubspec_version:
        raise ComplianceError('Dart 依赖图 root 版本 ' + root_version + ' 与 ' + pubspec_rel + ' 的 version ' + pubspec_version + ' 不一致；请先更新依赖图或重新解析')
    runtime_dep_set = set(read_pubspec_dependencies(pubspec_path))
    direct_dep_set = set(direct_names)
    missing_direct = sorted(runtime_dep_set - direct_dep_set)
    if missing_direct:
        raise ComplianceError(
            'Dart 发布依赖图完整性校验失败：' + pubspec_rel + ' 的运行期 dependencies 未出现在 root.directDependencies：' +
            ', '.join(missing_direct) + '（依赖图可能被截断）'
        )
    extra_direct = sorted(direct_dep_set - runtime_dep_set)
    if extra_direct:
        raise ComplianceError(
            'Dart 发布依赖图完整性校验失败：root.directDependencies 含未在 ' + pubspec_rel + ' dependencies 中声明的条目：' +
            ', '.join(extra_direct) + '（依赖图可能被篡改）'
        )
    reachable: dict[str, str] = {}
    stack = list(direct_names)
    while stack:
        name = stack.pop()
        if name == root_name or name in reachable:
            continue
        item = packages.get(name)
        if item is None:
            raise ComplianceError('Dart 依赖图引用了不存在的包：' + name)
        reachable[name] = str(item['version'])
        dependencies = item.get('dependencies')
        if dependencies is None:
            dependencies = []
        if not isinstance(dependencies, list):
            raise ComplianceError('Dart 依赖图包 ' + name + ' 的 dependencies 不是数组')
        for dependency in dependencies:
            dependency = str(dependency)
            if dependency == root_name or dependency in reachable:
                continue
            if dependency not in packages:
                raise ComplianceError('Dart 依赖图包 ' + name + ' 引用了不存在的依赖：' + dependency)
            stack.append(dependency)
    excluded = sorted(name + '@' + str(packages[name]['version']) for name in set(packages) - set(reachable) - {root_name})
    candidates = len(packages) - 1
    lock_entries = parse_pubspec_lock(lockfile)
    lock_map = {entry['name']: entry for entry in lock_entries}
    if len(lock_map) != len(lock_entries):
        raise ComplianceError('pubspec.lock 中存在重复包名，无法与发布依赖图对齐：' + rel_posix(lockfile, project_root))
    for name in sorted(reachable):
        entry = lock_map.get(name)
        if entry is None:
            raise ComplianceError('发布依赖图中的包不在锁文件中：' + name + '@' + reachable[name] + '（请更新 pubspec.lock 或重新生成图）')
        if entry['version'] != reachable[name]:
            raise ComplianceError('发布依赖图与锁文件版本不一致：' + name + ' 图中 ' + reachable[name] + '，锁文件 ' + entry['version'])
        graph_source = str(packages[name].get('source') or '')
        if graph_source != entry['source'] or graph_source not in ('hosted', 'sdk', 'path'):
            raise ComplianceError('发布依赖图来源与锁文件不一致或不受支持：' + name + '（图 source=' + graph_source + '，锁 source=' + entry['source'] + '）')
    runtime_not_reachable = sorted(runtime_dep_set - set(reachable))
    if runtime_not_reachable:
        raise ComplianceError(
            'Dart 发布依赖图完整性校验失败：' + pubspec_rel + ' 的运行期 dependencies 未出现在发布图可达集合中：' +
            ', '.join(runtime_not_reachable) + '（依赖图可能被截断）'
        )
    lock_direct_main = sorted({entry['name'] for entry in lock_entries if entry['dependency'] == 'direct main'})
    direct_main_not_reachable = sorted(set(lock_direct_main) - set(reachable))
    if direct_main_not_reachable:
        raise ComplianceError(
            'Dart 发布依赖图完整性校验失败：' + rel_posix(lockfile, project_root) +
            ' 中 dependency=direct main 的包未出现在发布图可达集合中：' +
            ', '.join(direct_main_not_reachable) + '（依赖图可能被截断）'
        )
    edges: list[str] = []
    for name in direct_names:
        if name in reachable:
            edges.append(root_name + ' -> ' + name)
    for name in sorted(reachable):
        dependencies = packages[name].get('dependencies') or []
        for dependency in dependencies:
            dependency = str(dependency)
            if dependency in reachable:
                edges.append(name + ' -> ' + dependency)
    canonical = {
        'format': 'pm-flutter-pub-deps-json-v1',
        'root': root_name + '@' + root_version,
        'direct': direct_names,
        'reachable': sorted(name + '@' + reachable[name] for name in reachable),
        'excluded': excluded,
        'edges': sorted(edges),
    }
    graph_sha256 = sha256_bytes(json.dumps(canonical, ensure_ascii=False, sort_keys=True, separators=(',', ':')).encode('utf-8'))
    return DartReleaseGraph(
        root_name=root_name,
        root_version=root_version,
        root_direct=direct_names,
        reachable=reachable,
        excluded=excluded,
        candidates=candidates,
        graph_sha256=graph_sha256,
        source_method=source_method,
        lockfile=lockfile,
        lock_total=len(lock_entries),
    )


def same_cargo_source(left: Optional[str], right: Optional[str]) -> bool:
    if left == right:
        return True
    if not left or not right:
        return False
    return 'crates.io' in left and 'crates.io' in right


def same_file_path(left: Path, right: Path) -> bool:
    try:
        return os.path.samefile(left, right)
    except OSError:
        return os.path.normcase(os.path.normpath(str(left))) == os.path.normcase(os.path.normpath(str(right)))


def load_cargo_release_graph(
    args: argparse.Namespace,
    project_root: Path,
    manifest: Path,
    cargo_registry: Path,
) -> CargoReleaseGraph:
    manifest = manifest.resolve()
    if not manifest.is_file():
        raise ComplianceError('发布口径 Cargo manifest 不存在：' + str(manifest))
    lockfile = manifest.parent / 'Cargo.lock'
    if not lockfile.is_file():
        raise ComplianceError('发布口径缺少 Cargo.lock：' + rel_posix(lockfile, project_root))
    if args.cargo_metadata_json:
        graph_path = resolve_user_path(args.cargo_metadata_json)
        if not graph_path.is_file():
            raise ComplianceError('--cargo-metadata-json 不存在：' + str(graph_path))
        try:
            data = json.loads(read_text(graph_path))
        except Exception as exc:
            raise ComplianceError('--cargo-metadata-json 不是合法 JSON：' + str(exc))
        source_method = (
            '预生成 cargo metadata --format-version 1 --filter-platform ' + RELEASE_TARGET + ' 依赖图（通过 --cargo-metadata-json 提供；'
            '调用方须保证过滤平台=' + RELEASE_TARGET + ' 且 manifest=' + display_project_path(manifest, project_root) + '）'
        )
    else:
        cargo_exe = find_cargo_executable(args.cargo_exe, cargo_registry)
        env = build_cargo_env(cargo_registry)
        argv = [
            str(cargo_exe), 'metadata', '--format-version', '1', '--offline', '--locked',
            '--filter-platform', RELEASE_TARGET, '--manifest-path', str(manifest),
        ]
        stdout = run_tool_command(argv, manifest.parent, env, 300, 'cargo metadata')
        try:
            data = json.loads(stdout)
        except Exception as exc:
            raise ComplianceError('cargo metadata 输出不是合法 JSON：' + str(exc) + '；stdout: ' + _tail_text(stdout, 500))
        source_method = (
            'cargo metadata --format-version 1 --offline --locked --filter-platform ' + RELEASE_TARGET +
            ' --manifest-path ' + display_project_path(manifest, project_root) + '（只沿普通 kind=null 依赖遍历）'
        )
    if not isinstance(data, dict) or not isinstance(data.get('packages'), list):
        raise ComplianceError('Cargo 元数据缺少 packages 数组')
    package_list = data['packages']
    packages: dict[str, dict[str, Any]] = {}
    for item in package_list:
        if not isinstance(item, dict) or not item.get('id') or not item.get('name') or not item.get('version'):
            raise ComplianceError('Cargo 元数据包含缺少 id/name/version 的包条目')
        packages[str(item['id'])] = item
    resolve = data.get('resolve')
    if not isinstance(resolve, dict) or not isinstance(resolve.get('nodes'), list):
        raise ComplianceError('Cargo 元数据缺少 resolve.nodes；无法计算发布依赖图')
    nodes = {str(node.get('id')): node for node in resolve['nodes'] if isinstance(node, dict) and node.get('id')}
    root_id = resolve.get('root')
    if not root_id:
        matches = [item for item in packages.values() if item.get('manifest_path') and same_file_path(Path(str(item['manifest_path'])), manifest)]
        if len(matches) != 1:
            raise ComplianceError('无法确定 Cargo 根包（resolve.root 缺失，按 manifest_path 匹配到 ' + str(len(matches)) + ' 个包）')
        root_id = str(matches[0]['id'])
    root_id = str(root_id)
    if root_id not in packages:
        raise ComplianceError('Cargo 根包 id 不在 packages 中：' + root_id)
    root_package = packages[root_id]
    root_manifest = Path(str(root_package.get('manifest_path') or ''))
    if not root_manifest.name or not same_file_path(root_manifest, manifest):
        raise ComplianceError('Cargo 依赖图根包 manifest_path 与 --cargo-manifest 不一致：图中 ' + str(root_manifest) + '，参数 ' + str(manifest))
    required_root_normal_deps: list[str] = []
    for dependency in root_package.get('dependencies') or []:
        if not isinstance(dependency, dict):
            raise ComplianceError('Cargo 根包 dependencies 条目格式异常：' + root_id)
        if dependency.get('kind') is not None:
            continue
        # Optional and target-specific normal dependencies may legitimately be
        # absent from resolve.nodes[root].deps for the filtered platform.
        if dependency.get('optional') is True or dependency.get('target'):
            continue
        dependency_name = str(dependency.get('name') or '')
        if dependency_name:
            required_root_normal_deps.append(dependency_name)
    required_root_normal_deps = sorted(set(required_root_normal_deps))
    reachable_ids: set[str] = {root_id}
    stack = [root_id]
    while stack:
        node_id = stack.pop()
        node = nodes.get(node_id)
        if node is None:
            raise ComplianceError('Cargo 元数据 resolve.nodes 缺少节点：' + node_id)
        for dependency in node.get('deps') or []:
            if not isinstance(dependency, dict):
                raise ComplianceError('Cargo 节点依赖格式异常：' + node_id)
            kinds = dependency.get('dep_kinds')
            if not isinstance(kinds, list) or not kinds:
                raise ComplianceError('cargo metadata 依赖缺少 dep_kinds（需要支持 dep_kinds 的 Cargo）；无法排除 dev/build 依赖：' + node_id)
            if not any(kind_info.get('kind') is None for kind_info in kinds if isinstance(kind_info, dict)):
                continue
            target_id = str(dependency.get('pkg') or '')
            if target_id not in packages:
                raise ComplianceError('Cargo 依赖图引用了不存在的包：' + target_id)
            if target_id not in reachable_ids:
                reachable_ids.add(target_id)
                stack.append(target_id)
    reachable = sorted(
        (str(packages[item]['name']), str(packages[item]['version']), str(packages[item].get('source') or ''))
        for item in reachable_ids
    )
    excluded = sorted(
        str(packages[item]['name']) + '@' + str(packages[item]['version'])
        for item in packages if item not in reachable_ids
    )
    root_normal_resolved_targets: set[str] = set()
    for dependency in nodes[root_id].get('deps') or []:
        if not isinstance(dependency, dict):
            raise ComplianceError('Cargo 节点依赖格式异常：' + root_id)
        kinds = dependency.get('dep_kinds') or []
        if any(isinstance(kind_info, dict) and kind_info.get('kind') is None for kind_info in kinds):
            root_normal_resolved_targets.add(str(dependency.get('pkg') or ''))
    resolved_root_normal_names = {
        str(packages[target_id]['name']) for target_id in root_normal_resolved_targets if target_id in packages
    }
    required_root_normal_set = set(required_root_normal_deps)
    missing_resolved_root_normal = sorted(required_root_normal_set - resolved_root_normal_names)
    if missing_resolved_root_normal:
        raise ComplianceError(
            'Cargo 发布依赖图完整性校验失败：root ' + str(root_package['name']) + '@' + str(root_package['version']) +
            ' 的非可选普通 normal 依赖未出现在 resolve.nodes[root].deps：' +
            ', '.join(missing_resolved_root_normal) + '（依赖图可能被截断）'
        )
    reachable_names = {str(name) for name, _version, _source in reachable}
    missing_reachable_root_normal = sorted(required_root_normal_set - reachable_names)
    if missing_reachable_root_normal:
        raise ComplianceError(
            'Cargo 发布依赖图完整性校验失败：root 的非可选普通 normal 依赖未出现在发布图可达集合中：' +
            ', '.join(missing_reachable_root_normal) + '（依赖图可能被截断）'
        )
    lock_entries = parse_cargo_lock(lockfile)
    for name, version, source in reachable:
        matches = [entry for entry in lock_entries if entry['name'] == name and entry['version'] == version]
        compatible = [entry for entry in matches if same_cargo_source(entry.get('source'), source or None)]
        if not compatible:
            raise ComplianceError(
                '发布依赖图与 Cargo.lock 不一致：' + name + '@' + version + '（图 source=' + (source or 'local') + '，锁文件匹配 ' + str(len(matches)) + ' 条）'
            )
    metadata_root_dep_names = {
        str(dependency.get('name'))
        for dependency in (root_package.get('dependencies') or [])
        if isinstance(dependency, dict) and dependency.get('name')
    }
    root_lock_entries = [
        entry for entry in lock_entries
        if entry['name'] == str(root_package['name']) and entry['version'] == str(root_package['version']) and not entry.get('source')
    ]
    if not root_lock_entries:
        raise ComplianceError(
            'Cargo.lock 中未找到本地根包条目（name=' + str(root_package['name']) + ', version=' + str(root_package['version']) +
            '）；无法校验根依赖完整性'
        )
    lock_root_dep_names = sorted({
        dependency_name
        for entry in root_lock_entries
        for dependency_name in (entry.get('dependencies') or [])
    })
    undeclared_lock_root_deps = sorted(set(lock_root_dep_names) - metadata_root_dep_names)
    if undeclared_lock_root_deps:
        raise ComplianceError(
            'Cargo 发布依赖图完整性校验失败：Cargo.lock 中根包依赖未出现在 metadata packages[root].dependencies：' +
            ', '.join(undeclared_lock_root_deps) + '（元数据/依赖图可能被截断）'
        )
    metadata_name_versions = {(str(item['name']), str(item['version'])) for item in packages.values()}
    lock_not_in_graph = sum(1 for entry in lock_entries if (str(entry['name']), str(entry['version'])) not in metadata_name_versions)
    edges: list[str] = []
    for node_id in sorted(reachable_ids):
        package = packages[node_id]
        node = nodes[node_id]
        parent = str(package['name']) + '@' + str(package['version'])
        for dependency in node.get('deps') or []:
            kinds = dependency.get('dep_kinds') or []
            normal = [kind_info for kind_info in kinds if isinstance(kind_info, dict) and kind_info.get('kind') is None]
            if not normal:
                continue
            target_id = str(dependency.get('pkg') or '')
            if target_id not in reachable_ids:
                continue
            target = packages[target_id]
            edge = parent + ' -> ' + str(target['name']) + '@' + str(target['version'])
            targets = sorted({str(kind_info.get('target') or '*') for kind_info in normal})
            edges.append(edge + ' [' + ','.join(targets) + ']')
    canonical = {
        'format': 'pm-cargo-metadata-graph-v1',
        'platform': RELEASE_TARGET,
        'root': str(root_package['name']) + '@' + str(root_package['version']),
        'reachable': sorted(name + '@' + version + ('#' + source if source else '') for name, version, source in reachable),
        'excluded': excluded,
        'edges': sorted(edges),
    }
    graph_sha256 = sha256_bytes(json.dumps(canonical, ensure_ascii=False, sort_keys=True, separators=(',', ':')).encode('utf-8'))
    return CargoReleaseGraph(
        root_name=str(root_package['name']),
        root_version=str(root_package['version']),
        reachable=reachable,
        excluded=excluded,
        candidates=len(packages),
        graph_sha256=graph_sha256,
        source_method=source_method,
        manifest=manifest,
        lockfile=lockfile,
        lock_total=len(lock_entries),
        lock_not_in_graph=lock_not_in_graph,
    )


def select_release_components(
    dart_all: list[Component],
    cargo_all: list[Component],
    dart_graph: DartReleaseGraph,
    cargo_graph: CargoReleaseGraph,
) -> tuple[list[Component], list[Component]]:
    dart_selected = [component for component in dart_all if dart_graph.reachable.get(component.name) == component.version]
    selected_dart_names = {component.name for component in dart_selected}
    missing_dart = sorted(set(dart_graph.reachable) - selected_dart_names)
    if missing_dart or len(dart_selected) != len(dart_graph.reachable):
        raise ComplianceError(
            'Dart 发布范围筛选结果与依赖图不一致：图可达 ' + str(len(dart_graph.reachable)) + '，已解析 ' + str(len(dart_selected)) +
            '；缺失：' + (', '.join(missing_dart) or '(none)')
        )
    cargo_counts: dict[tuple[str, str], int] = {}
    for name, version, _source in cargo_graph.reachable:
        cargo_counts[(name, version)] = cargo_counts.get((name, version), 0) + 1
    cargo_selected = [component for component in cargo_all if (component.name, component.version) in cargo_counts]
    selected_cargo_counts: dict[tuple[str, str], int] = {}
    for component in cargo_selected:
        key = (component.name, component.version)
        selected_cargo_counts[key] = selected_cargo_counts.get(key, 0) + 1
    if selected_cargo_counts != cargo_counts:
        missing = sorted(str(key) for key in set(cargo_counts) - set(selected_cargo_counts))
        extra = sorted(str(key) for key in set(selected_cargo_counts) - set(cargo_counts))
        raise ComplianceError(
            'Rust 发布范围筛选结果与依赖图不一致：图可达 ' + str(len(cargo_graph.reachable)) + '，已解析 ' + str(len(cargo_selected)) +
            '；缺失：' + (', '.join(missing) or '(none)') + '；多出：' + (', '.join(extra) or '(none)')
        )
    return dart_selected, cargo_selected



def _bundle_info(
    path: Path,
    base_dir: Path,
    category: str,
    origin: str,
    ref_root: Optional[str] = None,
    nested: bool = False,
) -> LicenseFile:
    if ref_root is None:
        ref_root = ''
    rel = rel_posix(path, base_dir)
    source_ref = (ref_root.rstrip('/') + '/' + rel) if ref_root else rel
    return LicenseFile(
        name=rel,
        size=path.stat().st_size,
        sha256=sha256_file(path),
        detected_ids=[],
        notice='',
        path=path,
        raw_copyleft_hits=[],
        role=legal_file_role(path.name),
        origin=origin,
        source_ref=source_ref,
        nested=nested,
    )


def populate_bundle_files(
    components: list[Component],
    project_root: Path,
    pub_cache: Path,
    cargo_registry: Path,
    flutter_root: Optional[Path],
) -> list[str]:
    """Attach top-level and nested legal files to components (release scope only).

    Fallback canonical license texts are still selected only from the
    component's top-level files and exactly as before. Nested legal-like files
    are then collected recursively for pub-cache and cargo-registry package
    roots (Flutter SDK packages keep their dedicated LICENSE/AUTHORS layout).
    Returns deferred scan warnings for the caller to attach to the report.
    """
    repo_core, repo_comp = list_legal_files(project_root)
    repo_paths = repo_core + repo_comp
    for component in components:
        entries: list[LicenseFile] = []
        category = ''
        component_ref = ''
        if component.ecosystem == 'dart' and component.source_kind == 'hosted':
            category = 'pub-cache'
            package_dir = pub_cache / (component.name + '-' + component.version)
            component_ref = 'pub.dev/' + package_dir.name
            if package_dir.is_dir():
                core, companions = list_legal_files(package_dir)
                for path in core + companions:
                    entries.append(_bundle_info(path, package_dir, category, 'component', component_ref))
        elif component.ecosystem == 'dart' and component.source_kind == 'sdk':
            category = 'flutter-sdk'
            component_ref = 'flutter-sdk'
            if flutter_root is not None:
                if component.name == 'flutter':
                    primary = flutter_root / 'packages' / 'flutter'
                elif component.name == 'sky_engine':
                    primary = flutter_root / 'bin' / 'cache' / 'pkg' / 'sky_engine'
                else:
                    primary = flutter_root / 'packages' / component.name
                core, companions = list_legal_files(primary)
                if not core:
                    root_core, root_comp = list_legal_files(flutter_root)
                    core = root_core
                    companions = companions + root_comp
                included = set()
                for path in core + companions:
                    key = str(path.resolve()).casefold()
                    if key in included:
                        continue
                    included.add(key)
                    entries.append(_bundle_info(path, flutter_root, category, 'flutter-sdk', ''))
                roles = {info.role for info in entries}
                _root_core, root_comp = list_legal_files(flutter_root)
                for path in root_comp:
                    role = legal_file_role(path.name)
                    if role in roles:
                        continue
                    key = str(path.resolve()).casefold()
                    if key in included:
                        continue
                    included.add(key)
                    entries.append(_bundle_info(path, flutter_root, category, 'flutter-sdk', ''))
                    roles.add(role)
        elif component.ecosystem == 'dart' and component.source_kind == 'path':
            category = 'repository'
            component_ref = 'LICENSE'
            for path in repo_paths:
                entries.append(_bundle_info(path, project_root, category, 'repository-license', ''))
        elif component.ecosystem == 'rust' and component.source_kind == 'registry':
            category = 'cargo-registry'
            crate_dir = find_cargo_crate_dir(cargo_registry, component.name, component.version)
            component_ref = rel_posix(crate_dir, cargo_registry) if crate_dir is not None else component.name + '-' + component.version
            if crate_dir is not None:
                core, companions = list_legal_files(crate_dir)
                for path in core + companions:
                    entries.append(_bundle_info(path, crate_dir, category, 'component', component_ref))
                cargo_toml = crate_dir / 'Cargo.toml'
                if cargo_toml.is_file():
                    match = re.search(r'(?m)^license-file\s*=\s*"([^"]*)"', read_text(cargo_toml))
                    if match:
                        license_path = (crate_dir / match.group(1)).resolve()
                        if license_path.is_file():
                            try:
                                license_path.relative_to(crate_dir.resolve())
                            except ValueError:
                                license_path = None
                            if license_path is not None and not any(info.path is not None and same_file_path(info.path, license_path) for info in entries):
                                entries.append(_bundle_info(license_path, crate_dir, category, 'component', component_ref))
        elif component.ecosystem == 'rust' and component.source_kind == 'local':
            category = 'repository'
            component_ref = 'LICENSE'
            for path in repo_paths:
                entries.append(_bundle_info(path, project_root, category, 'repository-license', ''))
        entries.sort(key=lambda info: (info.name.casefold(), info.name))
        component.bundle_files = entries
        component.bundle_source_category = category
        component.bundle_source_ref = component_ref

    # Components whose crate archives ship no license file but declare a
    # standard SPDX license get the canonical text from another cached crate
    # with the same, exactly detected license. This is explicitly marked as a
    # fallback and requires human review (A6).
    detection_cache: dict[str, list[str]] = {}

    def detected_ids(path: Path) -> list[str]:
        key = str(path)
        if key not in detection_cache:
            detection_cache[key] = detect_license_ids(read_text(path))
        return detection_cache[key]

    for component in components:
        if component.bundle_files or component.unresolved:
            continue
        if component.ecosystem != 'rust' or component.source_kind != 'registry':
            continue
        ids = list(component.license_ids)
        if not ids or any(license_id not in CANONICAL_FALLBACK_LICENSE_IDS for license_id in ids):
            continue
        used_names: set[str] = set()
        chosen: list[LicenseFile] = []
        for license_id in ids:
            candidates: list[tuple[str, str, str, str, str, LicenseFile]] = []
            for other in components:
                if other.ecosystem != 'rust' or other.source_kind != 'registry':
                    continue
                for info in other.bundle_files:
                    if info.role != 'license' or info.origin != 'component' or info.path is None or not info.path.is_file():
                        continue
                    if info.name.casefold() in used_names:
                        continue
                    if detected_ids(info.path) != [license_id]:
                        continue
                    candidates.append((other.name.lower(), other.name, other.version, info.name.casefold(), info.name, info))
            if not candidates:
                chosen = []
                break
            candidates.sort(key=lambda item: item[:5])
            picked = candidates[0][5]
            used_names.add(picked.name.casefold())
            chosen.append(LicenseFile(
                name=picked.name,
                size=picked.size,
                sha256=picked.sha256,
                detected_ids=[license_id],
                notice='',
                path=picked.path,
                raw_copyleft_hits=[],
                role='license',
                origin='canonical-license-fallback',
                source_ref=str(picked.source_ref),
            ))
        if not chosen or len(chosen) != len(ids):
            continue
        component.bundle_files = sorted(chosen, key=lambda info: (info.name.casefold(), info.name))
        component.bundle_fallback = True
        details = '; '.join(info.name + ' <- cargo-registry/' + str(info.source_ref) for info in component.bundle_files)
        component.notes.append(
            'A5 许可证原文包：该 crate 发布包未包含 LICENSE 文件；使用本机缓存中已按许可证文本精确识别为 ' +
            ', '.join(ids) + ' 的标准原文替代（' + details + '），并非该 crate 自带文件；发布前须人工复核（A6）'
        )
        for info in component.bundle_files:
            info.source_ref = str(info.source_ref)

    scan_warnings: list[str] = []
    for component in components:
        source_root: Optional[Path] = None
        if component.ecosystem == 'dart' and component.source_kind == 'hosted':
            source_root = pub_cache / (component.name + '-' + component.version)
        elif component.ecosystem == 'rust' and component.source_kind == 'registry':
            source_root = find_cargo_crate_dir(cargo_registry, component.name, component.version)
        if source_root is None or not source_root.is_dir():
            continue
        found, scan_problems = discover_nested_legal_files(source_root)
        label = component.name + '@' + component.version
        for problem in scan_problems:
            scan_warnings.append(label + ': ' + problem)
        existing_names = {info.name.casefold() for info in component.bundle_files}
        for path in found:
            relative_name = rel_posix(path, source_root)
            key = relative_name.casefold()
            if key in existing_names:
                continue
            component.bundle_files.append(_bundle_info(
                path,
                source_root,
                component.bundle_source_category,
                'component',
                component.bundle_source_ref,
                nested=True,
            ))
            existing_names.add(key)
        component.bundle_files.sort(key=lambda info: (info.name.casefold(), info.name))
    return scan_warnings


@dataclass
class LicenseBundlePlan:
    entries: list[dict[str, Any]]
    writes: dict[str, Path]
    totals: dict[str, Any]
    errors: list[str]
    warnings: list[str]


def plan_license_bundle(
    components: list[Component],
    ffmpeg: dict[str, Any],
    scope_info: dict[str, Any],
) -> LicenseBundlePlan:
    errors: list[str] = []
    warnings: list[str] = []
    entries: list[dict[str, Any]] = []
    writes: dict[str, Path] = {}
    used_dirs: set[str] = set()
    fallback_component_names: list[str] = []
    fallback_files = 0
    missing_components: list[str] = []

    def add_component(
        *,
        bom_ref: str,
        ecosystem: str,
        source_type: str,
        name: str,
        version: str,
        scope: str,
        directory: str,
        source_category: str,
        source_ref: str,
        license_status: str,
        license_ids: list[str],
        license_expression: Optional[str],
        license_display: str,
        files: list[LicenseFile],
        fallback: bool,
        missing_reason: str = '',
    ) -> None:
        nonlocal fallback_files
        key_dir = directory.casefold()
        if key_dir in used_dirs:
            errors.append('许可证原文包目录冲突：' + directory)
        used_dirs.add(key_dir)
        file_dicts: list[dict[str, Any]] = []
        seen_names: set[str] = set()
        sorted_files = sorted(files, key=lambda info: (info.name.casefold(), info.name))
        for info in sorted_files:
            if info.path is None or not info.path.is_file():
                errors.append('许可证原文源文件缺失：' + name + '@' + version + ' ' + info.name)
                continue
            name_key = info.name.casefold()
            if name_key in seen_names:
                errors.append('同一组件许可证原文文件名大小写冲突：' + name + '@' + version + ' ' + info.name)
                continue
            seen_names.add(name_key)
            rel_path = directory + '/' + info.name
            if rel_path in writes:
                errors.append('许可证原文输出路径重复：' + rel_path)
                continue
            writes[rel_path] = info.path
            if info.size <= 0:
                errors.append('许可证原文文件为空：' + rel_path)
            file_entry: dict[str, Any] = {
                'path': rel_path,
                'originalName': info.name.split('/')[-1],
                'role': info.role,
                'bytes': info.size,
                'sha256': info.sha256,
                'origin': info.origin,
            }
            if info.origin == 'canonical-license-fallback':
                file_entry['sourceRef'] = 'canonical-license-text'
                file_entry['fallbackSource'] = info.source_ref
                fallback_files += 1
            else:
                file_entry['sourceRef'] = info.source_ref
            if info.nested:
                file_entry['nested'] = True
            file_dicts.append(file_entry)
        if not file_dicts:
            missing_components.append(name + '@' + version)
            if not missing_reason:
                missing_reason = '未找到可用许可证/法律原文文件'
            errors.append('许可证原文包缺少组件文件：' + name + '@' + version + ' — ' + missing_reason)
        elif not any(item['role'] == 'license' for item in file_dicts):
            missing_reason = missing_reason or '组件目录中只有 NOTICE/AUTHORS 等附属文件，没有 LICENSE 原文'
            errors.append('许可证原文包缺少许可证原文文件：' + name + '@' + version + ' — ' + missing_reason)
        entry: dict[str, Any] = {
            'bomRef': bom_ref,
            'ecosystem': ecosystem,
            'sourceType': source_type,
            'name': name,
            'version': version,
            'scope': scope,
            'directory': directory,
            'sourceCategory': source_category,
            'sourceRef': source_ref,
            'licenseStatus': license_status,
            'licenseIds': license_ids,
            'licenseDisplay': license_display,
            'fallback': bool(fallback),
            'files': file_dicts,
        }
        if license_expression:
            entry['licenseExpression'] = license_expression
        if missing_reason:
            entry['missing'] = missing_reason
        entries.append(entry)
        if fallback:
            fallback_component_names.append(name + '@' + version)

    for component in sorted(components, key=sbom_sort_key):
        directory = bundle_relative_dir(component.ecosystem, component.name, component.version)
        reason = ''
        if component.unresolved:
            reason = '许可证未解析：' + (component.unresolved_reason or 'UNRESOLVED')
        elif component.ecosystem == 'dart' and component.source_kind == 'hosted' and not component.bundle_files:
            reason = '缺少 pub 缓存源码或许可证文件'
        elif not component.bundle_files:
            reason = '缺少许可证/法律原文文件'
        add_component(
            bom_ref=component.bom_ref,
            ecosystem=component.ecosystem,
            source_type=component.source_kind,
            name=component.name,
            version=component.version,
            scope=component.scope,
            directory=directory,
            source_category=component.bundle_source_category,
            source_ref=component.bundle_source_ref,
            license_status='UNRESOLVED' if component.unresolved else 'RESOLVED',
            license_ids=list(component.license_ids),
            license_expression=component.license_expression,
            license_display=component.license_display,
            files=component.bundle_files,
            fallback=component.bundle_fallback,
            missing_reason=reason,
        )

    if ffmpeg.get('status') == 'ok':
        ffmpeg_version = str(ffmpeg.get('version') or '')
        compliance_dir = Path(ffmpeg['compliance_dir'])
        licenses_dir = compliance_dir / 'licenses'
        core, companions = list_legal_files(licenses_dir)
        ffmpeg_files: list[LicenseFile] = []
        for path in core + companions:
            ffmpeg_files.append(_bundle_info(path, licenses_dir, 'ffmpeg-compliance', 'ffmpeg-compliance', 'compliance/licenses'))
        add_component(
            bom_ref='ffmpeg-sidecar@' + ffmpeg_version,
            ecosystem='ffmpeg',
            source_type='ffmpeg-compliance',
            name='FFmpeg',
            version=ffmpeg_version,
            scope='third-party',
            directory=bundle_relative_dir('ffmpeg', 'ffmpeg', ffmpeg_version),
            source_category='ffmpeg-compliance',
            source_ref='compliance/licenses',
            license_status='RESOLVED',
            license_ids=['LGPL-2.1-or-later'],
            license_expression='LGPL-2.1-or-later',
            license_display='LGPL-2.1-or-later',
            files=ffmpeg_files,
            fallback=False,
            missing_reason='' if ffmpeg_files else 'FFmpeg compliance/licenses 中没有许可证文本',
        )
    totals = {
        'components': len(entries),
        'files': len(writes),
        'bytes': sum(int(item['bytes']) for entry in entries for item in entry['files']),
        'missingComponents': len(missing_components),
        'fallbackComponents': len(fallback_component_names),
        'fallbackFiles': fallback_files,
        'nestedFiles': sum(1 for entry in entries for item in entry['files'] if item.get('nested')),
        'nestedComponents': sum(1 for entry in entries if any(item.get('nested') for item in entry['files'])),
    }
    return LicenseBundlePlan(entries=entries, writes=writes, totals=totals, errors=errors, warnings=warnings)


def finalize_license_manifest(plan: LicenseBundlePlan, sbom: dict[str, Any], scope_info: dict[str, Any]) -> dict[str, Any]:
    manifest: dict[str, Any] = {
        'schemaVersion': LICENSE_TEXT_MANIFEST_SCHEMA,
        'generator': {
            'name': GENERATOR_NAME,
            'version': GENERATOR_VERSION,
        },
        'scope': {
            'mode': 'pc-release',
            'label': RELEASE_SCOPE_LABEL,
            'dartRoot': scope_info.get('dart_app_dir', DEFAULT_RELEASE_DART_DIR),
            'dartGraph': 'flutter pub deps --json (root directDependencies closure)',
            'dartGraphSha256': scope_info.get('dart_graph_sha256', ''),
            'cargoManifest': scope_info.get('cargo_manifest', DEFAULT_RELEASE_CARGO_MANIFEST),
            'cargoGraph': 'cargo metadata --filter-platform ' + RELEASE_TARGET + ' (normal kind=null dependencies)',
            'cargoGraphSha256': scope_info.get('cargo_graph_sha256', ''),
            'excluded': {
                'dart': scope_info.get('dart_excluded_count', 0),
                'cargoGraph': scope_info.get('cargo_excluded_count', 0),
                'cargoLockOutsidePlatformGraph': scope_info.get('cargo_lock_not_in_graph', 0),
            },
            'notCovered': 'Android/App, Android Gradle/Maven dependencies, Android Media3 FFmpeg extension, full lockfile dev/test/build dependencies',
        },
        'sbom': {
            'format': 'CycloneDX',
            'specVersion': str(sbom.get('specVersion', '')),
            'serialNumber': str(sbom.get('serialNumber', '')),
            'componentCount': len(sbom.get('components', [])),
        },
        'sourceCategories': {
            'pub-cache': 'PUB_CACHE/hosted/pub.dev (relative paths use pub.dev/<name>-<version>)',
            'cargo-registry': 'CARGO_HOME/registry/src (relative paths keep the registry index directory)',
            'flutter-sdk': 'FLUTTER_ROOT (relative paths use the Flutter SDK layout)',
            'repository': 'repository root',
            'ffmpeg-compliance': 'FFmpeg sidecar package root (compliance/licenses/...)',
        },
        'components': plan.entries,
        'totals': plan.totals,
        'notes': [
            'Each SBOM component (including Flutter SDK packages, first-party workspace packages and the FFmpeg sidecar) has exactly one directory here; manifest.components matches sbom.components by bomRef/name/version.',
            'File names are preserved. Top-level LICENSE/COPYING/UNLICENSE files and NOTICE/AUTHORS/PATENTS/COPYRIGHT companions are bundled; companions are never used for license identification.',
            'Nested legal-like files (file entry nested=true) are recursively collected from pub-cache and cargo-registry component roots; candidates are text files whose basename starts with LICENSE/COPYING/UNLICENSE/NOTICE/AUTHORS/PATENTS/COPYRIGHT or contains license/licence, bounded by depth, 64 files per component and 8 MiB per file, with paths confined below the component root. They preserve relative paths and are never used for license identification.',
            'origin=canonical-license-fallback means the upstream crate archive contained no top-level license file; the canonical text was copied from another cached crate with the exact same license id and chosen before nested files were added. This is a documented limitation requiring human review (A6), not the crate own file.',
            'Root application LICENSE is distributed at the package root and in every first-party component directory; the app itself is SBOM metadata.component, not an SBOM components entry.',
            'No timestamps or local absolute paths are recorded; output is deterministic for the same inputs.',
        ],
    }
    return manifest



FFMPEG_METADATA_KEYS = {
    'ffmpeg_version', 'version', 'license', 'license_expression', 'configure',
    'configure_args', 'configure_command', 'built_utc', 'build_date', 'product',
    'stage', 'decoders', 'demuxers', 'encoders', 'muxers', 'protocols',
    'ffmpeg_exe', 'ffprobe_exe', 'relink_materials', 'compliance_readme',
    'source_archive', 'binaries', 'relink',
}


def _first_value(data: dict[str, Any], keys: Iterable[str]) -> Any:
    for key in keys:
        if key in data and data[key] not in (None, '', [], {}):
            return data[key]
    return None


def _text_value(value: Any) -> str:
    if value is None:
        return ''
    if isinstance(value, (list, tuple)):
        return ', '.join(str(item) for item in value)
    if isinstance(value, dict):
        return json.dumps(value, ensure_ascii=False, sort_keys=True)
    return str(value).strip()


def _resolve_material(path_text: Any, root: Path, compliance: Path) -> Path:
    raw = str(path_text).strip().strip('"').strip("'")
    path = Path(raw)
    if path.is_absolute():
        return path
    for base in (root, compliance):
        candidate = base / path
        if candidate.exists():
            return candidate
    return root / path


def _configure_tokens(configure: str) -> set[str]:
    tokens: set[str] = set()
    for token in re.split(r'\s+', configure):
        token = token.strip().strip('"').strip("'")
        if token:
            tokens.add(token)
    return tokens


def ffmpeg_output_version(text: str, tool: str = 'ffmpeg') -> str:
    match = re.search(r'(?:^|\n)' + re.escape(tool) + r' version\s+([^\s]+)', text)
    return match.group(1).strip() if match else ''


def run_ffmpeg_binary_version(binary: Path) -> tuple[bool, str, str]:
    try:
        proc = subprocess.run([str(binary), '-hide_banner', '-version'], capture_output=True, timeout=20, check=False)
    except Exception as exc:
        return False, '', '执行失败：' + str(exc)
    stdout = proc.stdout.decode('utf-8', errors='replace') if isinstance(proc.stdout, (bytes, bytearray)) else str(proc.stdout or '')
    stderr = proc.stderr.decode('utf-8', errors='replace') if isinstance(proc.stderr, (bytes, bytearray)) else str(proc.stderr or '')
    text = stdout + '\n' + stderr
    if proc.returncode != 0:
        return False, text, '退出码 ' + str(proc.returncode)
    return True, text, ''


def parse_source_archive_text(value: str) -> tuple[str, str]:
    text = str(value or '').strip()
    match = re.match(r'\s*(\S+)(.*)$', text)
    if not match:
        return '', ''
    path_text = match.group(1).strip()
    rest = match.group(2)
    sha_match = re.search(r'sha256\s*[:=]?\s*([0-9a-fA-F]{64})', rest)
    return path_text, (sha_match.group(1).lower() if sha_match else '')


def evaluate_ffmpeg_license(comp: Path, info: dict[str, Any]) -> tuple[str, str]:
    metadata = info['metadata']
    license_text = info['license']
    configure = info['configure']
    observed_configure = ''
    configure_file = comp / 'config' / 'configure.args.txt'
    if configure_file.is_file():
        observed_configure = first_meaningful_line(read_text(configure_file), 8000)
    effective_configure = configure or observed_configure
    problems: list[str] = []
    details: list[str] = []
    if license_text:
        lower = license_text.lower()
        if 'lgpl' not in lower and 'lesser general public license' not in lower:
            problems.append('license 元数据未声明 LGPL：' + license_text)
    elif metadata:
        details.append('license 元数据缺失')
    if not effective_configure:
        details.append('configure 未记录')
    else:
        if not configure and observed_configure:
            details.append('configure 取自 config/configure.args.txt（仅文件线索，未在 manifest 中确认）')
        tokens = _configure_tokens(effective_configure)
        for flag in ('--enable-gpl', '--enable-nonfree', '--enable-version3'):
            if flag in tokens:
                extra = '（LGPLv3/version3 需所有者单独确认）' if flag == '--enable-version3' else ''
                problems.append('configure 含 ' + flag + extra)
        for flag in ('--disable-gpl', '--disable-nonfree', '--disable-version3'):
            if flag not in tokens:
                problems.append('configure 缺少 ' + flag)
    config_h = comp / 'config' / 'config.h'
    config_macros: dict[str, Optional[str]] = {}
    if config_h.is_file():
        text = read_text(config_h)
        for macro in ('CONFIG_GPL', 'CONFIG_NONFREE', 'CONFIG_VERSION3'):
            enabled = re.search(r'(?m)^#define\s+' + macro + r'\s+1\b', text)
            disabled = re.search(r'(?m)^#define\s+' + macro + r'\s+0\b', text)
            if enabled:
                config_macros[macro] = '1'
                problems.append('config.h 显示 ' + macro + '=1')
            elif disabled:
                config_macros[macro] = '0'
                details.append('config.h: ' + macro + '=0')
            else:
                config_macros[macro] = None
    else:
        details.append('未找到 config/config.h')
    config_h_ok = all(config_macros.get(macro) == '0' for macro in ('CONFIG_GPL', 'CONFIG_NONFREE', 'CONFIG_VERSION3'))
    if config_h.is_file() and not config_h_ok:
        details.append('config.h 未同时确认 CONFIG_GPL/CONFIG_NONFREE/CONFIG_VERSION3=0')
    version_file = comp / 'config' / 'ffmpeg-version.txt'
    version_ok = False
    if version_file.is_file():
        text = read_text(version_file)
        missing_flags = [flag for flag in ('--disable-gpl', '--disable-nonfree', '--disable-version3') if flag not in text]
        if missing_flags:
            problems.append('ffmpeg -version 缺少 ' + '、'.join(missing_flags))
        else:
            version_ok = True
            details.append('ffmpeg -version 含 --disable-gpl/--disable-nonfree/--disable-version3')
    else:
        details.append('未找到 config/ffmpeg-version.txt')
    detail = '；'.join(problems + details) if (problems or details) else '无'
    if problems:
        return 'FAIL', detail
    if not metadata:
        return 'PENDING', 'CLEARLY-MARKED 待补：尚无 manifest/license 元数据；' + detail
    if not license_text:
        return 'PENDING', 'CLEARLY-MARKED 待补：缺少 license 元数据；' + detail
    if not effective_configure or not config_h.is_file() or not version_file.is_file() or not config_h_ok or not version_ok:
        return 'PENDING', 'CLEARLY-MARKED 待补：构建配置证据不完整；' + detail
    return 'PASS', detail


def evaluate_ffmpeg_binaries(root: Path, comp: Path, info: dict[str, Any]) -> tuple[str, str]:
    expected = list(info['binaries'])
    if not expected:
        return 'PENDING', 'manifest 未列出 ffmpeg.exe / ffprobe.exe（CLEARLY-MARKED 待补）'
    problems: list[str] = []
    details: list[str] = []
    lower_paths = [str(item['path']).lower() for item in expected]
    if not any(path.endswith('ffmpeg.exe') for path in lower_paths) or not any(path.endswith('ffprobe.exe') for path in lower_paths):
        problems.append('manifest 未同时列出 ffmpeg.exe 与 ffprobe.exe')
    for item in expected:
        path_text = str(item['path'])
        path = _resolve_material(path_text, root, comp)
        declared_sha = str(item.get('sha256') or '').strip().lower()
        declared_bytes = item.get('bytes')
        if not path.is_file():
            problems.append('缺少 ' + path_text)
            continue
        digest = sha256_file(path)
        size = path.stat().st_size
        if not declared_sha:
            problems.append(path_text + ' 在 manifest 中缺少 sha256')
        elif declared_sha != digest:
            problems.append(path_text + ' SHA-256 与 manifest 不一致')
        if declared_bytes is None:
            problems.append(path_text + ' 在 manifest 中缺少 bytes')
        else:
            try:
                if int(declared_bytes) != size:
                    problems.append(path_text + ' 大小与 manifest 不一致')
            except (TypeError, ValueError):
                problems.append(path_text + ' 的 bytes 不是整数')
        details.append(path_text + '（' + fmt_bytes(size) + '；sha256 ' + digest + '）')
    if problems:
        return 'FAIL', '；'.join(problems + details)
    return 'PASS', '；'.join(details)


def evaluate_ffmpeg_license_texts(comp: Path, info: dict[str, Any]) -> tuple[str, str]:
    license_md = comp / 'licenses' / 'LICENSE.md'
    lgpl_text = comp / 'licenses' / 'COPYING.LGPLv2.1'
    missing: list[str] = []
    if not license_md.is_file():
        missing.append('compliance/licenses/LICENSE.md')
    if not lgpl_text.is_file():
        missing.append('compliance/licenses/COPYING.LGPLv2.1')
    if missing:
        return 'PENDING', 'CLEARLY-MARKED 待补：缺少 ' + '、'.join(missing)
    body = read_text(lgpl_text).upper()
    if 'GNU LESSER GENERAL PUBLIC LICENSE' not in body or 'VERSION 2.1' not in body:
        return 'FAIL', 'COPYING.LGPLv2.1 内容未识别为 LGPL-2.1 文本'
    return 'PASS', 'compliance/licenses/LICENSE.md、COPYING.LGPLv2.1 已提供'


def evaluate_ffmpeg_relink(comp: Path, info: dict[str, Any]) -> tuple[str, str]:
    meta = info['metadata']
    missing: list[str] = []
    details: list[str] = []
    script = comp / 'relink' / 'relink-ffmpeg.sh'
    command = comp / 'relink' / 'ffmpeg-link-command.txt'
    if script.is_file() and script.stat().st_size > 0:
        details.append('可重链接脚本 compliance/relink/relink-ffmpeg.sh（' + fmt_bytes(script.stat().st_size) + '）')
    else:
        missing.append('compliance/relink/relink-ffmpeg.sh（非空）')
    if command.is_file() and command.stat().st_size > 0:
        details.append('精确链接命令 compliance/relink/ffmpeg-link-command.txt（' + fmt_bytes(command.stat().st_size) + '）')
    else:
        missing.append('compliance/relink/ffmpeg-link-command.txt（非空）')
    libs_dir = comp / 'relink' / 'libs'
    libs = sorted(libs_dir.glob('*.a')) if libs_dir.is_dir() else []
    nonempty_libs = [lib for lib in libs if lib.stat().st_size > 0]
    info['relink_libs'] = [lib.name for lib in nonempty_libs]
    if nonempty_libs:
        details.append('静态库 ' + str(len(nonempty_libs)) + ' 个（' + ', '.join(lib.name for lib in nonempty_libs) + '）')
    else:
        missing.append('compliance/relink/libs/*.a（非空）')
    include_dir = comp / 'relink' / 'include'
    headers = [path for path in include_dir.rglob('*') if path.is_file()] if include_dir.is_dir() else []
    info['header_count'] = len(headers)
    if headers:
        details.append('头文件 ' + str(len(headers)) + ' 个（compliance/relink/include）')
    else:
        missing.append('compliance/relink/include/ 头文件')
    unstripped = sorted((comp / 'relink' / 'unstripped').glob('*.exe')) if (comp / 'relink' / 'unstripped').is_dir() else []
    if unstripped:
        details.append('unstripped 二进制 ' + str(len(unstripped)) + ' 个：' + ', '.join(path.name for path in unstripped))
    if info['relink_materials']:
        details.append('manifest 声明：' + info['relink_materials'])
    if missing:
        return ('FAIL' if meta else 'PENDING'), '；'.join(missing + details)
    return 'PASS', '；'.join(details)


def evaluate_ffmpeg_source(comp: Path, info: dict[str, Any]) -> tuple[str, str]:
    meta = info['metadata']
    manifest_version = info['version']
    source_parent = comp / 'source'
    source_dir = None
    if manifest_version:
        requested = source_parent / ('ffmpeg-' + manifest_version)
        if requested.is_dir() and (requested / 'configure').is_file():
            source_dir = requested
    elif source_parent.is_dir():
        for candidate in info['source_candidates']:
            path = comp / 'source' / candidate['name']
            if path.is_dir() and (path / 'configure').is_file():
                source_dir = path
                break
    problems: list[str] = []
    details: list[str] = []
    if source_dir is None:
        message = '未找到含 configure 的源码树 source/ffmpeg-' + (manifest_version or '<version>')
        (problems if meta else details).append(message)
    else:
        info['source_dir'] = rel_posix(source_dir, comp)
        source_dir_version = source_dir.name[len('ffmpeg-'):] if source_dir.name.startswith('ffmpeg-') else ''
        info['source_dir_version'] = source_dir_version
        if meta and manifest_version and source_dir_version != manifest_version:
            problems.append('源码树版本 ' + source_dir_version + ' 与 manifest ' + manifest_version + ' 不一致')
        objects = list(source_dir.rglob('*.o'))
        info['object_count'] = len(objects)
        libavcodec = source_dir / 'libavcodec' / 'libavcodec.a'
        if objects:
            details.append('源码树 ' + info['source_dir'] + '（含 configure；.o ' + str(len(objects)) + ' 个' + ('；libavcodec.a 存在' if libavcodec.is_file() else '') + '）')
        else:
            (problems if meta else details).append('源码树未找到 .o 目标文件')
        if not libavcodec.is_file():
            (problems if meta else details).append('源码树未找到 libavcodec/libavcodec.a')
    archive_declared = info['source_archive']
    if archive_declared:
        archive_rel, declared_sha = parse_source_archive_text(archive_declared)
        info['source_archive_path'] = archive_rel
        info['source_archive_declared_sha256'] = declared_sha
        archive_path = _resolve_material(archive_rel, info['root'], comp) if archive_rel else None
        if archive_path is None or not archive_path.is_file():
            (problems if meta else details).append('manifest 声明的源码归档不存在：' + (archive_rel or '<empty>'))
        else:
            actual_sha = sha256_file(archive_path)
            info['source_archive_sha256'] = actual_sha
            if manifest_version and ('ffmpeg-' + manifest_version) not in archive_path.name:
                (problems if meta else details).append('源码归档文件名与 manifest 版本不一致：' + archive_path.name)
            if not declared_sha:
                (problems if meta else details).append('manifest 未声明源码归档 SHA-256')
            elif declared_sha != actual_sha:
                (problems if meta else details).append('源码归档 SHA-256 与 manifest 不一致')
            details.append('源码归档 ' + archive_rel + '（' + fmt_bytes(archive_path.stat().st_size) + '；sha256 ' + actual_sha + '）')
    elif meta:
        problems.append('manifest 未声明 source_archive')
    if problems:
        return ('FAIL' if meta else 'PENDING'), '；'.join(problems + details)
    if not meta:
        return 'PENDING', 'CLEARLY-MARKED 待补：' + ('；'.join(details) if details else '未发现构建元数据')
    return 'PASS', '；'.join(details)


def evaluate_ffmpeg_config_logs(comp: Path, info: dict[str, Any]) -> tuple[str, str]:
    meta = info['metadata']
    required = (
        ('config/configure.args.txt', 'configure 参数'),
        ('config/config.h', 'config.h'),
        ('config/config.mak', 'config.mak'),
        ('config/configure.log', 'configure 日志'),
        ('config/build.log', '构建日志'),
        ('config/relink.log', '重链接日志'),
        ('config/install.log', '安装日志'),
        ('config/ffmpeg-version.txt', '版本记录'),
        ('config/ffmpeg-decoders.txt', '解码器列表'),
        ('config/ffmpeg-license.txt', '许可证输出'),
        ('config/ffmpeg-buildconf.txt', 'buildconf 输出'),
        ('README.md', 'compliance README'),
    )
    missing: list[str] = []
    present: list[str] = []
    for rel, label in required:
        path = comp / rel
        if path.is_file() and path.stat().st_size > 0:
            present.append(label)
        else:
            missing.append('compliance/' + rel + '（非空）')
    problems: list[str] = []
    args_file = comp / 'config' / 'configure.args.txt'
    if meta and info['configure'] and args_file.is_file():
        observed = first_meaningful_line(read_text(args_file), 8000)
        if re.sub(r'\s+', ' ', observed).strip() != re.sub(r'\s+', ' ', info['configure']).strip():
            problems.append('manifest configure 与 config/configure.args.txt 不一致')
    if missing:
        status = 'FAIL' if meta else 'PENDING'
        detail = '缺少 ' + '、'.join(missing) + ('；已发现 ' + '、'.join(present) if present else '')
        if problems:
            detail = '；'.join(problems + [detail])
        return status, detail
    if problems:
        return 'FAIL', '；'.join(problems)
    return 'PASS', str(len(required)) + ' 项配置/日志/README 存在且非空'


def evaluate_ffmpeg_live_binaries(root: Path, comp: Path, info: dict[str, Any]) -> tuple[str, str]:
    if not info['metadata']:
        return 'PENDING', 'CLEARLY-MARKED 待补：没有 manifest，未执行实际二进制核验'
    if not info['run_binary']:
        return 'SKIP', '已跳过实际二进制执行（--no-ffmpeg-exec 或非 Windows 环境）；以版本记录与哈希交叉校验为准'
    binaries = [item for item in info['binaries'] if str(item['path']).lower().endswith('.exe')]
    if not binaries:
        return 'FAIL', 'manifest 未列出可执行 sidecar'
    problems: list[str] = []
    details: list[str] = []
    for item in binaries:
        path = _resolve_material(item['path'], root, comp)
        tool = 'ffprobe' if 'ffprobe' in path.name.lower() else 'ffmpeg'
        if not path.is_file():
            problems.append('缺少 ' + str(item['path']))
            continue
        ok, text, error = run_ffmpeg_binary_version(path)
        version = ffmpeg_output_version(text, tool) if ok else ''
        entry = {'path': str(item['path']), 'tool': tool, 'ok': ok, 'executed': True, 'version': version, 'flags_ok': False, 'error': error}
        if not ok:
            problems.append(tool + ' -version 执行失败：' + (error or '未知错误'))
        else:
            missing_flags = [flag for flag in ('--disable-gpl', '--disable-nonfree', '--disable-version3') if flag not in text]
            enabled_flags = [flag for flag in ('--enable-gpl', '--enable-nonfree', '--enable-version3') if re.search(r'(?<!\S)' + re.escape(flag) + r'(?!\S)', text)]
            entry['flags_ok'] = not missing_flags and not enabled_flags
            if missing_flags:
                problems.append(tool + ' -version 缺少 ' + '、'.join(missing_flags))
            if enabled_flags:
                problems.append(tool + ' -version 含 ' + '、'.join(enabled_flags))
            if info['version'] and version != info['version']:
                problems.append(tool + ' -version=' + (version or '无法解析') + ' 与 manifest=' + str(info['version']) + ' 不一致')
            details.append(tool + ' -version=' + (version or '?') + '（' + str(item['path']) + '）')
        info['live'].append(entry)
    if problems:
        return 'FAIL', '；'.join(problems + details)
    return 'PASS', '；'.join(details)


def evaluate_ffmpeg_version_consistency(comp: Path, info: dict[str, Any]) -> tuple[str, str]:
    meta = info['metadata']
    if not meta:
        return 'PENDING', 'CLEARLY-MARKED 待补：缺少 manifest'
    manifest_version = info['version']
    problems: list[str] = []
    missing: list[str] = []
    details: list[str] = []
    details.append('manifest=' + (manifest_version or 'MISSING'))
    if not manifest_version:
        problems.append('manifest 未声明版本')
    version_file = comp / 'config' / 'ffmpeg-version.txt'
    recorded = ffmpeg_output_version(read_text(version_file), 'ffmpeg') if version_file.is_file() else ''
    info['config_version'] = recorded
    if recorded:
        details.append('config/ffmpeg-version.txt=' + recorded)
        if manifest_version and recorded != manifest_version:
            problems.append('config/ffmpeg-version.txt=' + recorded + ' 与 manifest=' + manifest_version + ' 不一致')
    else:
        missing.append('可解析的 config/ffmpeg-version.txt')
    source_version = info.get('source_dir_version', '')
    if source_version:
        details.append('source tree=ffmpeg-' + source_version)
        if manifest_version and source_version != manifest_version:
            problems.append('源码树版本 ' + source_version + ' 与 manifest ' + manifest_version + ' 不一致')
    else:
        missing.append('源码树版本目录')
    archive_path = info.get('source_archive_path', '')
    if archive_path:
        details.append('source archive=' + Path(archive_path).name)
        if manifest_version and ('ffmpeg-' + manifest_version) not in Path(archive_path).name:
            problems.append('源码归档名 ' + Path(archive_path).name + ' 与 manifest 版本不一致')
    else:
        missing.append('manifest source_archive')
    executed = [entry for entry in info.get('live', []) if entry.get('executed')]
    if executed:
        details.append('live -version=' + ', '.join(entry['tool'] + ':' + (entry.get('version') or '?') for entry in executed))
        for entry in executed:
            if manifest_version and entry.get('version') and entry['version'] != manifest_version:
                problems.append(entry['tool'] + ' -version=' + entry['version'] + ' 与 manifest=' + manifest_version + ' 不一致')
            if not entry.get('version'):
                missing.append(entry['tool'] + ' -version 无法解析')
    elif info.get('run_binary'):
        missing.append('实际二进制 -version 输出')
    else:
        details.append('实际二进制执行已跳过（SKIP；非 Windows 或 --no-ffmpeg-exec）')
    detail = '；'.join(problems + missing + details) if (problems or missing or details) else '无'
    if problems:
        return 'FAIL', detail
    if missing:
        return 'PENDING', 'CLEARLY-MARKED 待补：' + detail
    return 'PASS', detail


def evaluate_ffmpeg_sha256sums(root: Path, comp: Path, info: dict[str, Any]) -> tuple[str, str]:
    meta = info['metadata']
    sums_path = root / 'SHA256SUMS.txt'
    if not sums_path.is_file():
        return ('FAIL' if meta else 'PENDING'), '缺少 SHA256SUMS.txt，无法交叉校验材料哈希'
    entries: list[tuple[str, str]] = []
    bad_lines = 0
    for raw in read_text(sums_path).splitlines():
        line = raw.strip()
        if not line:
            continue
        match = re.match(r'^([0-9a-fA-F]{64})\s+\*?(.+?)\s*$', line)
        if not match:
            bad_lines += 1
            continue
        entries.append((match.group(1).lower(), match.group(2).replace('\\', '/')))
    failures: list[str] = []
    if bad_lines:
        failures.append(str(bad_lines) + ' 行无法解析')
    for digest, rel in entries:
        path = root / rel
        if not path.is_file():
            failures.append('缺少 ' + rel)
            continue
        if sha256_file(path) != digest:
            failures.append(rel + ' SHA-256 不匹配')
    required = ['manifest.json', 'bin/ffmpeg.exe', 'bin/ffprobe.exe']
    if info['version']:
        required.append('compliance/source/ffmpeg-' + info['version'] + '.tar.xz')
    listed = {rel for _, rel in entries}
    for req in required:
        if req not in listed:
            failures.append('未列出 ' + req)
    summary = 'SHA256SUMS.txt 校验 ' + str(len(entries)) + ' 条'
    if failures:
        return 'FAIL', summary + '，失败 ' + str(len(failures)) + '：' + '；'.join(failures[:8])
    if not entries:
        return ('FAIL' if meta else 'PENDING'), summary + '：无有效条目'
    return 'PASS', summary + ' 全部匹配（含 manifest、二进制、源码归档与材料文件）'


def collect_ffmpeg(compliance_dir: Path, explicit_metadata: Optional[Path] = None, run_binary: bool = True) -> dict[str, Any]:
    comp = compliance_dir
    root = comp.parent if comp.name.lower() == 'compliance' else comp
    info: dict[str, Any] = {
        'compliance_dir': comp, 'root': root, 'exists': comp.is_dir(),
        'metadata_path': None, 'metadata_source': '', 'metadata': {},
        'metadata_sha256': '', 'manifest_sha256': '', 'run_binary': bool(run_binary and os.name == 'nt'),
        'metadata_errors': [], 'partial_files': [], 'source_candidates': [],
        'checks': [], 'problems': [], 'status': 'pending', 'status_label': '',
        'version': '', 'license': '', 'configure': '', 'built_utc': '',
        'decoders': '', 'demuxers': '', 'encoders': '', 'muxers': '', 'protocols': '',
        'binaries': [], 'relink_materials': '', 'compliance_readme': '',
        'source_archive': '', 'notes': [], 'live': [], 'config_version': '',
        'source_dir': '', 'source_dir_version': '', 'object_count': 0,
        'source_archive_path': '', 'source_archive_declared_sha256': '', 'source_archive_sha256': '',
        'relink_libs': [], 'header_count': 0,
    }
    metadata_candidates: list[Path] = []
    if explicit_metadata is not None:
        metadata_candidates.append(explicit_metadata)
    metadata_candidates += [
        root / 'manifest.json',
        comp / 'ffmpeg-compliance.json',
        comp / 'compliance.json',
        comp / 'metadata.json',
        comp / 'manifest.json',
        root / 'ffmpeg-compliance.json',
        root / 'compliance.json',
    ]
    for base in (comp, root):
        if base.is_dir():
            for path in sorted(base.glob('*.json'), key=lambda p: p.name.lower()):
                if path not in metadata_candidates:
                    metadata_candidates.append(path)
    meta: Optional[dict[str, Any]] = None
    meta_path: Optional[Path] = None
    for path in metadata_candidates:
        if not path.is_file():
            continue
        try:
            data = json.loads(read_text(path))
        except Exception as exc:
            info['metadata_errors'].append(rel_posix(path, root) + ': JSON 解析失败: ' + str(exc))
            continue
        if isinstance(data, dict) and any(key in data for key in FFMPEG_METADATA_KEYS):
            meta = data
            meta_path = path
            break
    if meta is not None and meta_path is not None:
        info['metadata'] = meta
        info['metadata_path'] = rel_posix(meta_path, root)
        info['metadata_source'] = '元数据文件 ' + info['metadata_path']
        info['metadata_sha256'] = sha256_file(meta_path)
        root_manifest = root / 'manifest.json'
        info['manifest_sha256'] = sha256_file(root_manifest) if root_manifest.is_file() else info['metadata_sha256']
        info['version'] = _text_value(_first_value(meta, ['ffmpeg_version', 'version', 'ffmpeg-version']))
        info['license'] = _text_value(_first_value(meta, ['license', 'license_expression', 'licenses']))
        configure_value = _first_value(meta, ['configure', 'configure_args', 'configure_command'])
        if isinstance(configure_value, (list, tuple)):
            info['configure'] = ' '.join(str(item) for item in configure_value)
        else:
            info['configure'] = _text_value(configure_value)
        info['built_utc'] = _text_value(_first_value(meta, ['built_utc', 'built_at', 'build_date', 'created_at']))
        for field_name, keys in (
            ('decoders', ['decoders', 'enabled_decoders']),
            ('demuxers', ['demuxers', 'enabled_demuxers']),
            ('encoders', ['encoders', 'enabled_encoders']),
            ('muxers', ['muxers', 'enabled_muxers']),
            ('protocols', ['protocols', 'enabled_protocols']),
        ):
            info[field_name] = _text_value(_first_value(meta, keys))
        raw_binaries: list[Any] = []
        for key in ('ffmpeg_exe', 'ffprobe_exe'):
            value = meta.get(key)
            if isinstance(value, dict):
                raw_binaries.append(value)
            elif isinstance(value, str):
                raw_binaries.append({'path': value})
        extra_binaries = meta.get('binaries')
        if isinstance(extra_binaries, list):
            raw_binaries.extend(item for item in extra_binaries if isinstance(item, (dict, str)))
        elif isinstance(extra_binaries, dict):
            for key in sorted(extra_binaries):
                value = extra_binaries[key]
                if isinstance(value, dict):
                    raw_binaries.append(value)
                elif isinstance(value, str):
                    raw_binaries.append({'path': value})
        seen_paths: set[str] = set()
        for item in raw_binaries:
            if isinstance(item, str):
                item = {'path': item}
            path_text = str(item.get('path') or item.get('file') or '').strip()
            if not path_text or path_text in seen_paths:
                continue
            seen_paths.add(path_text)
            info['binaries'].append({
                'path': path_text,
                'bytes': item.get('bytes'),
                'sha256': item.get('sha256'),
                'resolved': _resolve_material(path_text, root, comp),
            })
        info['relink_materials'] = _text_value(_first_value(meta, ['relink_materials', 'relink', 'relink_material']))
        info['compliance_readme'] = _text_value(_first_value(meta, ['compliance_readme']))
        info['source_archive'] = _text_value(_first_value(meta, ['source_archive', 'source', 'source_path']))
    source_parent = comp / 'source'
    if source_parent.is_dir():
        for directory in sorted((p for p in source_parent.iterdir() if p.is_dir()), key=lambda p: p.name):
            if not directory.name.startswith('ffmpeg-'):
                continue
            candidate = {
                'name': directory.name,
                'rel': rel_posix(directory, comp),
                'version': '',
                'has_configure': (directory / 'configure').is_file(),
                'has_lgpl_text': (directory / 'COPYING.LGPLv2.1').is_file(),
            }
            for version_file in ('RELEASE', 'FF_VERSION'):
                path = directory / version_file
                if path.is_file():
                    candidate['version'] = first_meaningful_line(read_text(path), 40)
                    break
            info['source_candidates'].append(candidate)
    for rel, label in (
        ('README.md', 'compliance README'),
        ('config/configure.args.txt', 'configure 参数记录'),
        ('config/config.h', '构建 config.h'),
        ('config/ffmpeg-version.txt', 'ffmpeg -version 输出'),
        ('config/ffmpeg-license.txt', 'ffmpeg -license 输出'),
        ('config/ffmpeg-decoders.txt', 'ffmpeg -decoders 输出'),
        ('relink/relink-ffmpeg.sh', '可重链接脚本'),
        ('relink/ffmpeg-link-command.txt', '链接命令记录'),
        ('licenses/COPYING.LGPLv2.1', 'LGPL-2.1 文本'),
    ):
        path = comp / rel
        if path.is_file():
            info['partial_files'].append(label + '（' + rel + '）')
    libs_dir = comp / 'relink' / 'libs'
    if libs_dir.is_dir() and any(libs_dir.glob('*.a')):
        info['partial_files'].append('静态库（relink/libs/*.a）')
    for name in ('ffmpeg.exe', 'ffprobe.exe'):
        for label, path in (('bin/' + name, root / 'bin' / name), ('compliance/bin/' + name, comp / 'bin' / name)):
            if path.is_file():
                info['partial_files'].append(label)
    checks: list[dict[str, str]] = []
    def add_check(name: str, status: str, detail: str) -> None:
        checks.append({'name': name, 'status': status, 'detail': detail})
    add_check('构建元数据（manifest / ffmpeg-compliance）',
              'PASS' if meta is not None else 'PENDING',
              ('已读取 ' + str(info['metadata_path']) + '；sha256 ' + str(info['metadata_sha256'])) if meta is not None else '未发现 manifest.json / ffmpeg-compliance.json；无法证明构建版本、configure 或材料完整性（CLEARLY-MARKED 待补）')
    live_status, live_detail = evaluate_ffmpeg_live_binaries(root, comp, info)
    config_status, config_detail = evaluate_ffmpeg_config_logs(comp, info)
    texts_status, texts_detail = evaluate_ffmpeg_license_texts(comp, info)
    relink_status, relink_detail = evaluate_ffmpeg_relink(comp, info)
    source_status, source_detail = evaluate_ffmpeg_source(comp, info)
    version_status, version_detail = evaluate_ffmpeg_version_consistency(comp, info)
    license_status, license_detail = evaluate_ffmpeg_license(comp, info)
    binary_status, binary_detail = evaluate_ffmpeg_binaries(root, comp, info)
    sums_status, sums_detail = evaluate_ffmpeg_sha256sums(root, comp, info)
    add_check('版本一致性（manifest / 构建版本记录 / 源码树 / 源码归档 / 实际二进制）', version_status, version_detail)
    add_check('configure 记录', 'PASS' if info['configure'] else 'PENDING', info['configure'] if info['configure'] else 'CLEARLY-MARKED 待补')
    add_check('许可证核验（仅 LGPL；禁止 GPL/nonfree/version3）', license_status, license_detail)
    add_check('PC 二进制（manifest 必填 sha256/bytes 并匹配实际文件）', binary_status, binary_detail)
    add_check('实际二进制 -version（ffmpeg.exe / ffprobe.exe）', live_status, live_detail)
    add_check('构建配置、日志与 README（非空）', config_status, config_detail)
    add_check('LGPL 许可证文本', texts_status, texts_detail)
    add_check('可重链接材料（静态 exe 也需）', relink_status, relink_detail)
    add_check('对应源码与源码归档哈希', source_status, source_detail)
    add_check('SHA256SUMS.txt 交叉校验（manifest/二进制/源码/材料）', sums_status, sums_detail)
    info['checks'] = checks
    info['problems'] = [check['name'] + ': ' + check['detail'] for check in checks if check['status'] not in ('PASS', 'SKIP')]
    if meta is None:
        info['status'] = 'incomplete' if info['partial_files'] else 'pending'
    elif any(check['status'] == 'FAIL' for check in checks):
        info['status'] = 'invalid'
    elif all(check['status'] in ('PASS', 'SKIP') for check in checks):
        info['status'] = 'ok'
    else:
        info['status'] = 'incomplete'
    info['status_label'] = {
        'ok': '材料齐全并通过实际二进制/哈希交叉校验（仍需发布前人工复核）',
        'incomplete': 'CLEARLY-MARKED 待补（构建/材料不完整）',
        'invalid': 'CLEARLY-MARKED 不合规（存在 GPL/nonfree、版本/哈希不一致或配置矛盾）',
        'pending': 'CLEARLY-MARKED 待补（尚未发现构建元数据）',
    }.get(info['status'], info['status'])
    if info['status'] == 'ok' and not info['run_binary']:
        info['status_label'] = '材料齐全（未执行实际二进制 -version：非 Windows 或 --no-ffmpeg-exec；已用版本记录/源码/哈希交叉校验，仍需人工复核）'
    if info['metadata_errors']:
        info['notes'].extend(info['metadata_errors'])
    if not info['run_binary']:
        info['notes'].append('实际二进制执行被跳过（非 Windows 或使用 --no-ffmpeg-exec）；状态中的 ok 依赖构建版本记录、源码树/归档与 SHA256SUMS 交叉校验。')
    if info['status'] != 'ok':
        info['notes'].append('在 FFmpeg 构建记录与合规材料齐备、版本/哈希交叉校验通过前，不得发布包含 FFmpeg sidecar 或 Media3 FFmpeg 扩展的构建物（计划 01 §6.4(2)）。')
    if info['status'] == 'ok':
        info['notes'].append('状态由 manifest、config/ffmpeg-version.txt、源码树与归档哈希、SHA256SUMS.txt 及实际二进制 -version 交叉校验得出；发布前仍须人工复核。')
    return info


def sum_stat(stats: list[dict[str, Any]], key: str) -> int:
    return sum(int(stat.get(key, 0)) for stat in stats)


def component_sort_key(component: Component) -> tuple[str, str, str, str]:
    return (component.name.lower(), component.name, component.version, component.extra.get('pm:path', ''))


def component_groups(components: list[Component]) -> dict[str, list[Component]]:
    groups: dict[str, list[Component]] = {
        'dart_hosted': sorted((c for c in components if c.ecosystem == 'dart' and c.source_kind == 'hosted'), key=component_sort_key),
        'dart_sdk': sorted((c for c in components if c.ecosystem == 'dart' and c.source_kind == 'sdk'), key=component_sort_key),
        'dart_path': sorted((c for c in components if c.ecosystem == 'dart' and c.source_kind == 'path'), key=component_sort_key),
        'dart_other': sorted((c for c in components if c.ecosystem == 'dart' and c.source_kind not in ('hosted', 'sdk', 'path')), key=component_sort_key),
        'rust_registry': sorted((c for c in components if c.ecosystem == 'rust' and c.source_kind == 'registry'), key=component_sort_key),
        'rust_local': sorted((c for c in components if c.ecosystem == 'rust' and c.source_kind == 'local'), key=component_sort_key),
        'rust_other': sorted((c for c in components if c.ecosystem == 'rust' and c.source_kind not in ('registry', 'local')), key=component_sort_key),
    }
    groups['unresolved'] = sorted((c for c in components if c.unresolved), key=lambda c: (c.ecosystem, c.source_kind, component_sort_key(c)))
    groups['third_party'] = sorted(
        groups['dart_hosted'] + groups['dart_sdk'] + groups['dart_other'] + groups['rust_registry'] + groups['rust_other'],
        key=lambda c: (c.ecosystem, c.source_kind, component_sort_key(c)),
    )
    groups['first_party'] = sorted(groups['dart_path'] + groups['rust_local'], key=lambda c: (c.ecosystem, c.source_kind, component_sort_key(c)))
    return groups


def license_summary(component: Component, max_files: int = 4) -> str:
    if not component.license_files:
        if component.ecosystem == 'rust' and component.license_expression:
            return 'Cargo.toml 声明许可证；本地无独立 LICENSE 文件'
        return '本地无独立 LICENSE 文件'
    parts: list[str] = []
    for info in component.license_files[:max_files]:
        parts.append(info.name + '（' + fmt_bytes(info.size) + '；sha256 ' + info.sha256[:16] + '…；版权/说明：' + notice_summary(info) + '）')
    if len(component.license_files) > max_files:
        parts.append('另有 ' + str(len(component.license_files) - max_files) + ' 个文件')
    return '；'.join(parts)


def source_cell(component: Component) -> str:
    if component.purl:
        return component.purl
    return '缺 purl；' + (component.source_url or '来源不明')


def component_table_rows(components: list[Component], scope_info: Optional[dict[str, Any]] = None) -> list[list[Any]]:
    rows: list[list[Any]] = []
    release = bool(scope_info and scope_info.get('mode') == 'release')
    for index, component in enumerate(components, 1):
        license_text = component.license_display
        if component.unresolved:
            license_text = 'UNRESOLVED — ' + (component.unresolved_reason or '原因未记录')
        elif component.ecosystem == 'dart' and component.source_kind in ('hosted', 'sdk'):
            license_text += ' †'
        elif component.ecosystem == 'rust' and component.source_kind in ('registry', 'other') and 'license-file' in component.license_resolution:
            license_text += ' ‡'
        if release:
            if component.ecosystem == 'dart':
                lock_cell = str(scope_info.get('dart_lockfile', 'apps/pc/pubspec.lock')) + '（运行期依赖图可达）'
            else:
                lock_cell = str(scope_info.get('cargo_lockfile', 'apps/pc/rust/Cargo.lock')) + '（normal 依赖可达）'
        else:
            lock_files = sorted(component.lockfile_deps)
            all_deps = sorted({dep for deps in component.lockfile_deps.values() for dep in deps})
            if len(lock_files) <= 2:
                lock_cell = '；'.join(rel + ' [' + ', '.join(sorted(component.lockfile_deps[rel])) + ']' for rel in lock_files)
            else:
                lock_cell = str(len(lock_files)) + ' 个锁文件；依赖类型: ' + ', '.join(all_deps)
            if not lock_cell:
                lock_cell = '；'.join(component.lockfiles)
        rows.append([
            index,
            component.name,
            component.version,
            license_text,
            source_cell(component),
            lock_cell,
            license_summary(component),
        ])
    return rows


COMPONENT_TABLE_HEADERS = ['#', '组件', '版本', '许可证', '来源（purl 或本地来源）', '锁文件（依赖类型）', '本地许可证文本摘要']
RELEASE_COMPONENT_TABLE_HEADERS = ['#', '组件', '版本', '许可证', '来源（purl 或本地来源）', '发布依赖图输入（锁文件）', '本地许可证文本摘要']


def render_component_section(title: str, note: str, components: list[Component], scope_info: Optional[dict[str, Any]] = None) -> list[str]:
    lines = ['### ' + title + '（' + str(len(components)) + ' 个）', '']
    if note:
        lines.extend([note, ''])
    if not components:
        lines.extend(['_无_', ''])
        return lines
    headers = RELEASE_COMPONENT_TABLE_HEADERS if (scope_info and scope_info.get('mode') == 'release') else COMPONENT_TABLE_HEADERS
    lines.append(md_table(headers, component_table_rows(components, scope_info), max_len=260))
    lines.append('')
    return lines


def scan_copyleft(components: list[Component]) -> tuple[list[Component], list[Component]]:
    gpl_hits: list[Component] = []
    mpl_hits: list[Component] = []
    for component in components:
        if component.unresolved:
            continue
        tokens = list(component.license_ids)
        if component.license_expression:
            tokens.extend(expression_ids(component.license_expression))
        if any(GPLISH_RE.search(token) for token in tokens):
            gpl_hits.append(component)
        if any(token.startswith(('MPL', 'EPL', 'CDDL', 'CPL', 'OSL', 'CC-BY-SA')) for token in tokens):
            mpl_hits.append(component)
    return gpl_hits, mpl_hits


def _raw_copyleft_by_blocking(components: list[Component], blocking: bool) -> list[tuple[Component, LicenseFile, list[str]]]:
    hits: list[tuple[Component, LicenseFile, list[str]]] = []
    for component in components:
        for info in component.license_files:
            if not info.raw_copyleft_hits:
                continue
            if 'MPL-2.0' in component.license_ids or 'MPL-2.0' in (info.detected_ids or []):
                continue
            labels = [label for label in info.raw_copyleft_hits if (label in RAW_COPYLEFT_BLOCKING_LABELS) == blocking]
            if labels:
                hits.append((component, info, labels))
    return hits


def scan_raw_copyleft(components: list[Component]) -> list[tuple[Component, LicenseFile, list[str]]]:
    return _raw_copyleft_by_blocking(components, True)


def scan_raw_copyleft_mentions(components: list[Component]) -> list[tuple[Component, LicenseFile, list[str]]]:
    return _raw_copyleft_by_blocking(components, False)


def license_sample_label(component: Component, info: LicenseFile) -> str:
    if component.ecosystem == 'dart':
        if component.source_kind == 'hosted':
            return 'pub.dev/' + component.name + '-' + component.version + '/' + info.name
        if component.source_kind == 'sdk':
            return 'flutter-sdk/' + info.name
        if component.source_kind == 'path':
            return 'repo/' + component.name + '/' + info.name
    else:
        if component.source_kind in ('registry', 'other'):
            return 'cargo/' + component.cache_rel_dir + '/' + info.name
        if component.source_kind == 'local':
            return 'repo/' + component.name + '/' + info.name
    return info.name


def pick_license_sample(license_id: str, components: list[Component]) -> Optional[tuple[Component, LicenseFile]]:
    candidates: list[tuple[float, str, str, str, str, Component, LicenseFile]] = []
    for component in components:
        if license_id not in component.license_ids:
            continue
        for info in component.license_files:
            if info.path is None or not info.path.is_file():
                continue
            if info.size > 300000:
                continue
            if info.detected_ids and license_id not in info.detected_ids:
                continue
            score = 0.0
            if info.detected_ids == [license_id]:
                score += 100
            elif license_id in info.detected_ids:
                score += 50
            normalized_id = license_id.lower().replace('-', '').replace('.', '')
            normalized_name = info.name.lower().replace('-', '').replace('.', '')
            if normalized_id in normalized_name:
                score += 30
            if info.name.upper() in ('LICENSE', 'LICENSE.MD', 'LICENSE.TXT'):
                score += 10
            if info.notice:
                score += 40
            score -= info.size / 10000.0
            candidates.append((-score, component.ecosystem, component.name.lower(), component.version, info.name, component, info))
    if not candidates:
        return None
    candidates.sort(key=lambda item: item[:5])
    return candidates[0][5], candidates[0][6]


def find_ffmpeg_lgpl_text(ffmpeg: dict[str, Any]) -> Optional[Path]:
    comp = ffmpeg['compliance_dir']
    candidates = [comp / 'licenses' / 'COPYING.LGPLv2.1']
    for candidate in ffmpeg['source_candidates']:
        candidates.append(comp / 'source' / candidate['name'] / 'COPYING.LGPLv2.1')
    for path in candidates:
        if path.is_file():
            return path
    return None


def render_notices_overview(
    components: list[Component],
    groups: dict[str, list[Component]],
    dart_stats: list[dict[str, Any]],
    cargo_stats: list[dict[str, Any]],
    skipped_dart_locks: list[str],
    skipped_cargo_locks: list[str],
    unlocked_manifests: list[str],
    repo_license: dict[str, Any],
    readme_check: dict[str, Any],
    ffmpeg: dict[str, Any],
    include_build_tools: bool,
) -> list[str]:
    lines: list[str] = []
    lines.extend([
        '# 第三方组件与开源许可证声明（THIRD_PARTY_NOTICES）',
        '',
        '> 自动生成，请勿手工编辑。生成器：`scripts/generate-release-compliance.py` v' + GENERATOR_VERSION + '（仅 Python 标准库，无网络访问）。',
        '> 配套机器可读清单：[sbom.cdx.json](sbom.cdx.json)（CycloneDX 1.5）。本文件为确定性输出：固定排序、不写入运行时间戳。',
        '> **范围：全量 lockfile 审计口径（`--scope full`，不是发布口径）** — 包含所发现全部 Dart/Rust 锁文件及其 dev/test/build 依赖；默认发布口径为 `--scope release`（PC release 依赖图）。本口径不生成也不校验 `license-texts/`。',
        '> Android Gradle/Maven 依赖与 Android Media3 FFmpeg 扩展未被任何口径覆盖；发布前仍需人工/法务复核与 Android 合规（S5 发布门禁未通过，详见 `docs/release/README.md`）。',
        '',
        '## 1. 仓库许可证、纳入范围与数量对账',
        '',
        '- 项目自身许可证：**MIT**，版权人 `a845742985`，版权年份 `2026`；全文见 [LICENSE](../../LICENSE)。',
    ])
    if repo_license['pass']:
        lines.append('- 仓库 LICENSE 校验：**PASS** — 自动识别为 MIT；包含版权人 `a845742985`；版权行：`' + (repo_license['copyright_line'] or '') + '`。')
    else:
        lines.append('- 仓库 LICENSE 校验：**FAIL** — ' + '；'.join(repo_license['problems']) + '。发布前必须修正；`--strict` 会阻断发布。')
    if readme_check['pass']:
        lines.append('- README 一致性辅助检查：**PASS** — README.md 提及 MIT 与版权人 a845742985，且包含根下载/隐私指引。')
    else:
        lines.append('- README 一致性辅助检查：**WARN（非门禁）** — ' + '；'.join(readme_check['issues']) + '。根 README/下载说明归 S5-01/S5-03 更新，本生成器只告警、不阻断 `--strict`。')
    lines.extend([
        '- 配套产品声明（离线文案）：[学习声明](legal/learning.md)、[免责声明](legal/disclaimer.md)、[隐私说明](legal/privacy.md)、[开源许可与第三方声明](legal/licenses.md)。',
        '- 说明：学习声明是开发目的说明，不构成额外许可限制；项目自身代码仍按 MIT 许可证提供。',
        '',
        '### 1.1 纳入的锁定文件与条目统计',
        '',
    ])
    table_rows: list[list[Any]] = []
    for stat in dart_stats:
        table_rows.append([stat['lockfile'], stat['total'], stat['hosted'], stat['sdk'], stat['path'], '—', '—'])
    for stat in cargo_stats:
        table_rows.append([stat['lockfile'], stat['total'], '—', '—', '—', stat['registry'], stat['local']])
    lines.append(md_table(['Lockfile', '条目数', 'hosted', 'sdk', 'path', 'registry', 'local'], table_rows))
    lines.extend([
        '',
        '- 自动发现范围：`apps/*`、`packages/*`、`services/*`、`plugins/*`、`native/*` 下的 `pubspec.lock`（同目录需有 `pubspec.yaml`）与 `Cargo.lock`；跳过 hidden、`build`、`ephemeral`、`.dart_tool`、`target`、`node_modules` 等目录。',
    ])
    if not include_build_tools:
        lines.append('- `cargokit` 随源码 vendored 的构建工具默认不纳入（可用 `--include-build-tools` 显式纳入）；它不随产品分发。')
    if skipped_dart_locks or skipped_cargo_locks:
        lines.append('- 已排除的锁定文件：' + '、'.join('`' + item + '`' for item in sorted(skipped_dart_locks + skipped_cargo_locks)) + '。')
    if unlocked_manifests:
        lines.append('- 发现 `pubspec.yaml` 但无 `pubspec.lock`（未纳入）：' + '、'.join('`' + item + '`' for item in unlocked_manifests) + '。')
    lines.extend([
        '- 不在自动清单内：Android Gradle/Maven 依赖（Media3/ExoPlayer、AndroidX、Kotlin 等）不由 `pubspec.lock`/`Cargo.lock` 记录，Android 发布前必须用 Gradle 依赖报告补入本文件与 SBOM；Android Media3 FFmpeg 扩展的合规材料也不在本生成器覆盖内。PC FFmpeg sidecar 在 §7 自动核对，并在状态 `ok` 时作为 SBOM 组件纳入。',
        '',
        '### 1.2 数量对账',
        '',
    ])
    third_party = len(groups['third_party'])
    first_party = len(groups['first_party'])
    total_unique = len(components)
    dart_total = sum_stat(dart_stats, 'total')
    cargo_total = sum_stat(cargo_stats, 'total')
    aggregate_rows = [
        ['Dart', 'hosted（pub.dev）', sum_stat(dart_stats, 'hosted'), len(groups['dart_hosted']), '第三方'],
        ['Dart', 'sdk（Flutter SDK）', sum_stat(dart_stats, 'sdk'), len(groups['dart_sdk']), '第三方（SDK）'],
        ['Dart', 'path', sum_stat(dart_stats, 'path'), len(groups['dart_path']), '项目自有（非第三方）'],
        ['Dart', 'other', sum_stat(dart_stats, 'other'), len(groups['dart_other']), '第三方（来源未知）'],
        ['Rust', 'registry（crates.io）', sum_stat(cargo_stats, 'registry'), len(groups['rust_registry']), '第三方'],
        ['Rust', 'local', sum_stat(cargo_stats, 'local'), len(groups['rust_local']), '项目自有（非第三方）'],
        ['Rust', 'other', sum_stat(cargo_stats, 'other'), len(groups['rust_other']), '第三方（来源未知）'],
        ['合计', '—', dart_total + cargo_total, total_unique, '第三方 ' + str(third_party) + '；项目自有 ' + str(first_party)],
    ]
    lines.append(md_table(['生态', '来源', 'lockfile 条目数（跨 lockfile 重复计数）', '唯一组件数', '归类'], aggregate_rows))
    direct_dev = direct_dev_only_dart(components)
    ffmpeg_component_present = ffmpeg.get('status') == 'ok'
    sbom_components = total_unique + (1 if ffmpeg_component_present else 0)
    lines.extend([
        '',
        '- 唯一组件合计（锁定文件）：**' + str(total_unique) + '** = 第三方 **' + str(third_party) + '**（Dart hosted ' + str(len(groups['dart_hosted'])) + '、Flutter SDK ' + str(len(groups['dart_sdk'])) + '、Rust registry ' + str(len(groups['rust_registry'])) + '、其他 ' + str(len(groups['dart_other']) + len(groups['rust_other'])) + '）+ 项目自有 **' + str(first_party) + '**（Dart path ' + str(len(groups['dart_path'])) + '、Rust local ' + str(len(groups['rust_local'])) + '）。',
        '- UNRESOLVED：**' + str(len(groups['unresolved'])) + '**（清单见 §5）。',
        '- FFmpeg sidecar 合规材料：**' + str(ffmpeg.get('status_label', ffmpeg.get('status', ''))) + '**（`' + str(ffmpeg.get('status', '')) + '`；见 §7）。',
        '- 配套 SBOM：`sbom.cdx.json`（CycloneDX 1.5，`components` 共 **' + str(sbom_components) + '** 个 = 锁定文件组件 ' + str(total_unique) + ' 个 + ' + ('FFmpeg sidecar 组件 1 个' if ffmpeg_component_present else 'FFmpeg 侧未纳入（状态非 ok）') + '；根应用在 `metadata.component`；FFmpeg 组件含两个二进制的 SHA-256、LGPL-2.1-or-later 表达式、configure/重链接材料/源码归档属性，详见 §7 与附录 C）。',
        '',
        '### 1.3 依赖范围说明（dev/test/build 依赖也计入）',
        '',
        '- 本清单是所发现 lockfile 的全集，包含 Dart dev/test 依赖（如 test、flutter_lints、build_runner、analyzer 等）与 Rust Cargo.lock 的 dev/build 依赖；**不等于随产品分发的组件集**。S5-03 发布流水线必须按 release 依赖图（如 `dart pub deps` / `cargo metadata --filter-platform`）拆分发布 SBOM 与随附许可证。',
        '- Dart 中仅以 `direct dev` 出现（在全部纳入 lockfile 中）的组件共 ' + str(len(direct_dev)) + ' 个：' + ('、'.join('`' + name + '`' for name in direct_dev) if direct_dev else '无') + '。',
        '- SBOM 组件属性 `pm:dependency-kinds`、`pm:direct-dev-only` 与 metadata 的 `pm:direct-dev-only-dart` 提供机器可读标记；Rust 依赖未按 dev/build 分类（`pm:dependency-kinds` 标注为 not classified）。',
        '',
        '## 2. 许可证识别方法、限制与复核',
        '',
        '- 本文件全部条目来自上述锁定文件与本机依赖缓存（`--pub-cache`、`--cargo-registry`、`--flutter-root`）；生成过程不访问网络，不修改依赖。',
        '- Dart（hosted）：`pubspec.lock` 不记录许可证。生成器优先读取包内 `pubspec.yaml` 的 `license` 字段；否则读取 `LICENSE*`/`COPYING*`/`UNLICENSE*` 文本并按常见许可证特征识别（表中标 †）。一个包有多个许可证文件或多个许可证家族时全部列出。',
        '- Rust（registry）：优先采用 `Cargo.toml` 的 `license` 字段（SPDX 风格表达式；`MIT/Apache-2.0` 这类斜杠写法规范化为 `OR`）；缺失时读取 `license-file` 指向的文件（标 ‡），再回退到 `LICENSE*` 文本识别。`Cargo.lock` 中无 `source` 的本地包按项目自有包处理。',
        '- Flutter SDK（sdk）：子包在 lockfile 中的版本为 `0.0.0`，实际 SDK 版本记入组件属性。许可证取自本地 Flutter SDK：`flutter` 用包内 LICENSE，`sky_engine` 用 `bin/cache/pkg/sky_engine/` 下的合并许可证文件，其余子包无独立 LICENSE 时回退 SDK 根 LICENSE。',
        '- 项目自有（Dart path、Rust local）：适用仓库根 MIT LICENSE，在 SBOM 中标记 `pm:scope=first-party`，不计入第三方数量。',
        '- 自动识别是工程辅助，不是法律意见。`UNRESOLVED` 仅表示生成器未能从本地缓存确定许可证；0 个 UNRESOLVED 不等于已经完成法律审查。发布前必须人工复核许可证、版权行与义务，尤其 Dart 多许可证文件与 Flutter SDK 合并声明。',
        '- 每行“本地许可证文本摘要”列出文件名、字节数、内容 SHA-256 前 16 位与版权行（或“未找到版权行”提示；不把许可正文当版权行）；完整 SHA-256 与文件路径记入 `sbom.cdx.json` 的 `pm:license-files` 属性。代表性许可证全文见附录 A。',
        '- 许可证对象：Dart 多许可证组件在 SBOM 中写为多个 `license.id`/`license.name` 对象，仅表示本地许可证文件中识别出的许可证家族，不表示 SPDX `OR`/`AND` 结论，也可能对应“不同文件/部分代码适用不同许可”，需人工判定；对应属性为 `pm:license-multi-note`。',
        '- CycloneDX 1.5 固定 SPDX 枚举（`spdx.schema.json` v1.0-3.21）不包含的标识（当前为 `Unicode-3.0`）以 `license.name` 表示，保证 1.5 schema 合法；Rust `expression` 保持原表达式。',
        '- 版权行提取只接受形如 Copyright/© + 年份的声明，并跳过许可正文中的模板/定义行；代表性全文优先选择含版权行的文件。',
        '- 通知表中的“锁文件（依赖类型）”列在组件出现在超过 2 个锁文件时只显示锁文件数量与依赖类型；完整逐锁文件映射见 SBOM 的 `pm:lockfile-dependencies` 属性。',
        '- 分发包应随附每个组件适用的许可证原文：可保留本文件 + 附录 A，并在打包流程（S5-03）中从依赖缓存复制原始 LICENSE 文件；仅列出标识不替代许可证文本的随附义务。',
        '',
    ])
    return lines


def render_notices_overview_release(
    components: list[Component],
    groups: dict[str, list[Component]],
    repo_license: dict[str, Any],
    readme_check: dict[str, Any],
    ffmpeg: dict[str, Any],
    scope_info: dict[str, Any],
    bundle_summary: Optional[dict[str, Any]],
) -> list[str]:
    lines: list[str] = []
    dart_total = sum(len(groups[key]) for key in ('dart_hosted', 'dart_sdk', 'dart_path', 'dart_other'))
    rust_total = sum(len(groups[key]) for key in ('rust_registry', 'rust_local', 'rust_other'))
    first_party = len(groups['first_party'])
    third_party = len(groups['third_party'])
    ffmpeg_present = ffmpeg.get('status') == 'ok'
    total_sbom = len(components) + (1 if ffmpeg_present else 0)
    lines.extend([
        '# 第三方组件与开源许可证声明（THIRD_PARTY_NOTICES）',
        '',
        '> 自动生成，请勿手工编辑。生成器：`scripts/generate-release-compliance.py` v' + GENERATOR_VERSION + '（仅 Python 标准库；除调用本机 `flutter`/`cargo` 生成发布依赖图外不访问网络）。',
        '> 配套机器可读清单：[sbom.cdx.json](sbom.cdx.json)（CycloneDX 1.5）与 `license-texts/manifest.json`（A5 每组件许可证原文包清单）。本文件为确定性输出：固定排序、不写入运行时间戳。',
        '> **范围：PC release（Windows x64）** — `apps/pc` 运行期 Dart 依赖可达集合 + `apps/pc/rust`（`pm_bridge`，cargokit 实际构建根）normal Rust 依赖可达集合 + PC FFmpeg sidecar。dev/test/build 依赖、Android/App、Android Gradle/Maven 与 Android Media3 FFmpeg 扩展不在本文件覆盖内。',
        '> **状态**：PC 发布口径的第三方声明、SBOM 与 A5 许可证原文包已由本生成器生成并自检；所有者/法务人工复核（A2/A6/D8）、Android 合规与正式双端发布仍未完成，**S5 发布门禁未通过**。',
        '',
        '## 1. 仓库许可证、发布范围与数量对账',
        '',
        '- 项目自身许可证：**MIT**，版权人 `a845742985`，版权年份 `2026`；全文见 [LICENSE](../../LICENSE)。',
    ])
    if repo_license['pass']:
        lines.append('- 仓库 LICENSE 校验：**PASS** — 自动识别为 MIT；包含版权人 `a845742985`；版权行：`' + (repo_license['copyright_line'] or '') + '`。')
    else:
        lines.append('- 仓库 LICENSE 校验：**FAIL** — ' + '；'.join(repo_license['problems']) + '。发布前必须修正；`--strict` 会阻断发布。')
    if readme_check['pass']:
        lines.append('- README 一致性辅助检查：**PASS** — README.md 提及 MIT 与版权人 a845742985，且包含根下载/隐私指引。')
    else:
        lines.append('- README 一致性辅助检查：**WARN（非门禁）** — ' + '；'.join(readme_check['issues']) + '。')
    lines.extend([
        '- 配套产品声明（离线文案）：[学习声明](legal/learning.md)、[免责声明](legal/disclaimer.md)、[隐私说明](legal/privacy.md)、[开源许可与第三方声明](legal/licenses.md)。',
        '- 说明：学习声明是开发目的说明，不构成额外许可限制；项目自身代码仍按 MIT 许可证提供。',
        '',
        '### 1.1 发布范围输入与依赖图（scope=release）',
        '',
    ])
    dart_method = str(scope_info.get('dart_graph_method') or '')
    cargo_method = str(scope_info.get('cargo_graph_method') or '')
    graph_rows = [
        [
            'Dart',
            '`' + str(scope_info.get('dart_lockfile')) + '`（root `' + str(scope_info.get('dart_root_name')) + '@' + str(scope_info.get('dart_root_version')) + '`；' + str(scope_info.get('dart_lock_total')) + ' 条）',
            dart_method,
            str(scope_info.get('dart_candidates')),
            str(scope_info.get('dart_reachable')) + '（不含 root；root 位于 SBOM `metadata.component`）',
            str(scope_info.get('dart_excluded_count')),
            '从 root 的 `directDependencies` 出发沿各包 `dependencies` 遍历；未纳入 root 的 dev 依赖及其独占传递依赖。',
        ],
        [
            'Rust',
            '`' + str(scope_info.get('cargo_manifest')) + '`（root `' + str(scope_info.get('cargo_root_name')) + '@' + str(scope_info.get('cargo_root_version')) + '`；锁文件 `' + str(scope_info.get('cargo_lockfile')) + '` ' + str(scope_info.get('cargo_lock_total')) + ' 条）',
            cargo_method,
            str(scope_info.get('cargo_candidates')) + '（含 root）',
            str(scope_info.get('cargo_reachable')) + '（含 root；registry ' + str(len(groups['rust_registry'])) + ' + 自有 ' + str(len(groups['rust_local'])) + '）',
            '图内 ' + str(scope_info.get('cargo_excluded_count')) + '（dev/build-only）；另有 ' + str(scope_info.get('cargo_lock_not_in_graph')) + ' 个 Cargo.lock 条目不在该 Windows 平台过滤图内',
            '从 root 仅沿 `dep_kinds.kind == null` 的 normal 依赖遍历；排除 dev/build 与目标平台过滤掉的依赖。',
        ],
        [
            'FFmpeg',
            'PC sidecar 合规材料（仓库外；见 §7）',
            '实际二进制执行 / manifest / SHA256SUMS 校验（§7）',
            '1',
            '1' if ffmpeg_present else '0（状态 ' + str(ffmpeg.get('status')) + '）',
            '0',
            '仅 PC sidecar（ffmpeg.exe/ffprobe.exe）；Android Media3 FFmpeg 扩展不在范围内。',
        ],
    ]
    lines.append(md_table(['生态', '根与锁文件', '依赖图（生成方式，可由 --dart-deps-json/--cargo-metadata-json 提供预生成图）', '图候选', '发布可达', '排除', '规则与说明'], graph_rows, max_len=420))
    lines.extend([
        '',
        '- Dart 依赖图 SHA-256（规范化依赖图 JSON 的 SHA-256）：`' + str(scope_info.get('dart_graph_sha256')) + '`。',
        '- Rust 依赖图 SHA-256（规范化依赖图 JSON 的 SHA-256）：`' + str(scope_info.get('cargo_graph_sha256')) + '`。',
        '- Dart 排除明细（' + str(scope_info.get('dart_excluded_count')) + '）：' + ('、'.join('`' + name + '`' for name in scope_info.get('dart_excluded', [])) or '无') + '。',
        '- Rust 图内排除明细（' + str(scope_info.get('cargo_excluded_count')) + '）：' + ('、'.join('`' + name + '`' for name in scope_info.get('cargo_excluded', [])) or '无') + '。',
        '- Rust 发布根为 `' + str(scope_info.get('cargo_manifest')) + '`（`pm_bridge`，cargokit 在 Windows 构建中实际编译的根；`native/rust_core` 的 `pm-audio` 通过路径依赖纳入）。**不使用 `native/rust_core` 单根**：单根图会遗漏 `pm_bridge`、`flutter_rust_bridge` 等实际链接进 exe 的 crate，并可能与 `apps/pc/rust/Cargo.lock` 的依赖版本不一致；可用 `--cargo-manifest` 审计其他根，但默认发布口径固定为实际构建根。',
        '- Rust 锁文件共 ' + str(scope_info.get('cargo_lock_total')) + ' 条；`cargo metadata --filter-platform ' + RELEASE_TARGET + '` 解析出 ' + str(scope_info.get('cargo_candidates')) + ' 个候选包，其中 normal 可达 ' + str(scope_info.get('cargo_reachable')) + ' 个、图内排除 ' + str(scope_info.get('cargo_excluded_count')) + ' 个；其余 ' + str(scope_info.get('cargo_lock_not_in_graph')) + ' 个锁文件条目不在此平台过滤图内（其他目标/未解析为当前平台依赖）。',
        '- 全量审计口径（`--scope full`：' + str(scope_info.get('full_audit_dart_locks')) + ' 个 Dart + ' + str(scope_info.get('full_audit_cargo_locks')) + ' 个 Cargo 锁文件）仅供审计、包含 dev/test/build 依赖，**不是发布口径**；`--scope full` 必须输出到 `docs/release` 之外的目录，避免覆盖发布产物。',
    ])
    dev_marked = scope_info.get('dart_runtime_dev_marked', [])
    if dev_marked:
        lines.append('- 依赖图可达集合中有组件在 `apps/pc/pubspec.lock` 中标记为 dev 依赖，但被运行期依赖可达，因此按图保留：' + '、'.join('`' + name + '`' for name in dev_marked) + '（是否随包以运行期依赖图可达性为准，而非仅看 lockfile 的 dependency 字段）。')
    lines.extend([
        '',
        '### 1.2 数量对账',
        '',
    ])
    aggregate_rows = [
        ['Dart', 'hosted（pub.dev）', len(groups['dart_hosted']), '第三方'],
        ['Dart', 'sdk（Flutter SDK）', len(groups['dart_sdk']), '第三方（SDK）'],
        ['Dart', 'path', len(groups['dart_path']), '项目自有（非第三方）'],
        ['Dart', 'other', len(groups['dart_other']), '第三方（来源未知）'],
        ['Rust', 'registry（crates.io）', len(groups['rust_registry']), '第三方'],
        ['Rust', 'local', len(groups['rust_local']), '项目自有（非第三方）'],
        ['Rust', 'other', len(groups['rust_other']), '第三方（来源未知）'],
        ['合计（Dart+Rust）', '—', len(components), '第三方 ' + str(third_party) + '；项目自有 ' + str(first_party)],
    ]
    lines.append(md_table(['生态', '来源', '发布范围唯一组件数', '归类'], aggregate_rows))
    bundle_text = ''
    if bundle_summary:
        bundle_text = ('许可证原文包：**' + str(bundle_summary.get('components')) + '** 个组件目录、**' + str(bundle_summary.get('files')) + '** 个文件、**' + fmt_bytes(int(bundle_summary.get('bytes', 0))) + '**；清单 `license-texts/manifest.json`（见 §8）。')
    sbom_extra = ' + FFmpeg sidecar 组件 1 个' if ffmpeg_present else '；FFmpeg 侧未纳入（状态非 ok）'
    lines.extend([
        '',
        '- 发布范围组件合计（Dart+Rust）：**' + str(len(components)) + '** = 第三方 **' + str(third_party) + '**（hosted ' + str(len(groups['dart_hosted'])) + '、Flutter SDK ' + str(len(groups['dart_sdk'])) + '、Rust registry ' + str(len(groups['rust_registry'])) + '、其他 ' + str(len(groups['dart_other']) + len(groups['rust_other'])) + '）+ 项目自有 **' + str(first_party) + '**（Dart path ' + str(len(groups['dart_path'])) + '、Rust local ' + str(len(groups['rust_local'])) + '）。Dart ' + str(dart_total) + '、Rust ' + str(rust_total) + '。',
        '- UNRESOLVED：**' + str(len(groups['unresolved'])) + '**（清单见 §5）。',
        '- FFmpeg sidecar 合规材料：**' + str(ffmpeg.get('status_label', ffmpeg.get('status', ''))) + '**（`' + str(ffmpeg.get('status', '')) + '`；见 §7）。',
        '- 配套 SBOM：`sbom.cdx.json`（CycloneDX 1.5，`components` 共 **' + str(total_sbom) + '** 个 = 发布范围组件 ' + str(len(components)) + ' 个' + sbom_extra + '；根应用在 `metadata.component`，不是 `components` 条目；组件属性记录生态、来源、发布范围/可达方式、许可证、文件 SHA-256、图输入与排除信息）。',
        ('- ' + bundle_text) if bundle_text else '',
        '',
        '### 1.3 排除项与发布范围限制',
        '',
        '- 排除的 Dart 包（' + str(scope_info.get('dart_excluded_count')) + '）仅因不在 root 运行期依赖闭包内而排除；其中包括 `apps/pc` 的 dev_dependencies（如 `flutter_test`、`flutter_lints`、`integration_test`、`pm_client`）及其独占传递依赖。`pm_client` 不在发布 SBOM 或许可证原文包中。',
        '- 排除的 Rust 图内候选（' + str(scope_info.get('cargo_excluded_count')) + '）为 dev/build-only 或当前平台不适用依赖；Build 工具（如 `cargokit` 的 build_tool）不随产品分发。',
        '- 不在自动清单内：Android Gradle/Maven 依赖（Media3/ExoPlayer、AndroidX、Kotlin 等）与 Android Media3 FFmpeg 扩展材料；本轮不构建 Android。Android 发布前必须用 Gradle 依赖报告补入并单独处理 FFmpeg 扩展。',
        '- 项目自有包（Dart path 与 Rust local）适用仓库根 MIT LICENSE，已包含在许可证原文包的各自组件目录中；根应用自身的 LICENSE 随安装包根目录分发。',
        '- 本文件与 SBOM 只覆盖 PC（Windows x64）发布范围；不表示 S5 发布门禁通过，也不替代所有者/法务的人工复核（A2/A6/D8）。',
        '',
        '## 2. 许可证识别方法、限制与复核',
        '',
        '- 本文件与 SBOM 的组件集合由上述发布依赖图确定；许可证标识与原文来自本机依赖缓存（`--pub-cache`、`--cargo-registry`、`--flutter-root`）与仓库内容；生成器本身不访问网络。依赖图在工具模式下由本机 `flutter pub deps --json` / `cargo metadata --offline --locked` 生成，也可通过 `--dart-deps-json` / `--cargo-metadata-json` 复用预生成图。',
        '- Dart（hosted）：`pubspec.lock` 不记录许可证。生成器优先读取包内 `pubspec.yaml` 的 `license` 字段；否则读取 `LICENSE*`/`COPYING*`/`UNLICENSE*` 文本并按常见许可证特征识别（表中标 †）。一个包有多个许可证文件或多个许可证家族时全部列出。',
        '- Rust（registry）：优先采用 `Cargo.toml` 的 `license` 字段（SPDX 风格表达式；`MIT/Apache-2.0` 这类斜杠写法规范化为 `OR`）；缺失时读取 `license-file` 指向的文件（标 ‡），再回退到 `LICENSE*` 文本识别。`Cargo.lock` 中无 `source` 的本地包按项目自有包处理。',
        '- Flutter SDK（sdk）：子包在 lockfile 中的版本为 `0.0.0`，实际 SDK 版本记入组件属性。许可证取自本地 Flutter SDK：`flutter` 用包内 LICENSE，`sky_engine` 用 `bin/cache/pkg/sky_engine/` 下的合并许可证文件，其余子包无独立 LICENSE 时回退 SDK 根 LICENSE。',
        '- 项目自有（Dart path、Rust local）：适用仓库根 MIT LICENSE，在 SBOM 中标记 `pm:scope=first-party`，不计入第三方数量。',
        '- 自动识别是工程辅助，不是法律意见。`UNRESOLVED` 仅表示生成器未能从本地缓存确定许可证；0 个 UNRESOLVED 不等于已经完成法律审查。发布前必须人工复核许可证、版权行与义务，尤其 Dart 多许可证文件与 Flutter SDK 合并声明。',
        '- 每行“本地许可证文本摘要”列出文件名、字节数、内容 SHA-256 前 16 位与版权行（或“未找到版权行”提示；不把许可正文当版权行）；完整 SHA-256 与文件路径记入 `sbom.cdx.json` 的 `pm:license-files` 属性。代表性许可证全文见附录 A。',
        '- 许可证对象：Dart 多许可证组件在 SBOM 中写为多个 `license.id`/`license.name` 对象，仅表示本地许可证文件中识别出的许可证家族，不表示 SPDX `OR`/`AND` 结论；对应属性为 `pm:license-multi-note`。',
        '- CycloneDX 1.5 固定 SPDX 枚举（`spdx.schema.json` v1.0-3.21）不包含的标识（当前为 `Unicode-3.0`）以 `license.name` 表示，保证 1.5 schema 合法；Rust `expression` 保持原表达式。',
        '- 版权行提取只接受形如 Copyright/© + 年份的声明，并跳过许可正文中的模板/定义行；代表性全文优先选择含版权行的文件。',
        '- 发布包必须随附 `license-texts/` 全部组件原文与 `THIRD_PARTY_NOTICES.md`。生成器将每个发布范围组件的 LICENSE/COPYING/UNLICENSE/NOTICE/AUTHORS/PATENTS/COPYRIGHT 等顶层原文，以及 pub/cargo 包内的嵌套合法声明文件（manifest 中 `nested=true`），复制到 `license-texts/<ecosystem>/<name>@<version>/`，并生成一一对应清单；`scripts/package-windows.ps1` 强制校验后复制到安装包 `licenses/third-party-texts/`。',
        '',
    ])
    return lines


def render_license_texts_section(
    components: list[Component],
    scope_info: dict[str, Any],
    bundle_summary: Optional[dict[str, Any]],
) -> list[str]:
    lines = ['## 8. 许可证原文包（A5）', '']
    if not bundle_summary:
        lines.extend(['_本口径未生成许可证原文包（仅 --scope release 生成）。_', ''])
        return lines
    fallback = list(bundle_summary.get('fallbackComponentNames', []))
    missing = list(bundle_summary.get('missingComponentNames', []))
    nested_names = list(bundle_summary.get('nestedFileNames', []))
    nested_count = int(bundle_summary.get('nestedFiles', len(nested_names)))
    nested_components = int(bundle_summary.get('nestedComponents', 0))
    lines.extend([
        '- 目录：`license-texts/<ecosystem>/<name>@<version>/`（本文件同目录下）；每个 SBOM 组件恰有一个目录，文件名保留来源原名，组件目录不含空包。',
        '- 清单：`license-texts/manifest.json`（schemaVersion `' + LICENSE_TEXT_MANIFEST_SCHEMA + '`），按确定性规则排序，记录组件 bomRef、生态、来源类别、许可证、每个文件的相对路径、原文件名、role、字节数、SHA-256、origin 与 nested 标记；清单绑定本次 SBOM 的 `serialNumber` 与组件集合，不记录本机绝对路径或时间戳。',
        '- 覆盖统计：组件 **' + str(bundle_summary.get('components')) + '**，文件 **' + str(bundle_summary.get('files')) + '**（其中嵌套合法声明文件 **' + str(nested_count) + '** 个，涉及 **' + str(nested_components) + '** 个组件），合计 **' + fmt_bytes(int(bundle_summary.get('bytes', 0))) + '**；覆盖 SBOM `components` 的全部 ' + str(len(components)) + ' 个发布组件及 ' + str(1 if bundle_summary.get('includesFfmpeg') else 0) + ' 个 FFmpeg 组件（如适用）。',
        '- 来源与收集范围（A5 = 顶层许可证/附属文件 + 嵌套合法声明文件）：Dart hosted 来自 pub 缓存；Rust registry 来自 cargo registry；Flutter SDK 来自本地 Flutter SDK（`sky_engine` 的合并 `license` 较大，~1.3 MB，使用包内/LICENSE 与 SDK 根 `AUTHORS` 布局）；项目自有包使用仓库根 `LICENSE`；FFmpeg 使用 `compliance/licenses/` 下原文。pub 缓存与 cargo registry 的组件根会递归收集 basename 以 LICENSE/COPYING/UNLICENSE/NOTICE/AUTHORS/PATENTS/COPYRIGHT 开头或含 `licen[sc]e` 的文本文件（深度≤16、每组件≤64 个候选、单文件≤8 MiB；越界符号链接、二进制、空文件/超限文件跳过并记录警告），保留相对路径并标记 `nested=true`。`AUTHORS`/`NOTICE`/`PATENTS`/`COPYRIGHT` 等附属文件与嵌套文件保留原名随附，但**不**参与许可证自动识别，避免把 AUTHORS 或源码文件误当许可证。',
        '- 机检命令：`python docs/release/tools/validate_license_texts.py --sbom docs/release/sbom.cdx.json --license-texts docs/release/license-texts`（校验组件一一对应、文件存在与哈希/字节数、无空包/无缺失/无 UNRESOLVED）。生成器 `--strict` 与打包脚本执行同类检查；发布前必须运行。',
    ])
    if fallback:
        lines.append('- **回退声明（需 A6 人工复核）**：' + str(len(fallback)) + ' 个 Rust crate 的发布包未包含 LICENSE 文件，仅声明了 SPDX 许可证；`license-texts` 中对应目录使用缓存中内容经精确识别为同一许可证的标准原文替代（`origin=canonical-license-fallback`，`fallbackSource` 记录来源缓存相对路径），**不是该 crate 自带文件**：' + '、'.join('`' + name + '`' for name in fallback) + '。')
    else:
        lines.append('- 回退声明：无（所有组件均使用其缓存/仓库中的原始许可证文件）。')
    if missing:
        lines.append('- **缺失组件**：' + '、'.join('`' + name + '`' for name in missing) + '（`--strict` 失败；发布前必须补齐）。')
    else:
        lines.append('- 缺失/空包：无。')
    if nested_names:
        lines.append('- **嵌套合法声明文件（已随附，仍须 A6 人工复核）**：' + '、'.join('`' + name + '`' for name in nested_names) + '。这些文件属于上游子组件/示例或 SDK 子目录，可能包含顶层许可证未覆盖的条款（如 CC BY-SA 3.0、Unicode 许可、NOTICES）；A5 仅保证其原文随附，不表示已作出法律判断。')
    else:
        lines.append('- 嵌套合法声明文件：无。')
    lines.append('- **A6 仍未关闭**：顶层许可证与嵌套合法声明文件均已随附，但版权/归属、嵌套第三方条款（尤其 CC BY-SA 3.0 与 Unicode 许可）、多许可证判定与标准原文回退仍需所有者/法务人工复核；A5 清单完整不等于法律审查通过。')
    lines.extend([
        '- FFmpeg：PC sidecar 组件在 `license-texts/ffmpeg/ffmpeg@<version>/` 下单独成目录；完整可重链接/源码材料另见安装包 `licenses/ffmpeg/`，二者不互相替代。',
        '- Android/App 组件的许可证原文包不在本轮范围内（Android 合规未完成）。',
        '',
    ])
    return lines



def render_unresolved_section(groups: dict[str, list[Component]]) -> list[str]:
    unresolved = groups['unresolved']
    lines = ['## 5. UNRESOLVED 清单', '', '**UNRESOLVED 数量：' + str(len(unresolved)) + '**', '']
    if not unresolved:
        lines.extend([
            '未发现 UNRESOLVED 组件：所有纳入的组件都能从本地缓存确定许可证标识或表达式。',
            '',
            '> 仍需人工复核 Dart 文本识别结果与 Flutter SDK 合并声明的覆盖范围；`--strict` 会在 UNRESOLVED 数量大于 0 时阻断发布。0 个 UNRESOLVED 不等于法律审查完成。',
            '',
        ])
        return lines
    rows = [[component.ecosystem, component.name, component.version, source_cell(component), component.unresolved_reason or ''] for component in unresolved]
    lines.append(md_table(['生态', '组件', '版本', '来源', '原因'], rows, max_len=500))
    lines.extend(['', '这些组件会在上表中标为 `UNRESOLVED`；发布前必须修复本地缓存/源、向上游确认许可证或由所有者裁定处理方式，并重新生成本文件与 SBOM。', ''])
    return lines


def render_copyleft_section(groups: dict[str, list[Component]], components: list[Component], raw_hits: Optional[list[tuple[Component, LicenseFile, list[str]]]] = None, raw_mentions: Optional[list[tuple[Component, LicenseFile, list[str]]]] = None) -> list[str]:
    gpl_hits, mpl_hits = scan_copyleft(components)
    if raw_hits is None:
        raw_hits = scan_raw_copyleft(components)
    if raw_mentions is None:
        raw_mentions = scan_raw_copyleft_mentions(components)
    lines = ['## 6. 许可证风险扫描（GPL / copyleft）', '']
    if gpl_hits:
        rows = [[component.ecosystem, component.source_kind, component.name, component.version, component.license_display] for component in gpl_hits]
        lines.append('**检出 GPL/AGPL/LGPL/SSPL/nonfree 类许可证表达式：' + str(len(gpl_hits)) + ' 个组件。发布前必须移除、替换组件或取得授权并由所有者确认；`--strict` 会阻断发布。**')
        lines.append('')
        lines.append(md_table(['生态', '来源', '组件', '版本', '许可证'], rows))
    else:
        lines.append('- GPL/AGPL/LGPL/SSPL/nonfree 表达式扫描（仅针对已解析的 Dart/Rust 组件）：**未检出**。')
    if mpl_hits:
        names = '、'.join(component.name + ' ' + component.version for component in mpl_hits)
        lines.append('- 文件级/弱 copyleft（MPL 等）：**' + str(len(mpl_hits)) + ' 个组件** — ' + names + '。MPL-2.0 不是 GPL；分发二进制时需按相应许可证提供被覆盖文件的源码、许可证文本与修改说明（如适用），并保留版权声明。')
    else:
        lines.append('- 文件级/弱 copyleft（MPL 等）：未检出。')
    if raw_hits:
        lines.append('**原始许可证文本 GPL 原文扫描：' + str(len(raw_hits)) + ' 个文件命中 GPL/AGPL/LGPL/SSPL/BSL/Commons Clause 原文或条款，需人工复核；`--strict` 会阻断发布：**')
        for component, info, hits in raw_hits:
            lines.append('- `' + component.name + '@' + component.version + '` / `' + info.name + '`：' + '、'.join(hits))
    else:
        lines.append('- 原始许可证文本 GPL 原文扫描（GPL-family 许可正文、SSPL、Business Source License、Commons Clause）：**未发现白名单外命中**。MPL-2.0 文本中的 GPL/LGPL 引用（secondary licenses）按白名单跳过。')
    if raw_mentions:
        lines.append('- 非阻断提示（仅标识符提及，需人工复核，不单独构成 GPL 组件）：' + '；'.join('`' + component.name + '@' + component.version + '` / `' + info.name + '` [' + '、'.join(hits) + ']' for component, info, hits in raw_mentions) + '。例如 LLVM Exception、MPL 兼容条款等文本可能提到 GPLv2/GPL 字样；本次由 `--strict` 允许通过但记录在案。')
    if groups['unresolved']:
        lines.append('- UNRESOLVED 组件（' + str(len(groups['unresolved'])) + ' 个）未纳入本扫描判定，需人工复核。')
    lines.append('- 本扫描只针对 Dart/Rust 组件清单，不覆盖 FFmpeg sidecar（见 §7）与 Android Gradle/Maven 依赖；自动识别结果仍需人工复核，不能替代法律意见。')
    lines.append('')
    return lines


def render_ffmpeg_section(ffmpeg: dict[str, Any]) -> list[str]:
    status = ffmpeg['status']
    lines = ['## 7. FFmpeg（LGPL）合规声明', '', '**当前状态：' + ffmpeg['status_label'] + '（`' + status + '`）**', '']
    if status == 'ok':
        lines.append('> 本节由脚本读取 FFmpeg 合规材料元数据并核对本地文件后生成；状态是工程检查结果，不是法律意见。发布前仍需所有者复核。')
    else:
        lines.append('> **CLEARLY-MARKED 待补 / 未通过**：当前不得把 FFmpeg sidecar 或 Android Media3 FFmpeg 扩展放入发布物。本节不构成 FFmpeg 已满足 LGPL 的声明。')
    lines.append('')
    lines.append('- FFmpeg 许可证构成：上游多数文件为 LGPL-2.1+，部分可选文件为 GPL；本项目**只接受 LGPL 兼容构建**，不启用 GPL/nonfree；`version3`/LGPLv3 需所有者单独确认。')
    lines.append('- 材料目录：由 `--ffmpeg-compliance-dir` 指定（默认指向本机工具链的 `ffmpeg-sidecar/compliance`）；本节所有相对路径以该材料目录或其父目录为基准。')
    if ffmpeg['metadata_path']:
        lines.append('- 已读取元数据文件：`' + ffmpeg['metadata_path'] + '`（sha256 `' + (ffmpeg.get('metadata_sha256') or '?') + '`）。')
    else:
        lines.append('- 元数据文件：未发现 `manifest.json` 或 `ffmpeg-compliance.json`（CLEARLY-MARKED 待补）。')
    if ffmpeg['metadata_errors']:
        lines.append('- 元数据解析异常：' + '；'.join(ffmpeg['metadata_errors']) + '。')
    lines.append('')
    binaries: list[str] = []
    for item in ffmpeg['binaries']:
        resolved = item.get('resolved')
        if isinstance(resolved, Path) and resolved.is_file():
            binaries.append(str(item['path']) + '（' + fmt_bytes(resolved.stat().st_size) + '；sha256 ' + sha256_file(resolved) + '）')
        else:
            binaries.append(str(item['path']) + '（未找到）')
    if not binaries:
        binaries = ['CLEARLY-MARKED 待补']
    facts: list[tuple[str, str]] = []
    product = str(ffmpeg['metadata'].get('product', '') or '')
    stage = str(ffmpeg['metadata'].get('stage', '') or '')
    if product or stage:
        facts.append(('构建元数据标识', ' / '.join(value for value in (product, stage) if value)))
    version_check = next((check for check in ffmpeg['checks'] if check['name'].startswith('版本一致性')), None)
    live_check = next((check for check in ffmpeg['checks'] if check['name'].startswith('实际二进制')), None)
    sbom_line = ('是 — `ffmpeg-sidecar@' + str(ffmpeg['version']) + '`（组件含 ffmpeg.exe/ffprobe.exe 的 SHA-256、LGPL-2.1-or-later 表达式、来源与材料属性）') if status == 'ok' else '否（状态非 ok；strict 会失败，不纳入组件）'
    facts.extend([
        ('版本', ffmpeg['version'] or 'CLEARLY-MARKED 待补'),
        ('版本一致性核验', (version_check['status'] + ' — ' + version_check['detail']) if version_check else '未执行'),
        ('实际二进制 -version', (live_check['status'] + ' — ' + live_check['detail']) if live_check else '未执行'),
        ('许可证（元数据声明）', ffmpeg['license'] or 'CLEARLY-MARKED 待补'),
        ('构建时间（UTC）', ffmpeg['built_utc'] or '未记录'),
        ('启用解码器', ffmpeg['decoders'] or 'CLEARLY-MARKED 待补'),
        ('启用解复用器', ffmpeg['demuxers'] or 'CLEARLY-MARKED 待补'),
        ('启用编码器', ffmpeg['encoders'] or 'CLEARLY-MARKED 待补'),
        ('启用复用器', ffmpeg['muxers'] or 'CLEARLY-MARKED 待补'),
        ('启用协议', ffmpeg['protocols'] or 'CLEARLY-MARKED 待补'),
        ('二进制', '；'.join(binaries)),
        ('可重链接材料（元数据声明）', ffmpeg['relink_materials'] or 'CLEARLY-MARKED 待补'),
        ('源码归档（元数据声明）', ffmpeg['source_archive'] or 'CLEARLY-MARKED 待补'),
        ('合规说明文件（元数据声明）', ffmpeg['compliance_readme'] or 'CLEARLY-MARKED 待补'),
        ('源码归档实际哈希', ((ffmpeg.get('source_archive_path') or '') + ('；sha256 ' + str(ffmpeg.get('source_archive_sha256')) if ffmpeg.get('source_archive_sha256') else '')) or 'CLEARLY-MARKED 待补'),
        ('构建树/重链接材料统计', 'objects=' + str(ffmpeg.get('object_count', 0)) + '；headers=' + str(ffmpeg.get('header_count', 0)) + '；static_libs=' + str(len(ffmpeg.get('relink_libs', [])))),
        ('纳入 SBOM components', sbom_line),
    ])
    if ffmpeg['source_candidates']:
        candidates = []
        for candidate in ffmpeg['source_candidates']:
            candidates.append('`compliance/' + candidate['rel'] + '/`（RELEASE=' + (candidate['version'] or '?') + '；configure=' + ('有' if candidate['has_configure'] else '无') + '；COPYING.LGPLv2.1=' + ('有' if candidate['has_lgpl_text'] else '无') + '）')
        facts.append(('本地源码候选（仅目录线索）', '；'.join(candidates)))
    lines.append(md_table(['项目', '内容'], facts, max_len=1200))
    lines.append('')
    if ffmpeg['configure']:
        lines.extend(['构建 configure 记录：', '', '```text', ffmpeg['configure'], '```', ''])
    lines.extend(['### 7.1 自动检查（本地元数据与文件）', '', md_table(['检查项', '结果', '说明'], [[check['name'], check['status'], check['detail']] for check in ffmpeg['checks']], max_len=1200), ''])
    if status == 'ok':
        lines.append('检查结论：manifest 声明 FFmpeg ' + ffmpeg['version'] + ' 为 LGPL-2.1-or-later；`config/ffmpeg-version.txt`、源码树/归档名与' + ('实际 `ffmpeg.exe`/`ffprobe.exe -version` 输出' if ffmpeg.get('run_binary') else '（非 Windows 或已禁用实际执行，故未运行二进制）') + '的版本一致；`configure`、`config.h` 与版本输出证据显示 `--disable-gpl --disable-nonfree --disable-version3`；二进制大小/SHA-256 与 manifest 及 `SHA256SUMS.txt` 逐项匹配；未启用 GPL/nonfree/version3。')
        lines.append('')
    elif ffmpeg['partial_files']:
        lines.append('已发现的部分材料线索：' + '；'.join(ffmpeg['partial_files']) + '。')
        lines.append('')
    rows_pending = [check for check in ffmpeg['checks'] if check['status'] not in ('PASS', 'SKIP')]
    rows_skipped = [check for check in ffmpeg['checks'] if check['status'] == 'SKIP']
    lines.extend(['### 7.2 许可证政策与发布要求', ''])
    lines.extend([
        '- FFmpeg 只接受 **LGPL 兼容构建**（当前目标为 LGPL-2.1-or-later）；不得启用 GPL/nonfree；`version3`/LGPLv3 需所有者单独确认并重新生成声明。',
        '- PC sidecar 虽是独立进程，但本构建声明为静态链接（`--enable-static --disable-shared`）；静态链接的 `ffmpeg.exe`/`ffprobe.exe` 同样必须随附可重链接材料和对应源码，不接受仅“书面要约”。',
        '- 可重链接材料应包含：完整源码与构建树（`compliance/source/ffmpeg-<版本>/`）、静态库与头文件（`compliance/relink/libs/`、`compliance/relink/include/`）、精确链接命令（`compliance/relink/ffmpeg-link-command.txt`）、重链接脚本（`compliance/relink/relink-ffmpeg.sh`）、configure 参数与构建日志（`compliance/config/`）、许可证文本（`compliance/licenses/`）。',
        '- 发布包与发布说明必须标明 FFmpeg 版本、configure、启用的解码器/解复用器等组件、源码获取方式，并随附 LGPL 全文（附录 B）与本声明 §7；材料不足时不得发布。',
        '- Android Media3 FFmpeg 扩展若启用，为静态链接，须另行收集并提供可重链接材料，并并入本声明与 SBOM；本节的 `--ffmpeg-compliance-dir` 只覆盖 PC sidecar。',
        '- 上游材料包可能附带 `COPYING.GPLv2`/`COPYING.GPLv3` 文件；它们是 FFmpeg 源码树的组成部分，不代表本项目启用了 GPL 组件。是否启用 GPL/nonfree/version3 以 configure 与构建日志为准（见 7.1）。',
        '- IJG/libjpeg 致谢：FFmpeg 上游 `LICENSE.md` 要求对取自 libjpeg 的文件（如 `libavcodec/jfdctfst.c`、`jfdctint_template.c`、`jrevdct.c`）致谢 IJG；随附 `compliance/licenses/LICENSE.md` 原文并保留此致谢。当前构建脚本不对上游源码打补丁（仅 configure/make）；若后续修改 FFmpeg 源码，需提供修改说明并保留此致谢。',
        '- 本检查在 Windows 上会实际执行 `ffmpeg.exe`/`ffprobe.exe -version`（非 Windows 或 `--no-ffmpeg-exec` 时跳过并标注 SKIP），并核对 manifest、`SHA256SUMS.txt`、版本记录与源码/归档哈希；仍不代替构建审计和法律意见。发布前由所有者复核并保留构建日志、清单与 SHA-256。',
        '- 当状态为 `ok` 时，PC sidecar 已作为 `FFmpeg` 组件写入 `sbom.cdx.json`（含两个二进制 SHA-256、LGPL-2.1-or-later 表达式、来源与合规材料属性）；Android Media3 FFmpeg 扩展仍不在该组件内。',
        '',
    ])
    lines.extend(['### 7.3 待补 / 未通过项', ''])
    if rows_pending:
        lines.extend(['- ' + check['name'] + '（' + check['status'] + '）：' + check['detail'] for check in rows_pending])
    else:
        lines.append('- 无待补或未通过的自动检查项。发布前仍需人工复核，并将本材料随发布包分发。')
    for check in rows_skipped:
        lines.append('- 已跳过：' + check['name'] + ' — ' + check['detail'])
    for note in ffmpeg['notes']:
        lines.append('- 提示：' + note)
    lines.append('')
    return lines


def render_appendix_a(components: list[Component]) -> list[str]:
    ids = sort_license_ids({license_id for component in components if not component.unresolved for license_id in component.license_ids})
    lines = [
        '## 附录 A：许可证全文（按 SPDX 标识去重）',
        '',
        '> 以下为代表性全文，取自本机依赖缓存；版权行属于所选代表性文件（代表性文件优先选择含版权行者；若文件内无版权行会明确标注，需查看源码头/AUTHORS/NOTICE）。各组件实际 LICENSE 文件、版权说明与 SHA-256 见 §3–§4 与 SBOM 属性。适用组件数按已解析许可证标识统计。',
        '',
    ]
    if not ids:
        lines.extend(['_无可列出的许可证标识_', ''])
        return lines
    for license_id in ids:
        lines.extend(['### ' + license_id, ''])
        sample = pick_license_sample(license_id, components)
        if sample is None:
            lines.extend(['- 本地未找到独立的全文样本（该标识可能只出现在合并声明等大文件中，或识别结果需人工复核）；请参考对应组件的 LICENSE 文件。', ''])
            continue
        component, info = sample
        text = read_text(info.path) if info.path is not None else ''
        notice = notice_summary(info).replace('`', "'").replace('|', chr(92) + '|')
        lines.append('- 代表性文本：`' + license_sample_label(component, info) + '`（' + fmt_bytes(info.size) + '；sha256 `' + info.sha256 + '`；版权/说明：`' + notice[:200] + '`）')
        lines.append('- 适用组件数：' + str(sum(1 for component_item in components if license_id in component_item.license_ids)))
        lines.append('')
        lines.extend(['````text', text.rstrip('\n'), '````', ''])
    return lines


def render_appendix_b(ffmpeg: dict[str, Any]) -> list[str]:
    lines = ['## 附录 B：FFmpeg LGPL-2.1 许可证全文', '']
    path = find_ffmpeg_lgpl_text(ffmpeg)
    if path is None:
        lines.extend(['**CLEARLY-MARKED 待补**：未找到本地 `COPYING.LGPLv2.1` 文本；发布前必须从 FFmpeg 源码树复制并随附。', ''])
        return lines
    rel = rel_posix(path, ffmpeg['compliance_dir'])
    text = read_text(path)
    lines.extend([
        '> 来源：FFmpeg 合规材料 `' + rel + '`（' + fmt_bytes(path.stat().st_size) + '；sha256 `' + sha256_file(path) + '`）。以下全文仅说明 FFmpeg 的 LGPL 许可；是否已按 LGPL 构建以 §7 的实际构建配置与材料为准。',
        '',
        '````text',
        text.rstrip('\n'),
        '````',
        '',
    ])
    return lines


def render_appendix_c(
    groups: dict[str, list[Component]],
    components: list[Component],
    ffmpeg: dict[str, Any],
    scope_info: Optional[dict[str, Any]] = None,
) -> list[str]:
    if scope_info and scope_info.get('mode') == 'release':
        return render_appendix_c_release(groups, components, ffmpeg, scope_info)
    ffmpeg_extra = 1 if ffmpeg.get('status') == 'ok' else 0
    total = len(components) + ffmpeg_extra
    lines = [
        '## 附录 C：复现方式、SBOM 说明与已知范围限制',
        '',
        '### C.1 复现命令',
        '',
        '在仓库根目录使用 Python 3.10+（仅标准库；无网络访问）。PowerShell 示例：',
        '',
        '```powershell',
        '& python scripts/generate-release-compliance.py `',
        '  --pub-cache <pub 缓存 hosted/pub.dev> `',
        '  --cargo-registry <cargo registry src> `',
        '  --ffmpeg-compliance-dir <ffmpeg-sidecar/compliance> `',
        '  --out-dir docs/release `',
        '  --strict',
        '```',
        '',
        'POSIX shell 示例：',
        '',
        '```bash',
        'python3 scripts/generate-release-compliance.py \\',
        '  --pub-cache <pub 缓存 hosted/pub.dev> \\',
        '  --cargo-registry <cargo registry src> \\',
        '  --ffmpeg-compliance-dir <ffmpeg-sidecar/compliance> \\',
        '  --out-dir docs/release \\',
        '  --strict',
        '```',
        '',
        '- 省略参数时使用脚本默认值（本机工具链布局：`D:/toolchains/cache/pub/hosted/pub.dev`、`D:/toolchains/rust/cargo/registry/src`、`D:/toolchains/flutter/flutter`、`D:/toolchains/ffmpeg-sidecar/compliance`；Flutter 根与 pub/cargo 缓存也支持环境变量与常见位置回退；project-root 默认是脚本上一级，out-dir 默认 `<project-root>/docs/release`）。',
        '- 其他参数：`--extra-dart-lockfile`、`--extra-cargo-lockfile`、`--include-build-tools`、`--ffmpeg-metadata`、`--no-ffmpeg-exec`、`--timestamp`、`--strict`。',
        '- `--strict` 在任何门禁不满足时以非零状态退出：LICENSE 校验失败、UNRESOLVED 数量大于 0、检出 GPL 类表达式或原始许可证文本白名单外命中、FFmpeg 材料状态不是 `ok`（含 manifest/版本记录/源码/哈希/二进制/SHA256SUMS 任一不一致或缺失）。根 README 检查只告警、非门禁。当前生成时 FFmpeg 状态为 `' + ffmpeg['status'] + '`。',
        '- 输出采用同目录临时文件 + `os.replace` 原子替换，避免中断时留下半写的通知或 SBOM。',
        '- 同一依赖缓存与锁定文件下输出可复现：固定排序、不写入运行时间戳；`serialNumber` 由根应用、组件与 metadata 属性的规范化 JSON 的 SHA-256 经 UUIDv5 派生；仅在显式传入 `--timestamp` 时写入 `metadata.timestamp`。',
        '',
        '### C.2 SBOM（`sbom.cdx.json`）说明',
        '',
        '- 格式：CycloneDX 1.5 JSON（按官方 specification tag 1.5 / commit `c320fc0f0b46873864927d9d5684eea7ba439728` 的 `bom-1.5.schema.json`、`spdx.schema.json` v1.0-3.21、`jsf-0.82.schema.json` 校验；schema 文件未随仓库分发，校验步骤与固定 SHA-256 见 `docs/release/README.md`）；`metadata.component` 为根应用 `personal-music`（版本取自 `apps/pc/pubspec.yaml`，Android 版本记入属性）；`components` 共 ' + str(total) + ' 个 = 锁定文件唯一组件 ' + str(len(components)) + ' 个 + ' + ('FFmpeg sidecar 组件 1 个' if ffmpeg_extra else 'FFmpeg 侧未纳入（状态非 ok）') + '（锁定组件对账见 §1.2，FFmpeg 见 §7）。',
        '- `bom-ref` 规则：`{source-kind}/{name}@{version}`（例如 `hosted/args@2.7.0`、`registry/serde@1.0.0`；path/local 如重名则追加路径区分）。',
        '- `purl`：hosted 为 `pkg:pub/<name>@<version>`，crates.io registry 为 `pkg:cargo/<name>@<version>`；SDK、path、local 与未知来源没有可用的注册表 purl，均在 `properties` 中以 `pm:purl-status=MISSING: ...` 明确记录，不编造 purl。',
        '- `licenses`：Rust 优先写 `Cargo.toml` 的 SPDX 表达式（`expression`）；Dart 文本识别出一个许可证时写 `license.id`，识别出多个家族时写多个 `license.id`/`license.name` 并在 `pm:license-multi-note` 中说明“非 OR/AND 法律结论，需人工判定”；项目自有包为 MIT；CycloneDX 1.5 SPDX 枚举外的标识（`Unicode-3.0`）用 `license.name` 表示；`UNRESOLVED` 组件不写 `licenses`，并写 `pm:license-status=UNRESOLVED` 与 `pm:unresolved-reason`。',
        '- `hashes`：当多个锁定文件对同一 hosted 包/crate 给出一致 SHA-256 时写入（来自 pubspec.lock 的 sha256 或 Cargo.lock 的 checksum）；不要求文件级哈希。',
        '- `properties` 记录：生态、来源类型、第三方/自有/sdk 范围、许可证识别方式、锁文件及依赖类型、本地缓存相对路径、许可证文件名与完整 SHA-256、purl 状态、UNRESOLVED 原因、Flutter SDK 版本等。',
        '- FFmpeg：PC sidecar 在状态 `ok` 时作为 `FFmpeg` 组件（`bom-ref=ffmpeg-sidecar@<version>`、`purl=pkg:generic/ffmpeg@<version>`、`licenses=[{"expression":"LGPL-2.1-or-later"}]`、两个二进制的 SHA-256、来源 externalReferences、configure/重链接材料/源码归档/校验结果属性）包含在 `components` 中；状态非 `ok` 时不纳入且 `--strict` 失败。Android Media3 FFmpeg 扩展仍不在本 SBOM 内。',
        '- 依赖范围：`components` 是 lockfile 全集（含 dev/test/build 依赖），不是最终随包分发的精确集合；`pm:dependency-kinds`/`pm:direct-dev-only` 标注 Dart 依赖类型，S5-03 需按 release 依赖图拆分。',
        '- FFmpeg 组件的 `hashes` 来自实际读取的二进制的 SHA-256；lockfile 组件的 `hashes` 来自 lockfile 的 sha256/checksum；不要求文件级哈希。',
        '',
        '### C.3 当前已知限制',
        '',
        '- Dart 许可证依赖 `LICENSE*` 文本启发式识别；Rust 依赖 `Cargo.toml` 声明；两者均需发布前人工复核。`UNRESOLVED` 为 ' + str(len(groups['unresolved'])) + ' 个。',
        '- 未解析 Android Gradle/Maven 依赖，也未纳入 Android Media3 FFmpeg 扩展（P1，Android 发布阻塞）；未做完整二进制扫描或源码级许可证审计。',
        '- schema 校验依赖外部临时安装的 `jsonschema` 与固定版本 schema 文件，生成器本身只用标准库；离线环境可按 README 的固定 SHA-256 缓存 schema 后再校验。',
        '- 计数依据本次运行时的锁定文件快照；依赖升级或新增包后必须重新运行并重新生成证据。',
        '',
    ]
    return lines


def render_appendix_c_release(
    groups: dict[str, list[Component]],
    components: list[Component],
    ffmpeg: dict[str, Any],
    scope_info: dict[str, Any],
) -> list[str]:
    ffmpeg_extra = 1 if ffmpeg.get('status') == 'ok' else 0
    total = len(components) + ffmpeg_extra
    bundle = scope_info.get('license_bundle') or {}
    fallback_names = list(bundle.get('fallbackComponentNames', []))
    lines = [
        '## 附录 C：复现方式、SBOM 说明与已知范围限制',
        '',
        '### C.1 复现命令（默认发布口径 = PC release）',
        '',
        '在仓库根目录使用 Python 3.10+（仅标准库；依赖图由本机 flutter/cargo 生成，或复用预生成 JSON；生成器不访问网络）。PowerShell 示例：',
        '',
        '```powershell',
        '. .\\scripts\\env.ps1',
        '& python scripts/generate-release-compliance.py --scope release --strict',
        '```',
        '',
        '- 默认参数等价于 `--scope release --cargo-manifest apps/pc/rust/Cargo.toml --out-dir docs/release`；本机缓存/工具链路径默认见 `docs/release/README.md` §3。',
        '- 工具图可替换为预生成图（离线复现）：`--dart-deps-json <flutter pub deps --json 输出>` 与 `--cargo-metadata-json <cargo metadata --format-version 1 --offline --locked --filter-platform x86_64-pc-windows-msvc --manifest-path apps/pc/rust/Cargo.toml 输出>`；生成器校验图根/版本与锁文件一致，不静默退回全量 lockfile 口径。',
        '- 全量审计口径（包含 dev/test/build 依赖，非发布口径）：',
        '',
        '```powershell',
        '& python scripts/generate-release-compliance.py --scope full --out-dir docs/release-full-audit --strict',
        '```',
        '',
        '- 全量审计不得写入 docs/release（生成器会拒绝）；其输出不产生/不校验 license-texts。',
        '- 其他参数：`--pub-cache`、`--cargo-registry`、`--flutter-root`、`--flutter-exe`、`--cargo-exe`、`--scope`、`--cargo-manifest`、`--dart-deps-json`、`--cargo-metadata-json`、`--ffmpeg-compliance-dir`、`--ffmpeg-metadata`、`--no-ffmpeg-exec`、`--timestamp`、`--strict`、`--extra-dart-lockfile`/`--extra-cargo-lockfile`/`--include-build-tools`（仅 full）。',
        '- `--strict` 在任一发布门禁不满足时退出码 2（先写出供审阅的文件）：LICENSE 校验失败、UNRESOLVED > 0、检出 GPL 类表达式、原始许可证文本白名单外阻断命中、FFmpeg 不 `ok`、发布依赖图/锁文件版本不一致或图缺失、许可证原文包组件缺失/空包/无许可证原文。README 一致性检查仅告警。',
        '- 输出采用同目录临时文件 + `os.replace` 原子替换；license-texts 先写入临时目录再原子替换。固定排序、不写运行时间戳；仅在显式 `--timestamp` 时写 `metadata.timestamp`；`serialNumber` 由根应用、组件与 metadata 属性规范化 JSON 的 SHA-256 经 UUIDv5 派生。',
        '',
        '### C.2 SBOM（`sbom.cdx.json`）与许可证原文包（`license-texts/`）说明',
        '',
        '- 格式：CycloneDX 1.5 JSON（固定 specification tag 1.5 / commit `c320fc0f0b46873864927d9d5684eea7ba439728` 的 schema，校验步骤与固定 SHA-256 见 `docs/release/README.md` §5）；`metadata.component` 为根应用 `personal-music`（版本取自 `apps/pc/pubspec.yaml`）；`components` 共 ' + str(total) + ' 个 = 发布范围组件 ' + str(len(components)) + ' 个 + ' + ('FFmpeg sidecar 组件 1 个' if ffmpeg_extra else 'FFmpeg 侧未纳入（状态非 ok）') + '，与 §1.2 对账。',
        '- Scope 元数据：`metadata.properties` 记录 `pm:scope-mode=release`、发布范围与输入、Dart/Rust 依赖图规范化 SHA-256、候选/可达/排除数量与排除明细、许可证原文包路径与计数；组件属性 `pm:release-scope=included`、`pm:release-selection` 标明 Dart 运行期闭包或 Rust normal 闭包。',
        '- `bom-ref` 规则：`{source-kind}/{name}@{version}`（例如 `hosted/args@2.7.0`、`registry/...`；重复时追加路径）；purl 规则与全量口径相同（hosted `pkg:pub`、crates.io `pkg:cargo`；SDK/path/local 无 purl 并在属性中明确说明缺失）。',
        '- `licenses`：Rust 优先 `Cargo.toml` 的 SPDX 表达式；Dart 识别出的单/多许可证家族分别写入 `license.id`（`Unicode-3.0` 用 `license.name`）并附 `pm:license-multi-note`（多许可证不表示 SPDX OR/AND 结论）；项目自有包为 MIT；UNRESOLVED 不写 licenses。',
        '- 组件属性记录：生态、来源类型、第三方/自有/sdk、许可证识别方式、发布图可达性、锁文件及原始 dependency 标记、缓存相对路径、许可证文件与 SHA-256、Flutter SDK 版本、A5 回退标记（如有）等。',
        '- FFmpeg：状态 `ok` 时作为 `FFmpeg` 组件（`bom-ref=ffmpeg-sidecar@<version>`、`purl=pkg:generic/ffmpeg@<version>`、`licenses=[{"expression":"LGPL-2.1-or-later"}]`、两个二进制 SHA-256、externalReferences、configure/重链接/源码归档等属性）进入 `components`；否则不纳入且 `--strict` 失败。Android Media3 FFmpeg 扩展不在此 SBOM。',
        '- 许可证原文包：`license-texts/<ecosystem>/<name>@<version>/...` 与 `license-texts/manifest.json`；manifest 的 `components` 与 SBOM `components` 一一对应（bomRef/name/version），并绑定 SBOM `serialNumber`；manifest 记录每个文件相对路径、原文件名、role、bytes、sha256、origin、来源相对路径，不含本机绝对路径/时间戳。',
        '- 依赖范围：`components` 仅是发布依赖图可达组件（Dart 运行期闭包 + Rust normal 闭包 + FFmpeg），不包含 dev/test/build-only 组件；全量 lockfile 审计请用 `--scope full` 输出到独立目录，不能作为发布 SBOM。',
        '',
        '### C.3 当前已知限制',
        '',
        '- Dart 许可证依赖 `LICENSE*` 文本启发式识别（多许可证仅列家族，不代表 OR/AND 结论）；Rust 依赖 `Cargo.toml` 声明与本地缓存文件；两者均需发布前人工复核。`UNRESOLVED` 为 ' + str(len(groups['unresolved'])) + ' 个。',
        ('- A5 许可证原文包中有 ' + str(len(fallback_names)) + ' 个 Rust crate 的发布包不带 LICENSE 文件，使用缓存中同一许可证的标准原文替代（`origin=canonical-license-fallback`）；不是该 crate 自带文件，需 A6 人工复核：' + '、'.join(fallback_names) + '。' if fallback_names else '- A5 许可证原文包未使用标准原文回退；所有组件均使用缓存/仓库中的原始许可证文件。'),
        '- Rust 发布图根为 `apps/pc/rust/Cargo.toml`（pm_bridge，cargokit 实际构建根），不是 `native/rust_core` 单根；后者会漏掉 pm_bridge/flutter_rust_bridge 等并可能出现版本错配。',
        '- 未解析 Android Gradle/Maven 依赖，也未纳入 Android Media3 FFmpeg 扩展（P1，Android 发布阻塞）；未做完整二进制扫描或源码级许可证审计。',
        '- schema 校验依赖外部临时安装的 `jsonschema` 与固定版本 schema 文件；离线环境可按 README 的固定 SHA-256 缓存 schema 后校验。',
        '- 计数依据本次运行时的依赖图与锁定文件快照；依赖升级、flutter/cargo 重新解析或新增包后必须重新运行并重新生成证据。',
        '',
    ]
    return lines



def build_notices(
    components: list[Component],
    dart_stats: list[dict[str, Any]],
    cargo_stats: list[dict[str, Any]],
    skipped_dart_locks: list[str],
    skipped_cargo_locks: list[str],
    unlocked_manifests: list[str],
    repo_license: dict[str, Any],
    readme_check: dict[str, Any],
    ffmpeg: dict[str, Any],
    include_build_tools: bool,
    raw_hits: Optional[list[tuple[Component, LicenseFile, list[str]]]] = None,
    raw_mentions: Optional[list[tuple[Component, LicenseFile, list[str]]]] = None,
    scope_info: Optional[dict[str, Any]] = None,
    bundle_summary: Optional[dict[str, Any]] = None,
) -> str:
    release = bool(scope_info and scope_info.get('mode') == 'release')
    groups = component_groups(components)
    lines: list[str] = []
    if release:
        lines.extend(render_notices_overview_release(
            components, groups, repo_license, readme_check, ffmpeg, scope_info or {}, bundle_summary,
        ))
    else:
        lines.extend(render_notices_overview(
            components, groups, dart_stats, cargo_stats, skipped_dart_locks, skipped_cargo_locks,
            unlocked_manifests, repo_license, readme_check, ffmpeg, include_build_tools,
        ))
    lines.extend(['## 3. Dart 组件', ''])
    lines.extend(render_component_section(
        '3.1 pub.dev 第三方包（hosted）',
        ('† 标记：许可证由本地 LICENSE* 文本自动识别（启发式，发布前需复核）。本表只含发布依赖图（apps/pc 运行期可达）中的包；不以 lockfile 的 dev 标记单独排除可达组件。' if release else '† 标记：许可证由本地 LICENSE* 文本自动识别（启发式，发布前需复核）。依赖类型取自 pubspec.lock。'),
        groups['dart_hosted'],
        scope_info,
    ))
    lines.extend(render_component_section(
        '3.2 Flutter SDK 组件（sdk）',
        '† 标记同上。SDK 子包在 lockfile 中版本为 `0.0.0`；实际 Flutter SDK 版本见组件属性。许可证取自本地 Flutter SDK。',
        groups['dart_sdk'],
        scope_info,
    ))
    lines.extend(render_component_section(
        '3.3 项目自有 Dart 包（path，非第三方）',
        '适用仓库根 MIT LICENSE，不计入第三方数量。',
        groups['dart_path'],
        scope_info,
    ))
    if groups['dart_other']:
        lines.extend(render_component_section('3.4 其他来源 Dart 组件', '来源不在支持列表内，需人工复核。', groups['dart_other'], scope_info))
    lines.extend(['## 4. Rust 组件', ''])
    lines.extend(render_component_section(
        '4.1 crates.io 第三方 crates（registry）',
        '许可证为 Cargo.toml 的 `license` 字段（SPDX 风格；斜杠写法在 SBOM 中规范化为 `OR`）；‡ 表示由 `license-file` 指定文件的文本自动识别（启发式）。',
        groups['rust_registry'],
        scope_info,
    ))
    lines.extend(render_component_section(
        '4.2 项目自有 Rust crate（local）',
        ('发布依赖图中无 `source` 的本地 crate（root 与路径依赖成员），适用仓库根 MIT LICENSE，不计入第三方数量。' if release else 'Cargo.lock 中无 `source` 的 workspace 成员，适用仓库根 MIT LICENSE，不计入第三方数量。'),
        groups['rust_local'],
        scope_info,
    ))
    if groups['rust_other']:
        lines.extend(render_component_section('4.3 其他来源 Rust 组件', '来源不是 crates.io registry，需人工复核。', groups['rust_other'], scope_info))
    lines.extend(render_unresolved_section(groups))
    lines.extend(render_copyleft_section(groups, components, raw_hits, raw_mentions))
    lines.extend(render_ffmpeg_section(ffmpeg))
    if release:
        lines.extend(render_license_texts_section(components, scope_info or {}, bundle_summary))
    lines.extend(render_appendix_a(components))
    lines.extend(render_appendix_b(ffmpeg))
    lines.extend(render_appendix_c(groups, components, ffmpeg, scope_info))
    return '\n'.join(lines).rstrip() + '\n'


SBOM_SOURCE_ORDER = {'hosted': 0, 'sdk': 1, 'path': 2, 'registry': 3, 'local': 4, 'other': 5}


def read_pubspec_version(project_root: Path, rel: str) -> str:
    path = project_root / rel
    if not path.is_file():
        return ''
    match = re.search(r'(?m)^version:\s*(.+?)\s*$', read_text(path))
    return match.group(1).strip().strip('"').strip("'") if match else ''


def sbom_sort_key(component: Component) -> tuple[Any, ...]:
    return (
        0 if component.ecosystem == 'dart' else 1,
        SBOM_SOURCE_ORDER.get(component.source_kind, 9),
        component.name.lower(),
        component.name,
        component.version,
        component.extra.get('pm:path', ''),
    )


def assign_bom_refs(components: list[Component]) -> None:
    used: set[str] = set()
    for component in sorted(components, key=sbom_sort_key):
        base = component.source_kind + '/' + component.name + '@' + component.version
        ref = base
        if ref in used:
            suffix = component.extra.get('pm:path') or component.ecosystem
            ref = base + '#' + suffix
            counter = 2
            while ref in used:
                ref = base + '#' + suffix + '-' + str(counter)
                counter += 1
        used.add(ref)
        component.bom_ref = ref


def sbom_component(component: Component, release: bool = False) -> dict[str, Any]:
    item: dict[str, Any] = {
        'type': 'library',
        'bom-ref': component.bom_ref,
        'name': component.name,
        'version': component.version or '0.0.0',
    }
    if component.purl:
        item['purl'] = component.purl
    if not component.unresolved:
        if component.license_expression:
            item['licenses'] = [{'expression': component.license_expression}]
        elif component.license_ids:
            item['licenses'] = license_choices_for_ids(component.license_ids)
    if component.hashes:
        item['hashes'] = component.hashes
    properties: list[dict[str, str]] = []
    def add_property(name: str, value: Any) -> None:
        if value is None:
            return
        text = str(value)
        if text == '':
            return
        properties.append({'name': name, 'value': text})
    add_property('pm:ecosystem', component.ecosystem)
    add_property('pm:source-type', component.source_kind)
    add_property('pm:scope', component.scope)
    if release:
        add_property('pm:release-scope', 'included')
        add_property('pm:release-selection', 'dart-runtime-reachable' if component.ecosystem == 'dart' else 'rust-normal-reachable')
        add_property('pm:license-texts-directory', bundle_relative_dir(component.ecosystem, component.name, component.version))
    add_property('pm:license-status', 'UNRESOLVED' if component.unresolved else 'RESOLVED')
    add_property('pm:license-resolution', component.license_resolution)
    if not component.unresolved and component.license_expression is None and len(component.license_ids) > 1:
        add_property('pm:license-multi-note', '多个许可证对象来自同一或多个本地许可证文件的文本识别；不表示 SPDX OR/AND 结论，可能为不同文件/部分适用不同许可，需人工判定')
    add_property('pm:purl-status', 'present' if component.purl else component.purl_status)
    add_property('pm:source-url', component.source_url)
    add_property('pm:lockfiles', '; '.join(component.lockfiles))
    dependency_parts = []
    for rel in sorted(component.lockfile_deps):
        dependency_parts.append(rel + ' [' + ', '.join(sorted(component.lockfile_deps[rel])) + ']')
    add_property('pm:lockfile-dependencies', '; '.join(dependency_parts))
    if component.ecosystem == 'dart':
        kinds = component_dependency_kinds(component)
        if release:
            add_property('pm:dependency-kinds', 'release-runtime-reachable')
            add_property('pm:lockfile-dependency-kinds', ', '.join(kinds) if kinds else 'unknown')
        else:
            add_property('pm:dependency-kinds', ', '.join(kinds) if kinds else 'unknown')
        if kinds == ['direct dev'] and not release:
            add_property('pm:direct-dev-only', 'true')
    else:
        if release:
            add_property('pm:dependency-kinds', 'release-normal-reachable')
            add_property('pm:lockfile-dependency-kinds', 'not classified (Cargo.lock may include dev/build dependencies)')
        else:
            add_property('pm:dependency-kinds', 'not classified (Cargo.lock may include dev/build dependencies)')
    add_property('pm:local-cache-path', component.cache_rel_dir)
    if component.license_files:
        add_property('pm:license-files', '; '.join(info.name + ' (sha256=' + info.sha256 + ')' for info in component.license_files))
    if component.license_files_missing:
        add_property('pm:license-files-missing', 'true')
    if release and component.bundle_fallback:
        add_property('pm:license-text-fallback', 'true')
    if component.unresolved_reason:
        add_property('pm:unresolved-reason', component.unresolved_reason)
    if component.notes:
        add_property('pm:notes', '; '.join(component.notes))
    for key in sorted(component.extra):
        add_property(key, component.extra[key])
    item['properties'] = properties
    return item


def ffmpeg_sbom_component(ffmpeg: dict[str, Any]) -> Optional[dict[str, Any]]:
    if ffmpeg.get('status') != 'ok':
        return None
    version = str(ffmpeg.get('version') or '').strip()
    if not version:
        return None
    hashes: list[dict[str, str]] = []
    binary_details: list[str] = []
    for item in sorted(ffmpeg.get('binaries', []), key=lambda entry: str(entry.get('path'))):
        resolved = item.get('resolved')
        if not isinstance(resolved, Path) or not resolved.is_file():
            continue
        digest = sha256_file(resolved)
        hashes.append({'alg': 'SHA-256', 'content': digest})
        binary_details.append(str(item['path']) + '=' + digest + ' (' + fmt_bytes(resolved.stat().st_size) + ')')
    if not hashes:
        return None
    def check_detail(prefix: str) -> str:
        for check in ffmpeg.get('checks', []):
            if check['name'].startswith(prefix):
                return check['detail']
        return ''
    enabled_parts = []
    for label, field in (('decoders', 'decoders'), ('demuxers', 'demuxers'), ('encoders', 'encoders'), ('muxers', 'muxers'), ('protocols', 'protocols')):
        value = ffmpeg.get(field) or ''
        if value:
            enabled_parts.append(label + '=' + str(value))
    properties: list[tuple[str, Any]] = [
        ('pm:ffmpeg-status', 'ok'),
        ('pm:ffmpeg-component-kind', 'PC sidecar binaries (ffmpeg.exe, ffprobe.exe)'),
        ('pm:ffmpeg-version-verification', check_detail('版本一致性')),
        ('pm:ffmpeg-manifest', (str(ffmpeg.get('metadata_path') or 'manifest.json')) + '; sha256=' + str(ffmpeg.get('metadata_sha256') or '')),
        ('pm:ffmpeg-configure', ffmpeg.get('configure') or ''),
        ('pm:ffmpeg-license-declared', ffmpeg.get('license') or ''),
        ('pm:ffmpeg-enabled-components', '; '.join(enabled_parts)),
        ('pm:ffmpeg-build-utc', ffmpeg.get('built_utc') or ''),
        ('pm:ffmpeg-binary-hashes', '; '.join(binary_details)),
        ('pm:ffmpeg-live-verification', check_detail('实际二进制')),
        ('pm:ffmpeg-source-archive', (str(ffmpeg.get('source_archive_path') or '') + ('; sha256=' + str(ffmpeg.get('source_archive_sha256')) if ffmpeg.get('source_archive_sha256') else ''))),
        ('pm:ffmpeg-source-tree', str(ffmpeg.get('source_dir') or '') + ('; objects=' + str(ffmpeg.get('object_count')) if ffmpeg.get('object_count') else '')),
        ('pm:ffmpeg-relink-materials', ffmpeg.get('relink_materials') or ''),
        ('pm:ffmpeg-relink-libs', ', '.join(ffmpeg.get('relink_libs', []))),
        ('pm:ffmpeg-relink-headers', str(ffmpeg.get('header_count') or '')),
        ('pm:ffmpeg-compliance-readme', ffmpeg.get('compliance_readme') or ''),
        ('pm:ffmpeg-checks', '; '.join(check['name'] + '=' + check['status'] for check in ffmpeg.get('checks', []))),
        ('pm:ffmpeg-material-root', 'ffmpeg-sidecar material directory (outside repository; must be shipped with release; see THIRD_PARTY_NOTICES.md section 7)'),
        ('pm:ffmpeg-license-note', 'Declared LGPL-2.1-or-later; configure/config.h/version/SHA-256 cross-checked; GPL/nonfree/version3 disabled; owner/legal review still required'),
    ]
    compact_properties = [{'name': name, 'value': str(value)} for name, value in properties if value is not None and str(value) != '']
    source_url = FFMPEG_SOURCE_URL_TEMPLATE.format(version=version)
    archive_sha = str(ffmpeg.get('source_archive_sha256') or '')
    return {
        'type': 'application',
        'bom-ref': 'ffmpeg-sidecar@' + version,
        'name': 'FFmpeg',
        'version': version,
        'description': 'LGPL-only statically linked FFmpeg sidecar for personal-music PC (ffmpeg.exe + ffprobe.exe)',
        'purl': 'pkg:generic/ffmpeg@' + urlquote(version, safe='._-~'),
        'licenses': [{'expression': 'LGPL-2.1-or-later'}],
        'hashes': hashes,
        'externalReferences': [
            {'type': 'distribution', 'url': source_url, 'comment': 'Upstream corresponding source archive' + ('; sha256 ' + archive_sha if archive_sha else '')},
            {'type': 'vcs', 'url': REPO_URL, 'comment': 'personal-music repository: builder script scripts/build-ffmpeg-sidecar.ps1; compliance materials are external and must be shipped with release'},
        ],
        'properties': compact_properties,
        'scope': 'required',
    }

def build_sbom(
    project_root: Path,
    components: list[Component],
    dart_stats: list[dict[str, Any]],
    cargo_stats: list[dict[str, Any]],
    repo_license: dict[str, Any],
    readme_check: dict[str, Any],
    ffmpeg: dict[str, Any],
    gpl_hits: list[Component],
    mpl_hits: list[Component],
    raw_hits: list[tuple[Component, LicenseFile, list[str]]],
    raw_mentions: list[tuple[Component, LicenseFile, list[str]]],
    scope_info: Optional[dict[str, Any]] = None,
    timestamp: Optional[str] = None,
) -> dict[str, Any]:
    release = bool(scope_info and scope_info.get('mode') == 'release')
    groups = component_groups(components)
    assign_bom_refs(components)
    root_version = read_pubspec_version(project_root, 'apps/pc/pubspec.yaml') or '0.0.0'
    android_version = read_pubspec_version(project_root, 'apps/app/pubspec.yaml') or 'unknown'
    root_component: dict[str, Any] = {
        'type': 'application',
        'bom-ref': 'application:personal-music',
        'name': PROJECT_NAME,
        'version': root_version,
        'description': ('personal-music PC release scope (Windows x64) SBOM; Android/App is not in scope' if release else 'personal-music: 本地优先的 Windows 桌面端 + Android 音乐库/播放器（V1）'),
        'properties': [
            {'name': 'pm:source-repository', 'value': REPO_URL},
            {'name': 'pm:root-version-source', 'value': 'apps/pc/pubspec.yaml'},
            {'name': 'pm:android-version', 'value': android_version},
            {'name': 'pm:license-file', 'value': 'LICENSE'},
        ],
    }
    if 'MIT' in repo_license.get('ids', []):
        root_component['licenses'] = [{'license': {'id': 'MIT'}}]
    lockfile_parts = [stat['lockfile'] + ' (' + str(stat['total']) + ')' for stat in dart_stats + cargo_stats]
    license_check = 'PASS' if repo_license.get('pass') else 'FAIL: ' + '；'.join(repo_license.get('problems', []))
    readme_status = 'PASS' if readme_check.get('pass') else 'WARN: ' + '；'.join(readme_check.get('issues', []))
    gpl_summary = 'none' if not gpl_hits else '; '.join(c.name + '@' + c.version for c in gpl_hits)
    mpl_summary = 'none' if not mpl_hits else '; '.join(c.name + '@' + c.version for c in mpl_hits)
    raw_summary = 'none' if not raw_hits else '; '.join(c.name + '@' + c.version + ' ' + info.name + ' [' + ', '.join(hits) + ']' for c, info, hits in raw_hits)
    raw_mention_summary = 'none' if not raw_mentions else '; '.join(c.name + '@' + c.version + ' ' + info.name + ' [' + ', '.join(hits) + ']' for c, info, hits in raw_mentions)
    ffmpeg_component = ffmpeg_sbom_component(ffmpeg)
    ffmpeg_extra = 1 if ffmpeg_component is not None else 0
    direct_dev = direct_dev_only_dart(components)
    counts = (
        'dart=' + str(len(groups['dart_hosted']) + len(groups['dart_sdk']) + len(groups['dart_path']) + len(groups['dart_other'])) +
        ' (hosted=' + str(len(groups['dart_hosted'])) + ', sdk=' + str(len(groups['dart_sdk'])) +
        ', path=' + str(len(groups['dart_path'])) + ', other=' + str(len(groups['dart_other'])) + '); ' +
        'rust=' + str(len(groups['rust_registry']) + len(groups['rust_local']) + len(groups['rust_other'])) +
        ' (registry=' + str(len(groups['rust_registry'])) + ', local=' + str(len(groups['rust_local'])) +
        ', other=' + str(len(groups['rust_other'])) + '); ' +
        ('release_components=' + str(len(components)) if release else 'lockfile_components=' + str(len(components))) +
        '; ffmpeg_components=' + str(ffmpeg_extra) + '; sbom_components=' + str(len(components) + ffmpeg_extra) +
        ('; excluded_dart=' + str(scope_info.get('dart_excluded_count', 0)) + '; excluded_cargo_graph=' + str(scope_info.get('cargo_excluded_count', 0)) +
         '; cargo_lock_not_in_platform_graph=' + str(scope_info.get('cargo_lock_not_in_graph', 0)) if release else '')
    )
    ffmpeg_status = str(ffmpeg.get('status', '')) + ': ' + str(ffmpeg.get('status_label', ''))
    live_check_detail = next((check['detail'] for check in ffmpeg.get('checks', []) if check['name'].startswith('实际二进制')), 'not checked')
    release_props: list[tuple[str, Any]] = []
    if release:
        scope = scope_info or {}
        bundle = scope.get('license_bundle') or {}
        lf_summary = (
            'license-texts/manifest.json; components=' + str(bundle.get('components', 0)) +
            '; files=' + str(bundle.get('files', 0)) + '; bytes=' + str(bundle.get('bytes', 0)) +
            '; nestedFiles=' + str(bundle.get('nestedFiles', 0)) + '; nestedComponents=' + str(bundle.get('nestedComponents', 0)) +
            '; fallbackComponents=' + str(bundle.get('fallbackComponents', 0)) +
            '; validate with docs/release/tools/validate_license_texts.py and package-windows.ps1'
        )
        release_props = [
            ('pm:scope-root', 'application=' + PROJECT_NAME + '@' + root_version + ' (metadata.component); dart root=' + str(scope.get('dart_root_name')) + '@' + str(scope.get('dart_root_version')) + '; rust root=' + str(scope.get('cargo_root_name')) + '@' + str(scope.get('cargo_root_version'))),
            ('pm:scope-inputs', 'dart: lockfile=' + str(scope.get('dart_lockfile')) + '; graph=' + str(scope.get('dart_graph_method')) + '; rust: manifest=' + str(scope.get('cargo_manifest')) + '; lockfile=' + str(scope.get('cargo_lockfile')) + '; graph=' + str(scope.get('cargo_graph_method')) + '; ffmpeg: PC sidecar compliance materials'),
            ('pm:release-graph-dart', 'root=' + str(scope.get('dart_root_name')) + '@' + str(scope.get('dart_root_version')) + '; candidates=' + str(scope.get('dart_candidates')) + '; reachable=' + str(scope.get('dart_reachable')) + '; excluded=' + str(scope.get('dart_excluded_count')) + '; canonicalGraphSha256=' + str(scope.get('dart_graph_sha256'))),
            ('pm:release-graph-rust', 'root=' + str(scope.get('cargo_root_name')) + '@' + str(scope.get('cargo_root_version')) + '; candidates=' + str(scope.get('cargo_candidates')) + '; reachable=' + str(scope.get('cargo_reachable')) + '; excludedInGraph=' + str(scope.get('cargo_excluded_count')) + '; cargoLockEntries=' + str(scope.get('cargo_lock_total')) + '; cargoLockEntriesNotInPlatformGraph=' + str(scope.get('cargo_lock_not_in_graph')) + '; canonicalGraphSha256=' + str(scope.get('cargo_graph_sha256'))),
            ('pm:release-excluded-dart', '; '.join(scope.get('dart_excluded', [])) or 'none'),
            ('pm:release-excluded-cargo', '; '.join(scope.get('cargo_excluded', [])) or 'none'),
            ('pm:release-rust-root-note', 'Rust release graph root is apps/pc/rust (pm_bridge), the crate cargokit actually builds for Windows; native/rust_core (pm-audio) is a path dependency and its normal dependencies are included. Do NOT use the native/rust_core-only graph for release SBOM: it omits pm_bridge/flutter_rust_bridge and may use different locked versions.'),
            ('pm:license-texts', lf_summary),
            ('pm:license-texts-fallbacks', '; '.join(bundle.get('fallbackComponentNames', [])) or 'none'),
            ('pm:license-texts-missing', '; '.join(bundle.get('missingComponentNames', [])) or 'none'),
            ('pm:license-texts-note', 'license-texts/<ecosystem>/<name>@<version>/ holds each SBOM component top-level LICENSE/COPYING/UNLICENSE/NOTICE/AUTHORS/PATENTS files plus nested legal-like declaration files collected recursively below pub-cache/cargo-registry component roots (manifest entries with nested=true); manifest.json binds to this SBOM serialNumber. Nested files are disclosure-only and are never used for license identification. canonical-license-fallback entries are canonical license texts from another cached crate with the same license id (upstream crate archive had no top-level LICENSE file) and require A6 human review.'),
        ]
    else:
        release_props = [('pm:license-texts', 'not generated in full lockfile audit scope')]
    metadata_properties: list[tuple[str, Any]] = [
        ('pm:project', PROJECT_NAME),
        ('pm:scope', ('PC release (Windows x64): apps/pc runtime Dart dependency graph + apps/pc/rust (pm_bridge) normal Rust dependency graph + PC FFmpeg sidecar; excludes dev/test/build-only dependencies; Android/App, Android Gradle/Maven and Android Media3 FFmpeg extension are NOT covered' if release else 'full lockfile audit (NOT the release scope): all discovered Dart pubspec.lock + Rust Cargo.lock entries including dev/test/build dependencies; Android Gradle/Maven not covered; FFmpeg PC sidecar is a component only when verified status=ok; Android Media3 FFmpeg extension not covered')),
        ('pm:scope-mode', 'release' if release else 'full'),
        ('pm:generator', GENERATOR_NAME + ' ' + GENERATOR_VERSION),
        ('pm:license-check', license_check),
        ('pm:readme-check', readme_status + ' (non-gating: root README/download docs are owned by S5-01/S5-03)'),
        ('pm:component-counts', counts),
        ('pm:lockfiles', '; '.join(lockfile_parts)),
        *release_props,
        ('pm:unresolved-count', len(groups['unresolved'])),
        ('pm:unresolved', ', '.join(c.source_kind + '/' + c.name + '@' + c.version for c in groups['unresolved']) or 'none'),
        ('pm:gpl-scan', gpl_summary),
        ('pm:copyleft-scan', mpl_summary),
        ('pm:gpl-text-scan', raw_summary),
        ('pm:gpl-text-scan-mentions', raw_mention_summary),
        ('pm:gpl-text-scan-note', 'Raw LICENSE text scan splits blocking GPL-family/SSPL/BUSL license text from non-blocking identifier mentions; MPL-2.0 texts are whitelisted for secondary-license references; human review still required'),
        ('pm:dependency-scope-note', ('Release scope selected by dependency graph reachability, NOT by lockfile listing: Dart = closure of apps/pc root directDependencies over dependencies (root dev dependencies and their exclusive transitive packages excluded); Rust = normal (dep_kinds.kind==null) closure of apps/pc/rust root package pm_bridge filtered for x86_64-pc-windows-msvc; FFmpeg PC sidecar included when status=ok. Full lockfile audit (dev/test/build included) requires --scope full into a separate output directory.' if release else 'Lockfile lists include dev/test/build dependencies and are NOT the exact shipped component set; S5-03 must derive release scope (e.g. dart pub deps / cargo metadata). Dart components that appear only as direct dev in included lockfiles: ' + str(len(direct_dev)) + '; Rust dependency kinds are not classified by this generator.')),
        ('pm:direct-dev-only-dart', ('none (excluded from release scope)' if release else ('; '.join(direct_dev) or 'none'))),
        ('pm:ffmpeg-status', ffmpeg_status),
        ('pm:ffmpeg-version', ffmpeg.get('version') or 'MISSING'),
        ('pm:ffmpeg-license', ffmpeg.get('license') or 'MISSING'),
        ('pm:ffmpeg-configure', ffmpeg.get('configure') or 'MISSING'),
        ('pm:ffmpeg-relink-materials', ffmpeg.get('relink_materials') or 'MISSING'),
        ('pm:ffmpeg-metadata', ffmpeg.get('metadata_path') or 'MISSING'),
        ('pm:ffmpeg-manifest-sha256', ffmpeg.get('manifest_sha256') or ''),
        ('pm:ffmpeg-source-archive-sha256', ffmpeg.get('source_archive_sha256') or ''),
        ('pm:ffmpeg-binary-verification', live_check_detail),
        ('pm:ffmpeg-bom-ref', ffmpeg_component['bom-ref'] if ffmpeg_component is not None else 'omitted (status=' + str(ffmpeg.get('status', '')) + ')'),
        ('pm:ffmpeg-note', 'FFmpeg sidecar is included in components only when status=ok; compliance details are in THIRD_PARTY_NOTICES.md section 7'),
        ('pm:sbom-reproducibility', 'components sorted deterministically; serialNumber = urn:uuid:UUIDv5(repo URL + /sbom/ + SHA-256(canonical root+components+metadata properties JSON)); metadata.timestamp omitted unless --timestamp is passed'),
    ]
    metadata: dict[str, Any] = {
        'component': root_component,
        'tools': {
            'components': [{
                'type': 'application',
                'name': GENERATOR_NAME,
                'version': GENERATOR_VERSION,
                'description': 'Generates deterministic third-party notices, CycloneDX 1.5 SBOM and per-component license-text bundle for the PC release dependency graph (stdlib only; no network) or a full lockfile audit (--scope full).',
            }],
        },
        'properties': [{'name': name, 'value': str(value)} for name, value in metadata_properties],
    }
    if timestamp:
        metadata['timestamp'] = timestamp
    component_dicts = [sbom_component(component, release=release) for component in sorted(components, key=sbom_sort_key)]
    if ffmpeg_component is not None:
        component_dicts.append(ffmpeg_component)
    canonical = json.dumps({'root': root_component, 'components': component_dicts, 'metadata_properties': metadata['properties']}, ensure_ascii=False, sort_keys=True, separators=(',', ':'))
    digest = sha256_bytes(canonical.encode('utf-8'))
    serial = 'urn:uuid:' + str(uuid.uuid5(uuid.NAMESPACE_URL, REPO_URL + '/sbom/' + digest))
    return {
        'bomFormat': 'CycloneDX',
        'specVersion': '1.5',
        'serialNumber': serial,
        'version': 1,
        'metadata': metadata,
        'components': component_dicts,
    }


def validate_generated_outputs(
    notices_text: str,
    sbom_text: str,
    components: list[Component],
    expect_ffmpeg_component: bool = False,
    scope_info: Optional[dict[str, Any]] = None,
    bundle_plan: Optional[LicenseBundlePlan] = None,
) -> list[str]:
    release = bool(scope_info and scope_info.get('mode') == 'release')
    errors: list[str] = []
    try:
        data = json.loads(sbom_text)
    except Exception as exc:
        return ['SBOM JSON 解析失败: ' + str(exc)]
    if data.get('bomFormat') != 'CycloneDX':
        errors.append('bomFormat 不是 CycloneDX')
    if data.get('specVersion') != '1.5':
        errors.append('specVersion 不是 1.5')
    if not re.fullmatch(r'urn:uuid:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}', str(data.get('serialNumber', ''))):
        errors.append('serialNumber 不是合法 urn:uuid')
    metadata = data.get('metadata')
    if not isinstance(metadata, dict) or not isinstance(metadata.get('component'), dict):
        errors.append('metadata.component 缺失')
    metadata_properties: dict[str, str] = {}
    if isinstance(metadata, dict) and isinstance(metadata.get('properties'), list):
        metadata_properties = {str(prop.get('name')): str(prop.get('value')) for prop in metadata['properties'] if isinstance(prop, dict)}
    items = data.get('components')
    if not isinstance(items, list):
        errors.append('components 不是数组')
        return errors
    expected_total = len(components) + (1 if expect_ffmpeg_component else 0)
    if len(items) != expected_total:
        errors.append('components 数量与预期不一致: ' + str(len(items)) + ' != ' + str(expected_total) + '（锁定组件 ' + str(len(components)) + '，FFmpeg 组件 ' + ('1' if expect_ffmpeg_component else '0') + '）')
    refs = [str(item.get('bom-ref', '')) for item in items]
    if len(set(refs)) != len(refs):
        errors.append('bom-ref 不唯一')
    ffmpeg_items = 0
    for item in items:
        ref = item.get('bom-ref')
        if not ref:
            errors.append('组件缺少 bom-ref: ' + str(item.get('name')))
        props = {str(prop.get('name')): str(prop.get('value')) for prop in item.get('properties', []) if isinstance(prop, dict)}
        is_ffmpeg = props.get('pm:ffmpeg-status') == 'ok'
        if is_ffmpeg:
            ffmpeg_items += 1
            if 'purl' not in item:
                errors.append('FFmpeg 组件缺少 purl')
            if not item.get('licenses'):
                errors.append('FFmpeg 组件缺少 licenses')
            if len(item.get('hashes', [])) < 2:
                errors.append('FFmpeg 组件缺少 ffmpeg.exe/ffprobe.exe 两个 SHA-256 哈希')
            if not item.get('externalReferences'):
                errors.append('FFmpeg 组件缺少 externalReferences')
            continue
        if 'purl' not in item and not props.get('pm:purl-status', '').startswith('MISSING'):
            errors.append('缺少 purl 且未明确记录缺失: ' + str(item.get('name')))
        status = props.get('pm:license-status')
        licenses = item.get('licenses')
        if status == 'RESOLVED' and not licenses:
            errors.append('已解析许可证但缺少 licenses: ' + str(item.get('name')))
        if status == 'UNRESOLVED' and licenses:
            errors.append('UNRESOLVED 组件不应带 licenses: ' + str(item.get('name')))
    expected_ffmpeg = 1 if expect_ffmpeg_component else 0
    if ffmpeg_items != expected_ffmpeg:
        errors.append('FFmpeg 组件数量与预期不一致: ' + str(ffmpeg_items) + ' != ' + str(expected_ffmpeg))
    required_markers = ['THIRD_PARTY_NOTICES', 'UNRESOLVED 清单', 'FFmpeg（LGPL）合规声明']
    if release:
        required_markers.extend(['scope=release', '发布范围输入与依赖图', '许可证原文包（A5）'])
        if metadata_properties.get('pm:scope-mode') != 'release':
            errors.append('metadata.properties 缺少正确的 pm:scope-mode=release')
        for key in ('pm:release-graph-dart', 'pm:release-graph-rust', 'pm:license-texts', 'pm:component-counts'):
            if not metadata_properties.get(key):
                errors.append('metadata.properties 缺少 ' + key)
        excluded_names = set(scope_info.get('dart_excluded', []) if scope_info else []) | set(scope_info.get('cargo_excluded', []) if scope_info else [])
        for item in items:
            props = {str(prop.get('name')): str(prop.get('value')) for prop in item.get('properties', []) if isinstance(prop, dict)}
            item_key = str(item.get('name')) + '@' + str(item.get('version'))
            if item_key in excluded_names:
                errors.append('已排除的组件出现在发布 SBOM 中: ' + item_key)
            is_ffmpeg = props.get('pm:ffmpeg-status') == 'ok'
            if not is_ffmpeg and props.get('pm:release-scope') != 'included':
                errors.append('发布 SBOM 组件缺少 pm:release-scope=included: ' + item_key)
            if props.get('pm:direct-dev-only') == 'true':
                errors.append('发布 SBOM 不含仅 dev 组件，但出现 pm:direct-dev-only=true: ' + item_key)
        if bundle_plan is not None:
            plan_refs = [str(entry.get('bomRef')) for entry in bundle_plan.entries]
            if len(plan_refs) != len(items):
                errors.append('许可证原文包组件数与 SBOM components 不一致: ' + str(len(plan_refs)) + ' != ' + str(len(items)))
            if set(plan_refs) != set(refs):
                errors.append('许可证原文包组件集合与 SBOM components 不一一对应')
            totals = bundle_plan.totals
            if totals.get('components') != len(bundle_plan.entries) or totals.get('files') != len(bundle_plan.writes):
                errors.append('许可证原文包 totals 与条目/文件数不一致')
        if not all(key in notices_text for key in ('许可证原文包（A5）', 'license-texts/manifest.json')):
            errors.append('通知缺少 A5 许可证原文包说明')
    else:
        if metadata_properties.get('pm:scope-mode') != 'full':
            errors.append('全量口径 SBOM 缺少 pm:scope-mode=full')
    for marker in required_markers:
        if marker not in notices_text:
            errors.append('通知文件缺少章节/标记: ' + marker)
    return errors


def resolve_default_pub_cache() -> Path:
    candidates = [DEFAULT_PUB_CACHE]
    env = os.environ.get('PUB_CACHE')
    if env:
        candidates.append(Path(env) / 'hosted' / 'pub.dev')
    candidates.append(Path.home() / 'AppData' / 'Local' / 'Pub' / 'Cache' / 'hosted' / 'pub.dev')
    candidates.append(Path.home() / '.pub-cache' / 'hosted' / 'pub.dev')
    for candidate in candidates:
        if candidate.is_dir():
            return candidate
    return DEFAULT_PUB_CACHE


def resolve_default_cargo_registry() -> Path:
    candidates = [DEFAULT_CARGO_REGISTRY]
    env = os.environ.get('CARGO_HOME')
    if env:
        candidates.append(Path(env) / 'registry' / 'src')
    candidates.append(Path.home() / '.cargo' / 'registry' / 'src')
    for candidate in candidates:
        if candidate.is_dir():
            return candidate
    return DEFAULT_CARGO_REGISTRY


def resolve_flutter_root(explicit: Optional[Path]) -> Optional[Path]:
    if explicit is not None:
        return explicit.expanduser().resolve()
    candidates: list[Path] = []
    env = os.environ.get('FLUTTER_ROOT')
    if env:
        candidates.append(Path(env))
    candidates.extend(DEFAULT_FLUTTER_ROOTS)
    for candidate in candidates:
        if (candidate / 'bin' / 'cache' / 'flutter.version.json').is_file() or (candidate / 'LICENSE').is_file():
            return candidate.resolve()
    return None


def read_flutter_version(flutter_root: Optional[Path]) -> str:
    if flutter_root is None:
        return ''
    version_json = flutter_root / 'bin' / 'cache' / 'flutter.version.json'
    if version_json.is_file():
        try:
            data = json.loads(read_text(version_json))
            version = data.get('frameworkVersion') or data.get('flutterVersion') or ''
            if version:
                return str(version)
        except Exception:
            pass
    version_file = flutter_root / 'version'
    if version_file.is_file():
        return first_meaningful_line(read_text(version_file), 40)
    return ''


def build_arg_parser() -> argparse.ArgumentParser:
    script_dir = Path(__file__).resolve().parent
    default_project_root = script_dir.parent
    parser = argparse.ArgumentParser(
        prog=GENERATOR_NAME,
        description='Generate deterministic THIRD_PARTY_NOTICES.md, CycloneDX 1.5 SBOM and (release scope) per-component license-text bundle. Default scope is the PC release dependency graph; --scope full reproduces the lockfile-wide audit scope.',
    )
    parser.add_argument('--project-root', type=Path, default=default_project_root, help='仓库根目录（默认：脚本所在 scripts/ 的上一级）')
    parser.add_argument('--scope', choices=['release', 'full'], default='release', help='release（默认）：PC 发布依赖图（apps/pc Dart 运行期闭包 + apps/pc/rust Rust normal 闭包 + FFmpeg），生成 license-texts；full：原全量 lockfile 审计口径（含 dev/test/build，非发布口径，必须输出到 docs/release 及其子目录之外的目录）')
    parser.add_argument('--cargo-manifest', type=Path, default=None, help='release scope 的 Rust 依赖图根 Cargo.toml（默认：<project-root>/apps/pc/rust/Cargo.toml，即 cargokit 实际构建的 pm_bridge；也可用 native/rust_core/Cargo.toml 做审计，但不得冒充发布口径）')
    parser.add_argument('--dart-deps-json', type=Path, default=None, help='release scope：预生成 flutter pub deps --json 输出（不调用 flutter；须与 apps/pc 当前 pubspec.yaml 运行期 dependencies、direct main 及 pubspec.lock 做完整性校验）')
    parser.add_argument('--cargo-metadata-json', type=Path, default=None, help='release scope：预生成 cargo metadata --format-version 1 --offline --locked --filter-platform x86_64-pc-windows-msvc 输出（不调用 cargo；须与 --cargo-manifest 指向的 Cargo.lock 及根 normal 依赖交叉校验）')
    parser.add_argument('--flutter-exe', type=Path, default=None, help='release scope 调用 flutter 的可执行文件（默认从 Flutter SDK/PATH 推导；失败时报错而非回退全量口径）')
    parser.add_argument('--cargo-exe', type=Path, default=None, help='release scope 调用 cargo 的可执行文件（默认从 CARGO_HOME/PATH 推导）')
    parser.add_argument('--pub-cache', type=Path, default=None, help='pub hosted 缓存目录（默认：D:/toolchains/cache/pub/hosted/pub.dev，其次 PUB_CACHE / 常见本地缓存）')
    parser.add_argument('--cargo-registry', type=Path, default=None, help='cargo registry src 目录（默认：D:/toolchains/rust/cargo/registry/src，其次 CARGO_HOME / ~/.cargo）')
    parser.add_argument('--flutter-root', type=Path, default=None, help='Flutter SDK 根目录（默认：D:/toolchains/flutter/flutter，其次 FLUTTER_ROOT）')
    parser.add_argument('--ffmpeg-compliance-dir', type=Path, default=None, help='FFmpeg 合规材料目录（默认：D:/toolchains/ffmpeg-sidecar/compliance）')
    parser.add_argument('--ffmpeg-metadata', type=Path, default=None, help='显式指定 FFmpeg 元数据 JSON（默认自动发现 manifest.json / ffmpeg-compliance.json）')
    parser.add_argument('--out-dir', type=Path, default=None, help='输出目录（release 默认：<project-root>/docs/release；full 必须显式指定 docs/release 及其子目录之外的不同目录）')
    parser.add_argument('--include-build-tools', action='store_true', help='仅 full：纳入 cargokit 随源码 vendored 的构建工具 pubspec.lock（默认排除）')
    parser.add_argument('--extra-dart-lockfile', action='append', default=[], type=Path, metavar='PATH', help='仅 full：额外纳入的 pubspec.lock（可重复；相对路径相对当前工作目录）')
    parser.add_argument('--extra-cargo-lockfile', action='append', default=[], type=Path, metavar='PATH', help='仅 full：额外纳入的 Cargo.lock（可重复；相对路径相对当前工作目录）')
    parser.add_argument('--no-ffmpeg-exec', action='store_true', help='跳过实际执行 ffmpeg.exe/ffprobe.exe -version（仅用于不能执行二进制的环境；Windows 默认执行并将结果计入 strict）')
    parser.add_argument('--timestamp', default=None, help='可选：写入 SBOM metadata.timestamp 的带时区 ISO-8601 时间；默认不写入以保证确定性')
    parser.add_argument('--strict', action='store_true', help='门禁：LICENSE 校验失败、存在 UNRESOLVED、检出 GPL 类表达式/原始文本白名单外命中、FFmpeg 状态非 ok、发布依赖图缺失/与锁文件不一致、release 许可证原文包缺失/空包时以退出码 2 结束')
    parser.add_argument('--version', action='version', version=PROJECT_NAME + ' ' + GENERATOR_NAME + ' ' + GENERATOR_VERSION)
    return parser


def configure_stdio() -> None:
    for stream in (sys.stdout, sys.stderr):
        reconfigure = getattr(stream, 'reconfigure', None)
        if reconfigure is not None:
            try:
                reconfigure(encoding='utf-8', errors='replace')
            except Exception:
                pass


def resolve_user_path(value: Path) -> Path:
    path = value.expanduser()
    if not path.is_absolute():
        path = Path.cwd() / path
    return path.resolve()


def atomic_write_text(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temp_path = path.with_name(path.name + '.tmp-' + str(os.getpid()))
    try:
        with open(temp_path, 'w', encoding='utf-8', newline='\n') as handle:
            handle.write(text)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(temp_path, path)
    finally:
        if temp_path.exists():
            try:
                temp_path.unlink()
            except OSError:
                pass


def rewrite_links_for_nondefault_out(notices_text: str) -> str:
    replacements = (
        ('[sbom.cdx.json](sbom.cdx.json)', '`sbom.cdx.json`（与本文件同目录）'),
        ('[LICENSE](../../LICENSE)', '`LICENSE`（仓库根）'),
        ('[学习声明](legal/learning.md)', '`docs/release/legal/learning.md`'),
        ('[免责声明](legal/disclaimer.md)', '`docs/release/legal/disclaimer.md`'),
        ('[隐私说明](legal/privacy.md)', '`docs/release/legal/privacy.md`'),
        ('[开源许可与第三方声明](legal/licenses.md)', '`docs/release/legal/licenses.md`'),
    )
    rewritten = notices_text
    for old, new in replacements:
        rewritten = rewritten.replace(old, new)
    return rewritten


def make_bundle_summary(plan: LicenseBundlePlan) -> dict[str, Any]:
    summary: dict[str, Any] = dict(plan.totals)
    summary['fallbackComponentNames'] = sorted(
        str(entry['name']) + '@' + str(entry['version']) for entry in plan.entries if entry.get('fallback')
    )
    summary['missingComponentNames'] = sorted(
        str(entry['name']) + '@' + str(entry['version']) for entry in plan.entries if entry.get('missing')
    )
    summary['nestedFileNames'] = sorted(
        str(item['path']) for entry in plan.entries for item in entry.get('files', []) if item.get('nested')
    )
    summary['includesFfmpeg'] = any(entry.get('ecosystem') == 'ffmpeg' for entry in plan.entries)
    return summary


def write_license_texts(out_dir: Path, plan: LicenseBundlePlan, manifest: dict[str, Any]) -> tuple[str, str]:
    out_dir.mkdir(parents=True, exist_ok=True)
    target = out_dir / LICENSE_TEXTS_DIRNAME
    temp = out_dir / ('.' + LICENSE_TEXTS_DIRNAME + '.tmp-' + str(os.getpid()))
    backup = out_dir / ('.' + LICENSE_TEXTS_DIRNAME + '.bak-' + str(os.getpid()))
    for path in (temp, backup):
        if path.exists():
            shutil.rmtree(path)
    manifest_text = json.dumps(manifest, ensure_ascii=False, indent=2, sort_keys=True) + '\n'
    temp.mkdir(parents=True)
    try:
        for rel_path in sorted(plan.writes):
            source = plan.writes[rel_path]
            destination = temp / Path(rel_path)
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.write_bytes(source.read_bytes())
        manifest_path = temp / LICENSE_MANIFEST_NAME
        with open(manifest_path, 'w', encoding='utf-8', newline='\n') as handle:
            handle.write(manifest_text)
            handle.flush()
            os.fsync(handle.fileno())
        if target.exists():
            os.replace(str(target), str(backup))
        try:
            os.replace(str(temp), str(target))
        except Exception:
            if backup.exists() and not target.exists():
                os.replace(str(backup), str(target))
            raise
        if backup.exists():
            shutil.rmtree(backup)
    finally:
        if temp.exists():
            shutil.rmtree(temp, ignore_errors=True)
        if backup.exists():
            if not target.exists():
                try:
                    os.replace(str(backup), str(target))
                except OSError:
                    pass
            else:
                shutil.rmtree(backup, ignore_errors=True)
    return manifest_text, sha256_file(target / LICENSE_MANIFEST_NAME)



def main(argv: Optional[list[str]] = None) -> int:
    configure_stdio()
    parser = build_arg_parser()
    args = parser.parse_args(argv)
    if args.timestamp:
        try:
            parsed_ts = datetime.datetime.fromisoformat(args.timestamp.replace('Z', '+00:00'))
            if parsed_ts.tzinfo is None:
                raise ValueError('timezone required')
        except Exception:
            parser.error('--timestamp 需为带时区的合法 ISO-8601 时间（例如 2026-12-28T00:00:00Z）；默认不写入以保持确定性')
    project_root = args.project_root.expanduser().resolve()
    if not (project_root / 'apps' / 'pc').is_dir() or not (project_root / 'packages').is_dir():
        print('[ERROR] --project-root 不像 personal-music 仓库根：' + str(project_root), file=sys.stderr)
        return 1
    release = args.scope == 'release'
    default_out_dir = (project_root / 'docs' / 'release').resolve()
    out_dir = (resolve_user_path(args.out_dir) if args.out_dir else default_out_dir).resolve()
    if not release:
        if args.cargo_manifest is not None or args.dart_deps_json is not None or args.cargo_metadata_json is not None or args.flutter_exe is not None or args.cargo_exe is not None:
            print('[ERROR] --cargo-manifest/--dart-deps-json/--cargo-metadata-json/--flutter-exe/--cargo-exe 仅用于 --scope release。', file=sys.stderr)
            return 1
        if out_dir.is_relative_to(default_out_dir):
            print('[ERROR] --scope full 是全量 lockfile 审计口径（含 dev/test/build 依赖，非发布口径），不得写入 docs/release 或其任何子目录（解析后的输出路径：' + str(out_dir) + '）；请显式指定 --out-dir <独立目录>（例如 docs/release-full-audit）。', file=sys.stderr)
            return 1
    else:
        if args.extra_dart_lockfile or args.extra_cargo_lockfile or args.include_build_tools:
            print('[ERROR] --extra-dart-lockfile/--extra-cargo-lockfile/--include-build-tools 仅用于 --scope full；release 口径由依赖图决定，不能被额外锁文件改变。', file=sys.stderr)
            return 1
    pub_cache = resolve_user_path(args.pub_cache) if args.pub_cache else resolve_default_pub_cache()
    cargo_registry = resolve_user_path(args.cargo_registry) if args.cargo_registry else resolve_default_cargo_registry()
    flutter_root = resolve_flutter_root(args.flutter_root)
    flutter_version = read_flutter_version(flutter_root)
    ffmpeg_dir = resolve_user_path(args.ffmpeg_compliance_dir) if args.ffmpeg_compliance_dir else DEFAULT_FFMPEG_COMPLIANCE_DIR
    ffmpeg_metadata = resolve_user_path(args.ffmpeg_metadata) if args.ffmpeg_metadata else None
    discovered_dart_locks, skipped_dart = discover_lockfiles(project_root, 'pubspec.lock', args.include_build_tools if not release else False)
    discovered_cargo_locks, skipped_cargo = discover_lockfiles(project_root, 'Cargo.lock', args.include_build_tools if not release else False)
    unlocked_manifests = find_unlocked_pubspec_manifests(project_root, args.include_build_tools if not release else False)
    repo_license = check_repo_license(project_root)
    readme_check = check_readme_consistency(project_root)
    scope_info: dict[str, Any] = {'mode': args.scope}
    bundle_plan: Optional[LicenseBundlePlan] = None
    bundle_summary: Optional[dict[str, Any]] = None
    try:
        if release:
            app_dir = (project_root / DEFAULT_RELEASE_DART_DIR).resolve()
            cargo_manifest = resolve_project_relative(args.cargo_manifest, project_root, DEFAULT_RELEASE_CARGO_MANIFEST)
            dart_graph = load_dart_release_graph(args, project_root, app_dir, flutter_root, pub_cache)
            cargo_graph = load_cargo_release_graph(args, project_root, cargo_manifest, cargo_registry)
            dart_all, dart_stats = build_dart_components(project_root, [dart_graph.lockfile], pub_cache, flutter_root, flutter_version, repo_license)
            cargo_all, cargo_stats = build_rust_components(project_root, [cargo_graph.lockfile], cargo_registry, repo_license)
            dart_components, rust_components = select_release_components(dart_all, cargo_all, dart_graph, cargo_graph)
            components = dart_components + rust_components
            dart_locks = [dart_graph.lockfile]
            cargo_locks = [cargo_graph.lockfile]
            skipped_dart_used: list[str] = []
            skipped_cargo_used: list[str] = []
            unlocked_used: list[str] = []
            dev_marked = sorted({
                component.name for component in dart_components
                if any(dep in ('dev', 'direct dev') for deps in component.lockfile_deps.values() for dep in deps)
            })
            scope_info.update({
                'mode': 'release',
                'dart_app_dir': display_project_path(app_dir, project_root),
                'dart_lockfile': display_project_path(dart_graph.lockfile, project_root),
                'dart_root_name': dart_graph.root_name,
                'dart_root_version': dart_graph.root_version,
                'dart_graph_method': dart_graph.source_method,
                'dart_graph_sha256': dart_graph.graph_sha256,
                'dart_candidates': dart_graph.candidates,
                'dart_reachable': len(dart_graph.reachable),
                'dart_excluded_count': len(dart_graph.excluded),
                'dart_excluded': list(dart_graph.excluded),
                'dart_lock_total': dart_graph.lock_total,
                'cargo_manifest': display_project_path(cargo_graph.manifest, project_root),
                'cargo_lockfile': display_project_path(cargo_graph.lockfile, project_root),
                'cargo_root_name': cargo_graph.root_name,
                'cargo_root_version': cargo_graph.root_version,
                'cargo_graph_method': cargo_graph.source_method,
                'cargo_graph_sha256': cargo_graph.graph_sha256,
                'cargo_candidates': cargo_graph.candidates,
                'cargo_reachable': len(cargo_graph.reachable),
                'cargo_excluded_count': len(cargo_graph.excluded),
                'cargo_excluded': list(cargo_graph.excluded),
                'cargo_lock_total': cargo_graph.lock_total,
                'cargo_lock_not_in_graph': cargo_graph.lock_not_in_graph,
                'full_audit_dart_locks': len(discovered_dart_locks),
                'full_audit_cargo_locks': len(discovered_cargo_locks),
                'dart_runtime_dev_marked': dev_marked,
            })
        else:
            extra_dart: set[Path] = set()
            for value in args.extra_dart_lockfile:
                path = resolve_user_path(value)
                if not path.is_file():
                    print('[ERROR] --extra-dart-lockfile 不存在：' + str(path), file=sys.stderr)
                    return 1
                extra_dart.add(path)
            extra_cargo: set[Path] = set()
            for value in args.extra_cargo_lockfile:
                path = resolve_user_path(value)
                if not path.is_file():
                    print('[ERROR] --extra-cargo-lockfile 不存在：' + str(path), file=sys.stderr)
                    return 1
                extra_cargo.add(path)
            dart_locks = sorted(set(discovered_dart_locks) | extra_dart, key=lambda p: p.as_posix())
            cargo_locks = sorted(set(discovered_cargo_locks) | extra_cargo, key=lambda p: p.as_posix())
            skipped_dart_used = [item for item in skipped_dart if (project_root / item).resolve() not in extra_dart]
            skipped_cargo_used = [item for item in skipped_cargo if (project_root / item).resolve() not in extra_cargo]
            unlocked_used = unlocked_manifests
            dart_components, dart_stats = build_dart_components(project_root, dart_locks, pub_cache, flutter_root, flutter_version, repo_license)
            rust_components, cargo_stats = build_rust_components(project_root, cargo_locks, cargo_registry, repo_license)
            components = dart_components + rust_components
        ffmpeg = collect_ffmpeg(ffmpeg_dir, ffmpeg_metadata, run_binary=not args.no_ffmpeg_exec)
        if release:
            assign_bom_refs(components)
            bundle_scan_warnings = populate_bundle_files(components, project_root, pub_cache, cargo_registry, flutter_root)
            bundle_plan = plan_license_bundle(components, ffmpeg, scope_info)
            bundle_plan.warnings.extend(bundle_scan_warnings)
            bundle_summary = make_bundle_summary(bundle_plan)
            scope_info['license_bundle'] = bundle_summary
    except ComplianceError as exc:
        print('[ERROR] ' + str(exc), file=sys.stderr)
        return 1
    groups = component_groups(components)
    gpl_hits, mpl_hits = scan_copyleft(components)
    raw_hits = scan_raw_copyleft(components)
    raw_mentions = scan_raw_copyleft_mentions(components)
    notices_text = build_notices(
        components, dart_stats, cargo_stats, skipped_dart_used, skipped_cargo_used, unlocked_used,
        repo_license, readme_check, ffmpeg, args.include_build_tools, raw_hits, raw_mentions,
        scope_info=scope_info, bundle_summary=bundle_summary,
    )
    if out_dir != default_out_dir:
        notices_text = rewrite_links_for_nondefault_out(notices_text)
    sbom = build_sbom(
        project_root, components, dart_stats, cargo_stats, repo_license, readme_check,
        ffmpeg, gpl_hits, mpl_hits, raw_hits, raw_mentions, scope_info=scope_info, timestamp=args.timestamp,
    )
    sbom_text = json.dumps(sbom, ensure_ascii=False, indent=2) + '\n'
    expect_ffmpeg_component = ffmpeg_sbom_component(ffmpeg) is not None
    license_manifest: Optional[dict[str, Any]] = None
    if release and bundle_plan is not None:
        license_manifest = finalize_license_manifest(bundle_plan, sbom, scope_info)
    errors = validate_generated_outputs(notices_text, sbom_text, components, expect_ffmpeg_component, scope_info, bundle_plan)
    if errors:
        print('[ERROR] 生成结果自检失败，未写入文件：', file=sys.stderr)
        for error in errors:
            print('  - ' + error, file=sys.stderr)
        return 1
    notices_path = out_dir / 'THIRD_PARTY_NOTICES.md'
    sbom_path = out_dir / 'sbom.cdx.json'
    license_manifest_path = out_dir / LICENSE_TEXTS_DIRNAME / LICENSE_MANIFEST_NAME
    manifest_sha256 = ''
    manifest_bytes = 0
    if release and bundle_plan is not None and license_manifest is not None:
        license_manifest_text, manifest_sha256 = write_license_texts(out_dir, bundle_plan, license_manifest)
        manifest_bytes = len(license_manifest_text.encode('utf-8'))
    atomic_write_text(notices_path, notices_text)
    atomic_write_text(sbom_path, sbom_text)
    notices_bytes = len(notices_text.encode('utf-8'))
    sbom_bytes = len(sbom_text.encode('utf-8'))
    third_party = len(groups['third_party'])
    first_party = len(groups['first_party'])
    print('personal-music release compliance generator ' + GENERATOR_VERSION)
    print('scope: ' + args.scope + ' (' + (RELEASE_SCOPE_LABEL if release else FULL_SCOPE_LABEL) + ')')
    print('project root: ' + str(project_root))
    if release:
        print('Dart release graph: root=' + str(scope_info['dart_root_name']) + '@' + str(scope_info['dart_root_version']) + '; lockfile=' + str(scope_info['dart_lockfile']) + '; candidates=' + str(scope_info['dart_candidates']) + '; reachable=' + str(scope_info['dart_reachable']) + '; excluded=' + str(scope_info['dart_excluded_count']) + '; graphSha256=' + str(scope_info['dart_graph_sha256']))
        print('Rust release graph: root=' + str(scope_info['cargo_root_name']) + '@' + str(scope_info['cargo_root_version']) + '; manifest=' + str(scope_info['cargo_manifest']) + '; lockfile=' + str(scope_info['cargo_lockfile']) + '; candidates=' + str(scope_info['cargo_candidates']) + '; reachable=' + str(scope_info['cargo_reachable']) + '; excluded=' + str(scope_info['cargo_excluded_count']) + '; lockEntries=' + str(scope_info['cargo_lock_total']) + '; lockEntriesNotInPlatformGraph=' + str(scope_info['cargo_lock_not_in_graph']) + '; graphSha256=' + str(scope_info['cargo_graph_sha256']))
        print('Dart excluded (' + str(scope_info['dart_excluded_count']) + '): ' + (', '.join(scope_info['dart_excluded']) or 'none'))
        print('Rust excluded in graph (' + str(scope_info['cargo_excluded_count']) + '): ' + (', '.join(scope_info['cargo_excluded']) or 'none'))
    print('Dart lockfiles (' + str(len(dart_locks)) + '): ' + ', '.join(display_project_path(path, project_root) for path in dart_locks))
    print('  entries=' + str(sum_stat(dart_stats, 'total')) + '; ' + ('selected' if release else 'unique') + '=' + str(len(dart_components)) + ' (hosted=' + str(len(groups['dart_hosted'])) + ', sdk=' + str(len(groups['dart_sdk'])) + ', path=' + str(len(groups['dart_path'])) + ', other=' + str(len(groups['dart_other'])) + ')')
    print('Cargo lockfiles (' + str(len(cargo_locks)) + '): ' + ', '.join(display_project_path(path, project_root) for path in cargo_locks))
    print('  entries=' + str(sum_stat(cargo_stats, 'total')) + '; ' + ('selected' if release else 'unique') + '=' + str(len(rust_components)) + ' (registry=' + str(len(groups['rust_registry'])) + ', local=' + str(len(groups['rust_local'])) + ', other=' + str(len(groups['rust_other'])) + ')')
    print('components total=' + str(len(components)) + '; third-party=' + str(third_party) + '; first-party=' + str(first_party) + '; ffmpeg=' + str(1 if expect_ffmpeg_component else 0) + '; sbom components=' + str(len(sbom['components'])))
    print('UNRESOLVED (' + str(len(groups['unresolved'])) + '): ' + (', '.join(c.name + '@' + c.version for c in groups['unresolved']) or 'none'))
    print('GPL-like license scan: ' + ('none' if not gpl_hits else ', '.join(c.name + '@' + c.version for c in gpl_hits)))
    print('MPL-like license scan: ' + ('none' if not mpl_hits else ', '.join(c.name + '@' + c.version for c in mpl_hits)))
    print('GPL raw-text scan: ' + ('none (MPL secondary-license mentions whitelisted)' if not raw_hits else ', '.join(c.name + '@' + c.version + '/' + info.name for c, info, _ in raw_hits)))
    print('GPL raw-text non-blocking mentions: ' + ('none' if not raw_mentions else ', '.join(c.name + '@' + c.version + '/' + info.name for c, info, _ in raw_mentions)))
    print('LICENSE check: ' + ('PASS' if repo_license['pass'] else 'FAIL: ' + '；'.join(repo_license['problems'])))
    print('README check: ' + ('PASS' if readme_check['pass'] else 'WARN (non-gating): ' + '；'.join(readme_check['issues'])))
    print('FFmpeg: ' + ffmpeg['status'] + ' — ' + ffmpeg['status_label'] + ' (metadata: ' + (ffmpeg['metadata_path'] or 'not found') + '; manifest sha256=' + (ffmpeg.get('manifest_sha256') or 'n/a') + ')')
    print('flutter root: ' + (str(flutter_root) if flutter_root else 'not found') + '; version=' + (flutter_version or 'unknown'))
    print('pub cache: ' + str(pub_cache))
    print('cargo registry: ' + str(cargo_registry))
    print('wrote ' + display_project_path(notices_path, project_root) + ' (' + str(notices_bytes) + ' bytes, sha256 ' + sha256_file(notices_path) + ')')
    print('wrote ' + display_project_path(sbom_path, project_root) + ' (' + str(sbom_bytes) + ' bytes, sha256 ' + sha256_file(sbom_path) + ')')
    if release and bundle_plan is not None:
        print('license-texts: components=' + str(bundle_plan.totals['components']) + '; files=' + str(bundle_plan.totals['files']) + '; bytes=' + str(bundle_plan.totals['bytes']) + '; nestedFiles=' + str(bundle_plan.totals.get('nestedFiles', 0)) + '; nestedComponents=' + str(bundle_plan.totals.get('nestedComponents', 0)) + '; fallbackComponents=' + str(bundle_plan.totals['fallbackComponents']) + '; missingComponents=' + str(bundle_plan.totals['missingComponents']))
        print('wrote ' + display_project_path(license_manifest_path, project_root) + ' (' + str(manifest_bytes) + ' bytes, sha256 ' + manifest_sha256 + ')')
        for warning in bundle_plan.warnings:
            print('license-texts warning: ' + warning, file=sys.stderr)
        for error in bundle_plan.errors:
            print('license-texts error: ' + error, file=sys.stderr)
    print('SBOM: CycloneDX 1.5, components=' + str(len(sbom['components'])) + ' (' + ('release' if release else 'lockfile') + '=' + str(len(components)) + ', ffmpeg=' + str(1 if expect_ffmpeg_component else 0) + '), serialNumber=' + str(sbom['serialNumber']))
    gate_failures: list[str] = []
    if not repo_license['pass']:
        gate_failures.append('LICENSE check failed')
    if groups['unresolved']:
        gate_failures.append('UNRESOLVED components: ' + str(len(groups['unresolved'])))
    if gpl_hits:
        gate_failures.append('GPL-like licenses: ' + ', '.join(c.name + '@' + c.version for c in gpl_hits))
    if raw_hits:
        gate_failures.append('GPL raw-text hits: ' + ', '.join(c.name + '@' + c.version + '/' + info.name for c, info, _ in raw_hits))
    if ffmpeg['status'] != 'ok':
        gate_failures.append('FFmpeg status: ' + ffmpeg['status'])
    if release and bundle_plan is not None and bundle_plan.errors:
        gate_failures.append('license-texts: ' + str(len(bundle_plan.errors)) + ' issue(s): ' + ' | '.join(bundle_plan.errors[:6]))
    if args.strict and gate_failures:
        print('STRICT GATE: FAIL — ' + '; '.join(gate_failures), file=sys.stderr)
        print('输出已写入供审阅，但不得据此发布。', file=sys.stderr)
        return 2
    print('STRICT GATE: ' + ('PASS' if not gate_failures else 'NOT REQUESTED — ' + '; '.join(gate_failures)))
    return 0


if __name__ == '__main__':
    sys.exit(main())
