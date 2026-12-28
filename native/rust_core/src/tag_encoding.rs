//! Tag encoding gate for S4-03 tag writeback (design §4.3).
//!
//! The gate scans the *raw* primary-tag region of a file and validates every
//! text-bearing item with a strict decoder. It never rewrites or "fixes" tags:
//! any condition that cannot be verified is treated as read-only by
//! [`crate::tag_write`] (fail-closed).
//!
//! Supported containers:
//! - MP3: leading ID3v2.2/2.3/2.4 tag, trailing ID3v1 (suspicion source only)
//!   and trailing APEv2 tag (secondary tag; its UTF-8 text items are checked).
//! - WAV: ID3v2 tag stored in a RIFF `id3 ` / `ID3 ` chunk.
//! - FLAC: Vorbis comment metadata block (block type 4).
//! - Opus (and Ogg Vorbis): the comment header packet (`OpusTags` / `vorbis`).
//! - APE: APEv2 text items (UTF-8).
//!
//! ID3v2 text frames are decoded according to the declared encoding byte
//! (`0` ISO-8859-1, `1` UTF-16 with BOM, `2` UTF-16BE, `3` UTF-8; encodings 2/3
//! are only valid in ID3v2.4). Decoding is strict and round-trip verified:
//! invalid UTF-8/UTF-16 yields [`EncodingStatus::InvalidUtf8`], a text frame
//! declared ISO-8859-1 whose bytes strictly decode as Windows code page 936
//! (GBK, falling back to 54936/GB18030) and contain CJK characters yields
//! [`EncodingStatus::SuspectedGbk`]. Tag-level flags that make raw frame
//! walking unsafe (unsynchronisation, extended header, compression,
//! experimental flag), frame-level format flags (compression, encryption,
//! grouping, frame unsynchronisation, data-length indicator), unknown
//! non-text frame IDs, malformed/truncated frames, or resource limits yield
//! [`EncodingStatus::Unverified`]. A container whose structure cannot be
//! interpreted yields [`EncodingStatus::Unknown`].
//!
//! `status` maps to the writeback reason codes as follows:
//! - `clean` -> no encoding reason
//! - `suspected_gbk` -> `ENCODING_SUSPECTED`
//! - `invalid_utf8` / `unknown` / `unverified` -> `ENCODING_UNVERIFIED`
//!
//! Platform support: strict GBK/GB18030 decoding uses the Windows code-page
//! APIs (`MultiByteToWideChar` / `WideCharToMultiByte`, feature
//! `Win32_Globalization`). On non-Windows targets the crate still compiles, but
//! any ISO-8859-1 text frame containing non-ASCII bytes cannot be checked for
//! GBK and is reported as `unverified` (read-only). ID3v1 non-ASCII fields are
//! likewise `unverified` on non-Windows. UTF-8/UTF-16 validation is portable.
//!
//! Resource limits: at most 32 MiB per tag, 16 MiB for an APE/FLAC metadata
//! block, 4096 ID3v2 frames, 256 Ogg pages and 2 MiB for a comment packet;
//! exceeding a limit yields `unverified`/`unknown` instead of allocating or
//! scanning unbounded data. Scanning stops early once a tag-level flag makes
//! the frame walk unsafe. Errors never include paths or tag text.

use std::fs::File;
use std::io::{self, Read, Seek, SeekFrom};
use std::path::Path;

/// Reason code mapped from [`EncodingStatus::SuspectedGbk`].
pub const REASON_ENCODING_SUSPECTED: &str = "ENCODING_SUSPECTED";
/// Reason code mapped from every other non-clean status.
pub const REASON_ENCODING_UNVERIFIED: &str = "ENCODING_UNVERIFIED";

const MAX_ID3V2_BYTES: usize = 32 * 1024 * 1024;
const MAX_APE_TAG_BYTES: usize = 16 * 1024 * 1024;
const MAX_VORBIS_COMMENT_BYTES: usize = 16 * 1024 * 1024;
const MAX_ID3V2_FRAMES: usize = 4096;
const MAX_OGG_PAGES: usize = 256;
const MAX_COMMENT_PACKET_BYTES: usize = 2 * 1024 * 1024;

/// Encoding gate verdict. The string form is stable for FRB/Dart mapping.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum EncodingStatus {
    /// All scanned text frames/items decode strictly and are unambiguously
    /// representable in the target tag encoding.
    Clean,
    /// A frame declared ISO-8859-1 looks like GBK/GB18030 text (strict decode
    /// produces CJK). The whole track must be treated as read-only.
    SuspectedGbk,
    /// A frame failed strict decoding according to its declared encoding
    /// (invalid UTF-8, invalid UTF-16, or invalid declared encoding). Also
    /// used for invalid UTF-8 Vorbis comments and APE text items.
    InvalidUtf8,
    /// The container/tag layout could not be interpreted at all.
    Unknown,
    /// The tag uses a feature or exceeds a limit that makes the encoding
    /// check impossible without losing information (flags, compression,
    /// encryption, unknown frame IDs, non-Windows GBK check, ...).
    Unverified,
}

impl EncodingStatus {
    /// Stable wire/display code.
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Clean => "clean",
            Self::SuspectedGbk => "suspected_gbk",
            Self::InvalidUtf8 => "invalid_utf8",
            Self::Unknown => "unknown",
            Self::Unverified => "unverified",
        }
    }

    /// True only for [`EncodingStatus::Clean`].
    pub const fn is_clean(self) -> bool {
        matches!(self, Self::Clean)
    }
}

impl std::fmt::Display for EncodingStatus {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        formatter.write_str(self.as_str())
    }
}

/// Result of the raw-tag encoding gate.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct EncodingReport {
    /// Overall verdict (see [`EncodingStatus`]).
    pub status: EncodingStatus,
    /// Number of text-bearing frames/items that contributed a suspicious or
    /// invalid encoding finding. Structural/unverified findings caused by tag
    /// or frame flags may leave this at `0`.
    pub suspicious_frames: u32,
}

impl EncodingReport {
    /// A clean report (no tags or all text verified).
    pub const fn clean() -> Self {
        Self {
            status: EncodingStatus::Clean,
            suspicious_frames: 0,
        }
    }

    /// True only when `status == clean`.
    pub const fn is_clean(&self) -> bool {
        self.status.is_clean()
    }

    /// Writeback reason code for a non-clean report: `ENCODING_SUSPECTED` for
    /// GBK-looking text, `ENCODING_UNVERIFIED` for everything else. `None`
    /// when clean.
    pub fn reason_code(&self) -> Option<&'static str> {
        if self.is_clean() {
            None
        } else if self.status == EncodingStatus::SuspectedGbk {
            Some(REASON_ENCODING_SUSPECTED)
        } else {
            Some(REASON_ENCODING_UNVERIFIED)
        }
    }
}

impl Default for EncodingReport {
    fn default() -> Self {
        Self::clean()
    }
}

/// Scans the raw tag region of `path` and returns the encoding verdict.
///
/// This function never panics and never includes paths or tag text in a
/// result. A missing/unreadable file, or a file whose container cannot be
/// interpreted, yields [`EncodingStatus::Unknown`]; mid-scan I/O failures
/// yield [`EncodingStatus::Unverified`].
pub fn check_file_encoding(path: &Path) -> EncodingReport {
    let mut acc = Accum::default();
    let Ok(mut file) = File::open(path) else {
        return EncodingReport {
            status: EncodingStatus::Unknown,
            suspicious_frames: 0,
        };
    };
    let Ok(len) = file.metadata().map(|meta| meta.len()) else {
        return EncodingReport {
            status: EncodingStatus::Unknown,
            suspicious_frames: 0,
        };
    };
    if check_stream(&mut file, path, len, &mut acc).is_err() {
        acc.unverified();
    }
    acc.finish()
}

#[derive(Default)]
struct Accum {
    suspected: bool,
    invalid: bool,
    unverified: bool,
    unknown: bool,
    suspicious_frames: u32,
}

impl Accum {
    fn suspect(&mut self) {
        self.suspected = true;
        self.suspicious_frames = self.suspicious_frames.saturating_add(1);
    }

    fn invalid(&mut self) {
        self.invalid = true;
        self.suspicious_frames = self.suspicious_frames.saturating_add(1);
    }

    fn unverified(&mut self) {
        self.unverified = true;
    }

    fn unknown(&mut self) {
        self.unknown = true;
    }

    fn finish(self) -> EncodingReport {
        let status = if self.suspected {
            EncodingStatus::SuspectedGbk
        } else if self.invalid {
            EncodingStatus::InvalidUtf8
        } else if self.unverified {
            EncodingStatus::Unverified
        } else if self.unknown {
            EncodingStatus::Unknown
        } else {
            EncodingStatus::Clean
        };
        EncodingReport {
            status,
            suspicious_frames: self.suspicious_frames,
        }
    }
}

enum Sniffed {
    Mp3,
    Wav,
    Flac { offset: u64 },
    Ape,
    Ogg,
    Other,
}

fn read_at(file: &mut File, offset: u64, len: usize) -> io::Result<Vec<u8>> {
    file.seek(SeekFrom::Start(offset))?;
    let mut buffer = vec![0u8; len];
    file.read_exact(&mut buffer)?;
    Ok(buffer)
}

fn read_at_most(file: &mut File, offset: u64, len: usize) -> io::Result<Vec<u8>> {
    if len == 0 {
        return Ok(Vec::new());
    }
    file.seek(SeekFrom::Start(offset))?;
    let mut buffer = vec![0u8; len];
    let mut filled = 0usize;
    while filled < len {
        match file.read(&mut buffer[filled..]) {
            Ok(0) => break,
            Ok(count) => filled += count,
            Err(error) if error.kind() == io::ErrorKind::Interrupted => continue,
            Err(error) => return Err(error),
        }
    }
    buffer.truncate(filled);
    Ok(buffer)
}

fn u32_le(bytes: &[u8], offset: usize) -> Option<u32> {
    let slice = bytes.get(offset..offset + 4)?;
    Some(u32::from_le_bytes([slice[0], slice[1], slice[2], slice[3]]))
}

fn parse_syncsafe(bytes: &[u8]) -> Option<usize> {
    if bytes.len() != 4 || bytes.iter().any(|byte| byte & 0x80 != 0) {
        return None;
    }
    Some(
        ((bytes[0] as usize) << 21)
            | ((bytes[1] as usize) << 14)
            | ((bytes[2] as usize) << 7)
            | (bytes[3] as usize),
    )
}

fn sniff(file: &mut File, len: u64) -> io::Result<Sniffed> {
    if len < 4 {
        return Ok(Sniffed::Other);
    }
    let head = read_at_most(file, 0, 12)?;
    if head.len() >= 12 && &head[0..4] == b"RIFF" && &head[8..12] == b"WAVE" {
        return Ok(Sniffed::Wav);
    }
    match &head[0..4] {
        b"fLaC" => return Ok(Sniffed::Flac { offset: 0 }),
        b"OggS" => return Ok(Sniffed::Ogg),
        b"MAC " => return Ok(Sniffed::Ape),
        _ => {}
    }
    if head.len() >= 3 && &head[0..3] == b"ID3" {
        if head.len() >= 10 && (2..=4).contains(&head[3]) {
            if let Some(size) = parse_syncsafe(&head[6..10]) {
                if let Some(tag_len) = size.checked_add(10) {
                    let footer = head[3] == 4 && head[5] & 0x10 != 0;
                    let next = tag_len as u64 + u64::from(footer) * 10;
                    if next + 4 <= len {
                        let magic = read_at(file, next, 4)?;
                        if magic == b"fLaC" {
                            return Ok(Sniffed::Flac { offset: next });
                        }
                    }
                }
            }
        }
        return Ok(Sniffed::Mp3);
    }
    if head.len() >= 2 && head[0] == 0xFF && (head[1] & 0xE0) == 0xE0 {
        return Ok(Sniffed::Mp3);
    }
    Ok(Sniffed::Other)
}

fn check_stream(file: &mut File, path: &Path, len: u64, acc: &mut Accum) -> io::Result<()> {
    match sniff(file, len)? {
        Sniffed::Mp3 => scan_mp3(file, len, acc),
        Sniffed::Wav => scan_wav(file, len, acc),
        Sniffed::Flac { offset } => scan_flac(file, len, offset, acc),
        Sniffed::Ape => {
            if let Some(footer) = find_ape_footer(file, len)? {
                scan_ape_at(file, footer, acc)?;
            }
            scan_id3v1_if_present(file, len, acc)
        }
        Sniffed::Ogg => scan_ogg(file, path, len, acc),
        Sniffed::Other => {
            acc.unknown();
            Ok(())
        }
    }
}

fn scan_mp3(file: &mut File, len: u64, acc: &mut Accum) -> io::Result<()> {
    if len >= 10 {
        let header = read_at(file, 0, 10)?;
        if &header[0..3] == b"ID3" {
            let Some(size) = parse_syncsafe(&header[6..10]) else {
                acc.unverified();
                scan_trailing_mp3_tags(file, len, acc)?;
                return Ok(());
            };
            let Some(total) = size.checked_add(10) else {
                acc.unverified();
                scan_trailing_mp3_tags(file, len, acc)?;
                return Ok(());
            };
            if total > MAX_ID3V2_BYTES {
                acc.unverified();
                scan_trailing_mp3_tags(file, len, acc)?;
                return Ok(());
            }
            if total as u64 > len {
                acc.unverified();
                scan_trailing_mp3_tags(file, len, acc)?;
                return Ok(());
            }
            let bytes = read_at(file, 0, total)?;
            scan_id3v2_bytes(&bytes, acc);
        }
    }
    scan_trailing_mp3_tags(file, len, acc)
}

fn scan_trailing_mp3_tags(file: &mut File, len: u64, acc: &mut Accum) -> io::Result<()> {
    if let Some(footer) = find_ape_footer(file, len)? {
        scan_ape_at(file, footer, acc)?;
    }
    scan_id3v1_if_present(file, len, acc)
}

fn scan_wav(file: &mut File, len: u64, acc: &mut Accum) -> io::Result<()> {
    let mut pos: u64 = 12;
    while pos + 8 <= len {
        let header = read_at(file, pos, 8)?;
        let chunk_size = u32::from_le_bytes([header[4], header[5], header[6], header[7]]) as u64;
        let data_pos = pos + 8;
        let Some(end) = data_pos.checked_add(chunk_size) else {
            acc.unknown();
            return Ok(());
        };
        if end > len {
            acc.unknown();
            return Ok(());
        }
        if header[0..4].eq_ignore_ascii_case(b"id3 ") {
            if chunk_size as usize > MAX_ID3V2_BYTES {
                acc.unverified();
                return Ok(());
            }
            let data = read_at(file, data_pos, chunk_size as usize)?;
            scan_id3v2_bytes(&data, acc);
        }
        pos = end + (chunk_size & 1);
    }
    Ok(())
}

fn scan_flac(file: &mut File, len: u64, offset: u64, acc: &mut Accum) -> io::Result<()> {
    if offset + 4 > len {
        acc.unknown();
        return Ok(());
    }
    let magic = read_at(file, offset, 4)?;
    if magic != b"fLaC" {
        acc.unknown();
        return Ok(());
    }
    let mut pos = offset + 4;
    loop {
        if pos + 4 > len {
            acc.unknown();
            return Ok(());
        }
        let header = read_at(file, pos, 4)?;
        let last = header[0] & 0x80 != 0;
        let block_type = header[0] & 0x7F;
        let block_len = ((header[1] as u64) << 16) | ((header[2] as u64) << 8) | header[3] as u64;
        if block_type == 127 {
            acc.unknown();
            return Ok(());
        }
        let data_pos = pos + 4;
        let Some(end) = data_pos.checked_add(block_len) else {
            acc.unknown();
            return Ok(());
        };
        if end > len {
            acc.unknown();
            return Ok(());
        }
        if block_type == 4 {
            if block_len as usize > MAX_VORBIS_COMMENT_BYTES {
                acc.unverified();
                return Ok(());
            }
            let data = read_at(file, data_pos, block_len as usize)?;
            scan_vorbis_comment_payload(&data, acc, false);
        }
        if last {
            return Ok(());
        }
        pos = end;
    }
}

fn scan_ogg(file: &mut File, path: &Path, len: u64, acc: &mut Accum) -> io::Result<()> {
    if let Err(_reason) = crate::sidecar::validate_ogg_container(path) {
        acc.unknown();
        return Ok(());
    }
    let mut pos: u64 = 0;
    let mut pages = 0usize;
    let mut first_serial: Option<u32> = None;
    let mut packets: Vec<Vec<u8>> = Vec::new();
    let mut current: Vec<u8> = Vec::new();
    while pos + 27 <= len && packets.len() < 2 {
        pages += 1;
        if pages > MAX_OGG_PAGES {
            acc.unverified();
            return Ok(());
        }
        let header = read_at(file, pos, 27)?;
        if &header[0..4] != b"OggS" {
            acc.unknown();
            return Ok(());
        }
        let serial = u32::from_le_bytes([header[14], header[15], header[16], header[17]]);
        let segment_count = header[26] as usize;
        let table_pos = pos + 27;
        if table_pos + segment_count as u64 > len {
            acc.unknown();
            return Ok(());
        }
        let table = read_at(file, table_pos, segment_count)?;
        let body_len: usize = table.iter().map(|value| *value as usize).sum();
        let body_pos = table_pos + segment_count as u64;
        if body_pos + body_len as u64 > len {
            acc.unknown();
            return Ok(());
        }
        match first_serial {
            None => first_serial = Some(serial),
            Some(expected) if serial != expected => {
                pos = body_pos + body_len as u64;
                continue;
            }
            _ => {}
        }
        let body = read_at(file, body_pos, body_len)?;
        let mut offset = 0usize;
        for segment in table {
            let segment = segment as usize;
            let Some(end) = offset.checked_add(segment) else {
                acc.unverified();
                return Ok(());
            };
            if end > body.len() {
                acc.unknown();
                return Ok(());
            }
            if current.len() + segment > MAX_COMMENT_PACKET_BYTES {
                acc.unverified();
                return Ok(());
            }
            current.extend_from_slice(&body[offset..end]);
            offset = end;
            if segment < 255 {
                packets.push(std::mem::take(&mut current));
                if packets.len() >= 2 {
                    break;
                }
            }
        }
        pos = body_pos + body_len as u64;
    }
    if packets.len() < 2 {
        acc.unverified();
        return Ok(());
    }
    let first = &packets[0];
    let second = &packets[1];
    if first.starts_with(b"OpusHead") {
        if !second.starts_with(b"OpusTags") {
            acc.unknown();
            return Ok(());
        }
        scan_vorbis_comment_payload(&second[8..], acc, false);
    } else if first.starts_with(b"\x01vorbis") {
        if !second.starts_with(b"\x03vorbis") {
            acc.unknown();
            return Ok(());
        }
        scan_vorbis_comment_payload(&second[7..], acc, true);
    } else {
        acc.unknown();
    }
    Ok(())
}

fn scan_vorbis_comment_payload(data: &[u8], acc: &mut Accum, framing: bool) {
    let mut pos = 0usize;
    let Some(vendor_len) = u32_le(data, 0) else {
        acc.unverified();
        return;
    };
    pos += 4;
    let vendor_len = vendor_len as usize;
    let Some(vendor_end) = pos.checked_add(vendor_len) else {
        acc.unverified();
        return;
    };
    if vendor_end > data.len() {
        acc.unverified();
        return;
    }
    if std::str::from_utf8(&data[pos..vendor_end]).is_err() {
        acc.invalid();
    }
    pos = vendor_end;
    let Some(count) = u32_le(data, pos) else {
        acc.unverified();
        return;
    };
    pos += 4;
    let mut remaining = count;
    while remaining > 0 {
        remaining -= 1;
        let Some(comment_len) = u32_le(data, pos) else {
            acc.unverified();
            return;
        };
        pos += 4;
        let comment_len = comment_len as usize;
        let Some(comment_end) = pos.checked_add(comment_len) else {
            acc.unverified();
            return;
        };
        if comment_end > data.len() {
            acc.unverified();
            return;
        }
        let comment = &data[pos..comment_end];
        match std::str::from_utf8(comment) {
            Ok(text) => {
                let Some(eq) = text.find('=') else {
                    acc.unverified();
                    pos = comment_end;
                    continue;
                };
                let key = &text[..eq];
                if key.is_empty() || !key.bytes().all(|b| (0x20..=0x7E).contains(&b) && b != b'=') {
                    acc.unverified();
                }
            }
            Err(_) => acc.invalid(),
        }
        pos = comment_end;
    }
    if pos != data.len() {
        // OpusTags and FLAC vendor/comment blocks may be padded with trailing
        // NUL bytes; Ogg Vorbis uses a single 0x01 framing byte.
        if data[pos..].iter().all(|byte| *byte == 0) {
            return;
        }
        if framing && pos + 1 == data.len() && data[pos] == 0x01 {
            return;
        }
        acc.unverified();
    }
}

fn find_ape_footer(file: &mut File, len: u64) -> io::Result<Option<u64>> {
    if len < 32 {
        return Ok(None);
    }
    let mut candidates = vec![len - 32];
    if len >= 160 {
        candidates.push(len - 160);
    }
    for candidate in candidates {
        let header = read_at(file, candidate, 32)?;
        if &header[0..8] == b"APETAGEX" {
            let flags = u32_le(&header, 16).unwrap_or(0);
            if flags & (1 << 29) == 0 {
                return Ok(Some(candidate));
            }
        }
    }
    Ok(None)
}

fn scan_ape_at(file: &mut File, footer_pos: u64, acc: &mut Accum) -> io::Result<()> {
    let footer = read_at(file, footer_pos, 32)?;
    if &footer[0..8] != b"APETAGEX" {
        acc.unverified();
        return Ok(());
    }
    let version = u32_le(&footer, 8).unwrap_or(0);
    let size = u32_le(&footer, 12).unwrap_or(0);
    let item_count = u32_le(&footer, 16).unwrap_or(0);
    let flags = u32_le(&footer, 20).unwrap_or(0);
    if version != 1000 && version != 2000 {
        acc.unverified();
        return Ok(());
    }
    if size < 32 || size as usize > MAX_APE_TAG_BYTES || u64::from(size) > footer_pos + 32 {
        acc.unverified();
        return Ok(());
    }
    let start = footer_pos + 32 - u64::from(size);
    if version == 2000 && flags & (1 << 31) != 0 {
        if start < 32 {
            acc.unverified();
            return Ok(());
        }
        let header = read_at(file, start - 32, 32)?;
        let header_flags = u32_le(&header, 20).unwrap_or(0);
        if &header[0..8] != b"APETAGEX" || header_flags & (1 << 29) == 0 {
            acc.unverified();
            return Ok(());
        }
    }
    let data = read_at(file, start, size as usize)?;
    let items = &data[..size as usize - 32];
    scan_ape_items(items, item_count, acc);
    Ok(())
}

fn scan_ape_items(items: &[u8], item_count: u32, acc: &mut Accum) {
    let mut pos = 0usize;
    let mut remaining = item_count;
    while remaining > 0 {
        remaining -= 1;
        if pos + 8 > items.len() {
            acc.unverified();
            return;
        }
        let value_size = u32_le(items, pos).unwrap_or(0) as usize;
        let flags = u32_le(items, pos + 4).unwrap_or(0);
        pos += 8;
        let key_start = pos;
        while pos < items.len() && items[pos] != 0 {
            pos += 1;
        }
        if pos >= items.len() || pos == key_start || pos - key_start > 255 {
            acc.unverified();
            return;
        }
        let key = &items[key_start..pos];
        pos += 1;
        if !key.iter().all(|byte| (0x20..=0x7E).contains(byte)) {
            acc.unverified();
            return;
        }
        let Some(end) = pos.checked_add(value_size) else {
            acc.unverified();
            return;
        };
        if end > items.len() {
            acc.unverified();
            return;
        }
        let value = &items[pos..end];
        pos = end;
        // APEv2 item flags: bit 0 = read-only, bits 1-2 = item type
        // (0 text, 1 binary, 2 external locator, 3 reserved).
        match (flags >> 1) & 3 {
            0 | 2 => {
                if std::str::from_utf8(value).is_err() {
                    acc.invalid();
                }
            }
            1 => {}
            _ => {
                acc.unverified();
                return;
            }
        }
    }
    if items[pos..].iter().any(|byte| *byte != 0) {
        acc.unverified();
    }
}

fn scan_id3v1_if_present(file: &mut File, len: u64, acc: &mut Accum) -> io::Result<()> {
    if len < 128 {
        return Ok(());
    }
    let tail = read_at(file, len - 128, 128)?;
    if &tail[0..3] == b"TAG" {
        scan_id3v1_fields(&tail, acc);
    }
    Ok(())
}

fn scan_id3v1_fields(tag: &[u8], acc: &mut Accum) {
    let comment_len = if tag.len() >= 128 && tag[125] == 0 && tag[126] != 0 {
        28
    } else {
        30
    };
    let fields = [(3, 30), (33, 30), (63, 30), (97, comment_len)];
    for (start, length) in fields {
        let Some(mut field) = tag.get(start..start + length) else {
            acc.unverified();
            return;
        };
        while let Some((&0, rest)) = field.split_last() {
            field = rest;
        }
        while let Some((&b' ', rest)) = field.split_last() {
            field = rest;
        }
        if field.iter().any(|byte| *byte >= 0x80) {
            match gbk_suspicion(field) {
                GbkSuspicion::LooksGbk => acc.suspect(),
                GbkSuspicion::NotGbk => {}
                GbkSuspicion::Unavailable => acc.unverified(),
            }
        }
    }
}

fn valid_frame_id(bytes: &[u8]) -> bool {
    !bytes.is_empty()
        && bytes
            .iter()
            .all(|byte| byte.is_ascii_uppercase() || byte.is_ascii_digit())
}

fn scan_id3v2_bytes(bytes: &[u8], acc: &mut Accum) {
    if bytes.len() < 10 || &bytes[0..3] != b"ID3" {
        acc.unverified();
        return;
    }
    let major = bytes[3];
    let flags = bytes[5];
    if !(2..=4).contains(&major) {
        acc.unknown();
        return;
    }
    let Some(size) = parse_syncsafe(&bytes[6..10]) else {
        acc.unverified();
        return;
    };
    if size > MAX_ID3V2_BYTES {
        acc.unverified();
        return;
    }
    let Some(total) = size.checked_add(10) else {
        acc.unverified();
        return;
    };
    if bytes.len() < total {
        acc.unverified();
        return;
    }
    // Tag-level flags: unsynchronisation (0x80) always makes the raw frame walk
    // unsafe. v2.4 footer (0x10) is supported; every other flag (extended
    // header, v2.2 compression, experimental, reserved bits) is unverified.
    let allowed = if major == 4 { 0x10 } else { 0x00 };
    if flags & 0x80 != 0 || flags & !(0x80 | allowed) != 0 {
        acc.unverified();
        return;
    }
    let (header_len, id_len) = if major == 2 {
        (6usize, 3usize)
    } else {
        (10usize, 4usize)
    };
    let end = total;
    let mut pos = 10usize;
    let mut frame_count = 0usize;
    while pos < end {
        if end - pos < header_len {
            if bytes[pos..end].iter().all(|byte| *byte == 0) {
                break;
            }
            acc.unverified();
            break;
        }
        let id_bytes = &bytes[pos..pos + id_len];
        if id_bytes[0] == 0 {
            if bytes[pos..end].iter().all(|byte| *byte == 0) {
                break;
            }
            acc.unverified();
            break;
        }
        if !valid_frame_id(id_bytes) {
            acc.unverified();
            break;
        }
        let Ok(id) = std::str::from_utf8(id_bytes) else {
            acc.unverified();
            break;
        };
        let (frame_size, frame_flags) = if major == 2 {
            let value = ((bytes[pos + 3] as usize) << 16)
                | ((bytes[pos + 4] as usize) << 8)
                | bytes[pos + 5] as usize;
            (Some(value), 0u16)
        } else {
            let value = if major == 4 {
                parse_syncsafe(&bytes[pos + 4..pos + 8])
            } else {
                Some(u32::from_be_bytes([
                    bytes[pos + 4],
                    bytes[pos + 5],
                    bytes[pos + 6],
                    bytes[pos + 7],
                ]) as usize)
            };
            let flags = u16::from_be_bytes([bytes[pos + 8], bytes[pos + 9]]);
            (value, flags)
        };
        let Some(frame_size) = frame_size else {
            acc.unverified();
            break;
        };
        if major != 2 {
            let format_flags = (frame_flags & 0x00FF) as u8;
            let status_flags = (frame_flags >> 8) as u8;
            let (allowed_format, allowed_status) = if major == 3 {
                (0x00u8, 0xE0u8)
            } else {
                (0x00u8, 0x70u8)
            };
            if format_flags & !allowed_format != 0 || status_flags & !allowed_status != 0 {
                acc.unverified();
                break;
            }
        }
        frame_count += 1;
        if frame_count > MAX_ID3V2_FRAMES {
            acc.unverified();
            break;
        }
        let payload_start = pos + header_len;
        let Some(payload_end) = payload_start.checked_add(frame_size) else {
            acc.unverified();
            break;
        };
        if payload_end > end {
            acc.unverified();
            break;
        }
        scan_id3v2_frame(major, id, &bytes[payload_start..payload_end], acc);
        pos = payload_end;
    }
}

fn scan_id3v2_frame(major: u8, id: &str, payload: &[u8], acc: &mut Accum) {
    if id.starts_with('T') {
        check_text_frame(major, id, payload, acc);
        return;
    }
    match major {
        2 => match id {
            "COM" | "ULT" => check_text_frame(major, id, payload, acc),
            _ => {
                if !is_known_v22_frame(id) {
                    acc.unverified();
                }
            }
        },
        _ => match id {
            "COMM" | "USLT" | "MVNM" | "MVIN" => check_text_frame(major, id, payload, acc),
            _ => {
                if !is_known_v3v4_frame(id) {
                    acc.unverified();
                }
            }
        },
    }
}

fn is_known_v22_frame(id: &str) -> bool {
    matches!(
        id,
        "BUF"
            | "CNT"
            | "CRA"
            | "CRM"
            | "EQU"
            | "ETC"
            | "GEO"
            | "IPL"
            | "LNK"
            | "MCI"
            | "MLL"
            | "PIC"
            | "POP"
            | "REV"
            | "RVA"
            | "SLT"
            | "STC"
            | "UFI"
            | "WAF"
            | "WAR"
            | "WAS"
            | "WCM"
            | "WCP"
            | "WPB"
            | "WXX"
    )
}

fn is_known_v3v4_frame(id: &str) -> bool {
    if id.starts_with('W') {
        return true;
    }
    matches!(
        id,
        "AENC"
            | "APIC"
            | "ASPI"
            | "CHAP"
            | "CTOC"
            | "COMR"
            | "ENCR"
            | "EQU2"
            | "EQUA"
            | "ETCO"
            | "GEOB"
            | "GRID"
            | "IPLS"
            | "LINK"
            | "MCDI"
            | "MLLT"
            | "OWNE"
            | "PCNT"
            | "PCST"
            | "POPM"
            | "POSS"
            | "PRIV"
            | "RBUF"
            | "RGAD"
            | "RVA2"
            | "RVAD"
            | "RVRB"
            | "SEEK"
            | "SIGN"
            | "SYLT"
            | "SYTC"
            | "UFID"
            | "USER"
    )
}

fn encoding_allowed(major: u8, encoding: u8) -> bool {
    if major >= 4 {
        encoding <= 3
    } else {
        encoding <= 1
    }
}

fn check_text_frame(major: u8, id: &str, payload: &[u8], acc: &mut Accum) {
    let Some((&encoding, data)) = payload.split_first() else {
        acc.invalid();
        return;
    };
    if !encoding_allowed(major, encoding) {
        acc.unverified();
        return;
    }
    if matches!(id, "COMM" | "USLT" | "COM" | "ULT") {
        check_language_frame(encoding, data, acc);
        return;
    }
    check_text_data(encoding, data, acc);
}

fn check_text_data(encoding: u8, data: &[u8], acc: &mut Accum) {
    match encoding {
        0 => check_latin1(data, acc),
        1 => check_utf16(data, true, acc),
        2 => check_utf16(data, false, acc),
        3 => check_utf8(data, acc),
        _ => acc.unverified(),
    }
}

fn check_utf8(data: &[u8], acc: &mut Accum) {
    if std::str::from_utf8(data).is_err() {
        acc.invalid();
    }
}

fn check_latin1(data: &[u8], acc: &mut Accum) {
    if !data.iter().any(|byte| *byte >= 0x80) {
        return;
    }
    let mut trimmed = data;
    while let Some((&0, rest)) = trimmed.split_last() {
        trimmed = rest;
    }
    match gbk_suspicion(trimmed) {
        GbkSuspicion::LooksGbk => acc.suspect(),
        GbkSuspicion::NotGbk => {}
        GbkSuspicion::Unavailable => acc.unverified(),
    }
}

fn check_utf16(data: &[u8], require_bom: bool, acc: &mut Accum) {
    if data.is_empty() {
        return;
    }
    let (big_endian, has_bom, body) = if require_bom {
        if data.len() >= 2 && data[0] == 0xFF && data[1] == 0xFE {
            (false, true, &data[2..])
        } else if data.len() >= 2 && data[0] == 0xFE && data[1] == 0xFF {
            (true, true, &data[2..])
        } else {
            acc.invalid();
            return;
        }
    } else {
        (true, false, data)
    };
    if !verify_utf16(body, big_endian) {
        acc.invalid();
        return;
    }
    let _ = has_bom;
}

fn verify_utf16(body: &[u8], big_endian: bool) -> bool {
    if body.len() % 2 != 0 {
        return false;
    }
    let mut units = Vec::with_capacity(body.len() / 2);
    for chunk in body.chunks_exact(2) {
        units.push(if big_endian {
            u16::from_be_bytes([chunk[0], chunk[1]])
        } else {
            u16::from_le_bytes([chunk[0], chunk[1]])
        });
    }
    if char::decode_utf16(units.iter().copied()).any(|result| result.is_err()) {
        return false;
    }
    let mut back = Vec::with_capacity(body.len());
    for unit in units {
        if big_endian {
            back.extend_from_slice(&unit.to_be_bytes());
        } else {
            back.extend_from_slice(&unit.to_le_bytes());
        }
    }
    back == body
}

fn check_language_frame(encoding: u8, data: &[u8], acc: &mut Accum) {
    if data.len() < 3 {
        acc.invalid();
        return;
    }
    let rest = &data[3..];
    match encoding {
        0 => match rest.iter().position(|byte| *byte == 0) {
            Some(index) => {
                check_latin1(&rest[..index], acc);
                check_latin1(&rest[index + 1..], acc);
            }
            None => acc.invalid(),
        },
        3 => match rest.iter().position(|byte| *byte == 0) {
            Some(index) => {
                check_utf8(&rest[..index], acc);
                check_utf8(&rest[index + 1..], acc);
            }
            None => acc.invalid(),
        },
        1 | 2 => {
            let Some(index) = find_utf16_terminator(rest) else {
                acc.invalid();
                return;
            };
            let description = &rest[..index];
            let text = &rest[index + 2..];
            let endian = if encoding == 2 {
                Some(true)
            } else if description.is_empty() {
                None
            } else if description.len() >= 2 && description[0] == 0xFF && description[1] == 0xFE {
                Some(false)
            } else if description.len() >= 2 && description[0] == 0xFE && description[1] == 0xFF {
                Some(true)
            } else {
                acc.invalid();
                return;
            };
            if !description.is_empty() {
                let big_endian = endian.unwrap_or(true);
                let (body, bom) = if encoding == 1 {
                    (&description[2..], true)
                } else {
                    (description, false)
                };
                let _ = bom;
                if !verify_utf16(body, big_endian) {
                    acc.invalid();
                    return;
                }
            }
            if text.is_empty() {
                return;
            }
            if encoding == 2 {
                if !verify_utf16(text, true) {
                    acc.invalid();
                }
            } else if text.len() >= 2 && text[0] == 0xFF && text[1] == 0xFE {
                if !verify_utf16(&text[2..], false) {
                    acc.invalid();
                }
            } else if text.len() >= 2 && text[0] == 0xFE && text[1] == 0xFF {
                if !verify_utf16(&text[2..], true) {
                    acc.invalid();
                }
            } else if let Some(big_endian) = endian {
                if !verify_utf16(text, big_endian) {
                    acc.invalid();
                }
            } else {
                acc.invalid();
            }
        }
        _ => acc.unverified(),
    }
}

fn find_utf16_terminator(data: &[u8]) -> Option<usize> {
    if data.len() < 2 {
        return None;
    }
    let mut index = 0usize;
    while index + 1 < data.len() {
        if data[index] == 0 && data[index + 1] == 0 {
            return Some(index);
        }
        index += 2;
    }
    None
}

#[allow(dead_code)]
enum GbkSuspicion {
    LooksGbk,
    NotGbk,
    Unavailable,
}

#[cfg(windows)]
fn gbk_suspicion(bytes: &[u8]) -> GbkSuspicion {
    if !bytes.iter().any(|byte| *byte >= 0x80) {
        return GbkSuspicion::NotGbk;
    }
    for code_page in [936u32, 54936u32] {
        if let Some(text) = strict_codepage_decode(code_page, bytes) {
            if text.chars().any(is_cjk_like) {
                return GbkSuspicion::LooksGbk;
            }
        }
    }
    GbkSuspicion::NotGbk
}

#[cfg(not(windows))]
fn gbk_suspicion(bytes: &[u8]) -> GbkSuspicion {
    if bytes.iter().any(|byte| *byte >= 0x80) {
        GbkSuspicion::Unavailable
    } else {
        GbkSuspicion::NotGbk
    }
}

fn is_cjk_like(character: char) -> bool {
    matches!(
        u32::from(character),
        0x3000..=0x303F
            | 0x3400..=0x4DBF
            | 0x4E00..=0x9FFF
            | 0xF900..=0xFAFF
            | 0xFF00..=0xFFEF
            | 0x20000..=0x2FA1F
    )
}

#[cfg(windows)]
fn strict_codepage_decode(code_page: u32, bytes: &[u8]) -> Option<String> {
    use windows::Win32::Globalization::{
        MB_ERR_INVALID_CHARS, MULTI_BYTE_TO_WIDE_CHAR_FLAGS, MultiByteToWideChar,
        WideCharToMultiByte,
    };
    if bytes.is_empty() {
        return Some(String::new());
    }
    let mut wide: Option<Vec<u16>> = None;
    for flags in [MB_ERR_INVALID_CHARS, MULTI_BYTE_TO_WIDE_CHAR_FLAGS(0)] {
        let needed = unsafe { MultiByteToWideChar(code_page, flags, bytes, None) };
        if needed <= 0 {
            continue;
        }
        let mut buffer = vec![0u16; needed as usize];
        let written = unsafe { MultiByteToWideChar(code_page, flags, bytes, Some(&mut buffer)) };
        if written > 0 {
            buffer.truncate(written as usize);
            wide = Some(buffer);
            break;
        }
    }
    let wide = wide?;
    let text = String::from_utf16(&wide).ok()?;
    let needed = unsafe { WideCharToMultiByte(code_page, 0, &wide, None, None, None) };
    if needed <= 0 {
        return None;
    }
    let mut back = vec![0u8; needed as usize];
    let written = unsafe { WideCharToMultiByte(code_page, 0, &wide, Some(&mut back), None, None) };
    if written <= 0 {
        return None;
    }
    back.truncate(written as usize);
    if back != bytes {
        return None;
    }
    Some(text)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn build_id3v2(major: u8, flags: u8, frames: &[(&str, &[u8])]) -> Vec<u8> {
        let mut body = Vec::new();
        for (id, payload) in frames {
            if major == 2 {
                body.extend_from_slice(id.as_bytes());
                let size = payload.len();
                body.extend_from_slice(&[(size >> 16) as u8, (size >> 8) as u8, size as u8]);
                body.extend_from_slice(payload);
            } else {
                body.extend_from_slice(id.as_bytes());
                let size = payload.len();
                if major == 4 {
                    body.extend_from_slice(&[
                        ((size >> 21) & 0x7F) as u8,
                        ((size >> 14) & 0x7F) as u8,
                        ((size >> 7) & 0x7F) as u8,
                        (size & 0x7F) as u8,
                    ]);
                } else {
                    body.extend_from_slice(&(size as u32).to_be_bytes());
                }
                body.extend_from_slice(&[0, 0]);
                body.extend_from_slice(payload);
            }
        }
        body.resize(body.len() + 16, 0);
        let size = body.len();
        let mut tag = vec![b'I', b'D', b'3', major, 0, flags, 0, 0, 0, 0];
        tag[6] = ((size >> 21) & 0x7F) as u8;
        tag[7] = ((size >> 14) & 0x7F) as u8;
        tag[8] = ((size >> 7) & 0x7F) as u8;
        tag[9] = (size & 0x7F) as u8;
        tag.extend_from_slice(&body);
        tag
    }

    fn report_of(bytes: &[u8]) -> EncodingReport {
        let mut acc = Accum::default();
        scan_id3v2_bytes(bytes, &mut acc);
        acc.finish()
    }

    fn utf16le_with_bom(text: &str) -> Vec<u8> {
        let mut out = vec![0xFF, 0xFE];
        for unit in text.encode_utf16() {
            out.extend_from_slice(&unit.to_le_bytes());
        }
        out
    }

    #[test]
    fn clean_utf8_and_utf16_chinese_pass() {
        let mut payload = vec![3];
        payload.extend_from_slice("中文标题".as_bytes());
        let tag = build_id3v2(4, 0, &[("TIT2", &payload)]);
        let report = report_of(&tag);
        assert_eq!(report.status, EncodingStatus::Clean);
        assert_eq!(report.suspicious_frames, 0);

        let mut payload = vec![1];
        payload.extend_from_slice(&utf16le_with_bom("中文艺术家"));
        let tag = build_id3v2(3, 0, &[("TPE1", &payload)]);
        let report = report_of(&tag);
        assert_eq!(report.status, EncodingStatus::Clean);

        let mut payload = vec![2];
        payload.extend_from_slice(&[0x4E, 0x2D, 0x65, 0x87]);
        let tag = build_id3v2(4, 0, &[("TALB", &payload)]);
        assert_eq!(report_of(&tag).status, EncodingStatus::Clean);
    }

    #[test]
    fn utf8_in_id3v23_is_unverified() {
        let mut payload = vec![3];
        payload.extend_from_slice("中文".as_bytes());
        let tag = build_id3v2(3, 0, &[("TIT2", &payload)]);
        assert_eq!(report_of(&tag).status, EncodingStatus::Unverified);
    }

    #[test]
    fn invalid_utf8_and_utf16_are_flagged() {
        let tag = build_id3v2(4, 0, &[("TIT2", &[3, 0xFF, 0xFE, 0x41])]);
        let result = report_of(&tag);
        assert_eq!(result.status, EncodingStatus::InvalidUtf8);
        assert!(result.suspicious_frames >= 1);

        // UTF-16 with BOM and an unpaired surrogate.
        let tag = build_id3v2(3, 0, &[("TIT2", &[1, 0xFF, 0xFE, 0x00, 0xD8])]);
        assert_eq!(report_of(&tag).status, EncodingStatus::InvalidUtf8);

        // Missing BOM for encoding 1.
        let tag = build_id3v2(3, 0, &[("TIT2", &[1, b'A', 0])]);
        assert_eq!(report_of(&tag).status, EncodingStatus::InvalidUtf8);

        // UTF-16BE with odd byte count.
        let tag = build_id3v2(4, 0, &[("TIT2", &[2, 0x00, b'A', 0x00])]);
        assert_eq!(report_of(&tag).status, EncodingStatus::InvalidUtf8);
    }

    #[cfg(windows)]
    #[test]
    fn cp936_strict_decode_and_round_trip() {
        // GBK bytes for 中文. The direct code-page helper must round-trip.
        let gbk = [0xD6u8, 0xD0, 0xCE, 0xC4];
        assert_eq!(strict_codepage_decode(936, &gbk).as_deref(), Some("中文"));
        assert!(strict_codepage_decode(936, &[0xD6]).is_none());
        assert_eq!(gbk_suspicion(&gbk) as u8, GbkSuspicion::LooksGbk as u8);
        assert!(matches!(gbk_suspicion(b"Caf\xE9"), GbkSuspicion::NotGbk));
    }

    #[cfg(windows)]
    #[test]
    fn gbk_bytes_declared_latin1_are_suspected() {
        let mut payload = vec![0];
        payload.extend_from_slice(&[0xD6, 0xD0, 0xCE, 0xC4]);
        let tag = build_id3v2(3, 0, &[("TIT2", &payload)]);
        let result = report_of(&tag);
        assert_eq!(result.status, EncodingStatus::SuspectedGbk);
        assert_eq!(result.suspicious_frames, 1);
        assert_eq!(result.reason_code(), Some(REASON_ENCODING_SUSPECTED));
    }

    #[test]
    fn tag_and_frame_flags_are_unverified() {
        let mut payload = vec![3];
        payload.extend_from_slice("clean".as_bytes());
        // Unsynchronisation tag flag (v2.3).
        let tag = build_id3v2(3, 0x80, &[("TIT2", &payload)]);
        assert_eq!(report_of(&tag).status, EncodingStatus::Unverified);
        // Extended header tag flag.
        let tag = build_id3v2(3, 0x40, &[("TIT2", &payload)]);
        assert_eq!(report_of(&tag).status, EncodingStatus::Unverified);
        // v2.4 unsynchronisation + footer flag: unsync wins.
        let tag = build_id3v2(4, 0x90, &[("TIT2", &payload)]);
        assert_eq!(report_of(&tag).status, EncodingStatus::Unverified);
        // Frame format flag (compression in v2.3).
        let mut tag = build_id3v2(3, 0, &[("TIT2", &payload)]);
        tag[10 + 8 + 1] = 0x80;
        assert_eq!(report_of(&tag).status, EncodingStatus::Unverified);
        // Unknown non-text frame ID.
        let tag = build_id3v2(4, 0, &[("ZZZZ", &[1, 2, 3])]);
        assert_eq!(report_of(&tag).status, EncodingStatus::Unverified);
    }

    #[test]
    fn known_non_text_frames_are_skipped() {
        let tag = build_id3v2(4, 0, &[("APIC", &[0, 1, 2, 3]), ("PRIV", &[9])]);
        assert_eq!(report_of(&tag).status, EncodingStatus::Clean);
    }

    #[test]
    fn large_and_many_frames_are_bounded() {
        let payload = [3u8, b'a'];
        let mut frames = Vec::new();
        for _ in 0..1000 {
            frames.push(("TIT2", payload.as_slice()));
        }
        let tag = build_id3v2(4, 0, &frames);
        assert_eq!(report_of(&tag).status, EncodingStatus::Clean);

        // Declared tag size beyond the cap is rejected before allocation/reading.
        let mut huge = vec![b'I', b'D', b'3', 4, 0, 0, 0x7F, 0x7F, 0x7F, 0x7F];
        huge.extend_from_slice(&[0; 16]);
        assert_eq!(report_of(&huge).status, EncodingStatus::Unverified);

        // More than MAX_ID3V2_FRAMES frames stops and is unverified.
        let mut frames = Vec::new();
        for _ in 0..(MAX_ID3V2_FRAMES + 5) {
            frames.push(("TIT2", payload.as_slice()));
        }
        let tag = build_id3v2(4, 0, &frames);
        assert_eq!(report_of(&tag).status, EncodingStatus::Unverified);
    }

    #[test]
    fn vorbis_comment_strict_utf8() {
        fn build(vendor: &[u8], comments: &[&[u8]]) -> Vec<u8> {
            let mut out = Vec::new();
            out.extend_from_slice(&(vendor.len() as u32).to_le_bytes());
            out.extend_from_slice(vendor);
            out.extend_from_slice(&(comments.len() as u32).to_le_bytes());
            for comment in comments {
                out.extend_from_slice(&(comment.len() as u32).to_le_bytes());
                out.extend_from_slice(comment);
            }
            out
        }

        let mut acc = Accum::default();
        scan_vorbis_comment_payload(
            &build(b"vendor", &[b"TITLE=\xE4\xB8\xAD\xE6\x96\x87", b"ARTIST=A"]),
            &mut acc,
            false,
        );
        assert_eq!(acc.finish().status, EncodingStatus::Clean);

        let mut acc = Accum::default();
        scan_vorbis_comment_payload(
            &build(b"vendor", &[b"TITLE=\xD6\xD0\xCE\xC4"]),
            &mut acc,
            false,
        );
        let result = acc.finish();
        assert_eq!(result.status, EncodingStatus::InvalidUtf8);
        assert_eq!(result.suspicious_frames, 1);
        assert_eq!(result.reason_code(), Some(REASON_ENCODING_UNVERIFIED));

        let mut acc = Accum::default();
        scan_vorbis_comment_payload(&build(b"vendor", &[b"NO_EQUALS"]), &mut acc, false);
        assert_eq!(acc.finish().status, EncodingStatus::Unverified);

        let mut acc = Accum::default();
        scan_vorbis_comment_payload(&[1, 2, 3], &mut acc, false);
        assert_eq!(acc.finish().status, EncodingStatus::Unverified);
    }

    #[test]
    fn ape_text_items_must_be_utf8() {
        fn item(key: &str, value: &[u8], flags: u32) -> Vec<u8> {
            let mut out = Vec::new();
            out.extend_from_slice(&(value.len() as u32).to_le_bytes());
            out.extend_from_slice(&flags.to_le_bytes());
            out.extend_from_slice(key.as_bytes());
            out.push(0);
            out.extend_from_slice(value);
            out
        }
        let valid = item("Title", "中文".as_bytes(), 0);
        let mut acc = Accum::default();
        scan_ape_items(&valid, 1, &mut acc);
        assert_eq!(acc.finish().status, EncodingStatus::Clean);

        let invalid = item("Title", &[0xD6, 0xD0, 0xCE, 0xC4], 0);
        let mut acc = Accum::default();
        scan_ape_items(&invalid, 1, &mut acc);
        let result = acc.finish();
        assert_eq!(result.status, EncodingStatus::InvalidUtf8);
        assert_eq!(result.suspicious_frames, 1);

        let binary = item("Cover Art (Front)", &[0, 0xFF, 0xD8, 0xFF, 0xD9], 1 << 1);
        let mut acc = Accum::default();
        scan_ape_items(&binary, 1, &mut acc);
        assert_eq!(acc.finish().status, EncodingStatus::Clean);
    }

    #[test]
    fn id3v22_text_frames_are_scanned() {
        let mut payload = vec![1];
        payload.extend_from_slice(&utf16le_with_bom("中文"));
        let tag = build_id3v2(2, 0, &[("TT2", &payload)]);
        assert_eq!(report_of(&tag).status, EncodingStatus::Clean);

        // v2.2 tag-level compression flag is unverified.
        let tag = build_id3v2(2, 0x40, &[]);
        assert_eq!(report_of(&tag).status, EncodingStatus::Unverified);

        // Unknown v2.2 frame ID is unverified.
        let tag = build_id3v2(2, 0, &[("ZZZ", &[0])]);
        assert_eq!(report_of(&tag).status, EncodingStatus::Unverified);

        let mut gbk = vec![0];
        gbk.extend_from_slice(&[0xD6, 0xD0, 0xCE, 0xC4]);
        let tag = build_id3v2(2, 0, &[("TT2", &gbk)]);
        #[cfg(windows)]
        assert_eq!(report_of(&tag).status, EncodingStatus::SuspectedGbk);
        #[cfg(not(windows))]
        assert_eq!(report_of(&tag).status, EncodingStatus::Unverified);
    }

    #[test]
    fn id3v1_gbk_suspicion_only() {
        let mut tag = vec![0u8; 128];
        tag[0..3].copy_from_slice(b"TAG");
        tag[3..3 + 4].copy_from_slice(&[0xD6, 0xD0, 0xCE, 0xC4]);
        let mut acc = Accum::default();
        scan_id3v1_fields(&tag, &mut acc);
        let result = acc.finish();
        #[cfg(windows)]
        assert_eq!(result.status, EncodingStatus::SuspectedGbk);
        #[cfg(not(windows))]
        assert_eq!(result.status, EncodingStatus::Unverified);

        // Pure ASCII ID3v1 is clean.
        let mut tag = vec![0u8; 128];
        tag[0..3].copy_from_slice(b"TAG");
        tag[3..8].copy_from_slice(b"Title");
        let mut acc = Accum::default();
        scan_id3v1_fields(&tag, &mut acc);
        assert_eq!(acc.finish().status, EncodingStatus::Clean);
    }
}
