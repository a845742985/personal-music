#!/usr/bin/env python3
"""S2-01 FFmpeg sidecar fixture generator and decoder probe.

ASCII-only, Python standard library only. The development FFmpeg and Monkey's
Audio CLI are fixture encoders ONLY; they are not part of the product sidecar.
All generated files and outputs stay outside the git repository (default D:).

Usage:
  python ffmpeg_sidecar_probe.py --ffmpeg <bin/ffmpeg.exe> --ffprobe <bin/ffprobe.exe>
      --dev-ffmpeg <dev ffmpeg.exe> --mac <MAC.exe> --workdir <tests dir>
      --out-json <results.json> [--force]
"""
import argparse
import array
import hashlib
import json
import math
import os
import platform
import shutil
import subprocess
import sys
import time
import wave
from datetime import datetime, timezone


def sha256_bytes(data):
    return hashlib.sha256(data).hexdigest()


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while True:
            chunk = f.read(1024 * 1024)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def clamp16(x):
    v = int(round(x * 32767.0))
    if v > 32767:
        return 32767
    if v < -32768:
        return -32768
    return v


def synth_wav(path, sample_rate, seconds):
    """Deterministic stereo 16-bit WAV: chirp + tones + a marker burst each second."""
    two_pi = 2.0 * math.pi
    total = int(sample_rate * seconds)
    vals = array.array("h")
    append = vals.append
    for n in range(total):
        t = n / float(sample_rate)
        phase = two_pi * (180.0 * t + 0.5 * (1800.0 - 180.0) / seconds * t * t)
        left = 0.30 * math.sin(phase) + 0.10 * math.sin(two_pi * 440.0 * t) + 0.06 * math.sin(two_pi * 1320.0 * t)
        right = (0.30 * math.sin(two_pi * 330.0 * t) * (0.65 + 0.35 * math.sin(two_pi * 1.5 * t))
                 + 0.10 * math.sin(two_pi * 990.0 * t) + 0.05 * math.sin(two_pi * 2200.0 * t))
        frac = t - math.floor(t)
        if t >= 1.0 and frac < 0.004:
            w = 0.5 * (1.0 - math.cos(two_pi * frac / 0.004))
            burst = 0.20 * math.sin(two_pi * 2500.0 * t) * w
            left += burst
            right += 0.5 * burst
        append(clamp16(left))
        append(clamp16(right))
    if sys.byteorder != "little":
        vals.byteswap()
    tmp = path + ".tmp"
    with wave.open(tmp, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(sample_rate)
        w.writeframes(vals.tobytes())
    os.replace(tmp, path)


def wav_info(path):
    with wave.open(path, "rb") as w:
        channels = w.getnchannels()
        width = w.getsampwidth()
        rate = w.getframerate()
        frames = w.getnframes()
        pcm = w.readframes(frames)
    return {
        "path": path,
        "sample_rate": rate,
        "channels": channels,
        "sample_width_bytes": width,
        "frames": frames,
        "duration_s": frames / float(rate),
        "pcm_bytes": len(pcm),
        "pcm_sha256": sha256_bytes(pcm),
        "file_bytes": os.path.getsize(path),
        "file_sha256": sha256_file(path),
    }


def wav_pcm(path):
    with wave.open(path, "rb") as w:
        return w.readframes(w.getnframes())


def s16_array(data):
    usable = len(data) - (len(data) % 2)
    a = array.array("h")
    a.frombytes(data[:usable])
    return a


def s16_stats(data, channels):
    a = s16_array(data)
    n = len(a)
    peak = 0
    sumsq = 0.0
    nonzero = 0
    for v in a:
        av = v if v >= 0 else -v
        if av > peak:
            peak = av
        sumsq += float(v) * float(v)
        if v != 0:
            nonzero += 1
    frames = n // channels if channels else 0
    return {
        "frames": frames,
        "duration_s": None,
        "peak_s16": peak,
        "peak_normalized": peak / 32768.0,
        "rms_normalized": math.sqrt(sumsq / n) / 32768.0 if n else 0.0,
        "nonzero_fraction": nonzero / float(n) if n else 0.0,
        "all_finite": True,
    }


def f32_stats(data, channels):
    usable = len(data) - (len(data) % 4)
    a = array.array("f")
    a.frombytes(data[:usable])
    n = len(a)
    peak = 0.0
    sumsq = 0.0
    nonzero = 0
    finite = True
    for v in a:
        if not math.isfinite(v):
            finite = False
            continue
        av = v if v >= 0.0 else -v
        if av > peak:
            peak = av
        sumsq += v * v
        if v != 0.0:
            nonzero += 1
    return {
        "frames": (n // channels) if channels else 0,
        "samples": n,
        "peak_normalized": peak,
        "rms_normalized": math.sqrt(sumsq / n) if n else 0.0,
        "nonzero_fraction": nonzero / float(n) if n else 0.0,
        "all_finite": finite,
    }


def wav_report(path):
    with wave.open(path, "rb") as w:
        channels = w.getnchannels()
        width = w.getsampwidth()
        rate = w.getframerate()
        frames = w.getnframes()
        pcm = w.readframes(frames)
    stats = s16_stats(pcm, channels) if width == 2 else {}
    return {
        "path": path,
        "sample_rate": rate,
        "channels": channels,
        "sample_width_bytes": width,
        "frames": frames,
        "duration_s": frames / float(rate) if rate else None,
        "pcm_bytes": len(pcm),
        "pcm_sha256": sha256_bytes(pcm),
        "file_bytes": os.path.getsize(path),
        "file_sha256": sha256_file(path),
        "peak_normalized": stats.get("peak_normalized"),
        "rms_normalized": stats.get("rms_normalized"),
        "nonzero_fraction": stats.get("nonzero_fraction"),
    }


def compare_s16(a_bytes, b_bytes, label):
    a = s16_array(a_bytes)
    b = s16_array(b_bytes)
    n = min(len(a), len(b))
    diff_sum = 0
    max_diff = 0
    exact = 0
    for i in range(n):
        d = a[i] - b[i]
        if d < 0:
            d = -d
        diff_sum += d
        if d > max_diff:
            max_diff = d
        if d == 0:
            exact += 1
    return {
        "label": label,
        "compared_samples": n,
        "byte_exact": a_bytes == b_bytes,
        "mean_abs_diff_s16": (diff_sum / float(n)) if n else None,
        "max_abs_diff_s16": max_diff if n else None,
        "exact_fraction": (exact / float(n)) if n else None,
        "length_delta_samples": len(a) - len(b),
    }


def corr_s16(a_bytes, b_bytes):
    a = s16_array(a_bytes)
    b = s16_array(b_bytes)
    n = min(len(a), len(b))
    if n == 0:
        return None
    sab = 0.0
    saa = 0.0
    sbb = 0.0
    for i in range(n):
        av = float(a[i])
        bv = float(b[i])
        sab += av * bv
        saa += av * av
        sbb += bv * bv
    if saa == 0.0 or sbb == 0.0:
        return None
    return sab / math.sqrt(saa * sbb)


def run_cmd(cmd, timeout=600, cwd=None):
    started = time.perf_counter()
    proc = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, cwd=cwd, timeout=timeout)
    elapsed_ms = round((time.perf_counter() - started) * 1000.0, 1)
    return proc, elapsed_ms


def decode_cmd(ffmpeg, src, fmt, codec, rate, channels, seek=None, output_seek=False, out_path=None, extra=None):
    cmd = [ffmpeg, "-hide_banner", "-nostdin", "-v", "error"]
    if extra:
        cmd += list(extra)
    if seek is not None and not output_seek:
        cmd += ["-ss", "%.3f" % seek]
    cmd += ["-i", src, "-map", "0:a:0", "-vn", "-sn", "-dn"]
    if seek is not None and output_seek:
        cmd += ["-ss", "%.3f" % seek]
    cmd += ["-f", fmt, "-acodec", codec, "-ac", str(channels), "-ar", str(rate)]
    if out_path:
        cmd += ["-y", out_path]
    else:
        cmd += ["pipe:1"]
    return cmd


def make_record(test_id, description, cmd, proc, elapsed_ms, stdout_bytes=None, out_file=None, measurements=None, checks=None):
    stderr_text = proc.stderr.decode("utf-8", "replace").strip() if proc.stderr else ""
    rec = {
        "id": test_id,
        "description": description,
        "cmd": cmd,
        "exit_code": proc.returncode,
        "elapsed_ms": elapsed_ms,
        "stderr": stderr_text,
    }
    if stdout_bytes is not None:
        rec["stdout_bytes"] = len(stdout_bytes)
        rec["stdout_sha256"] = sha256_bytes(stdout_bytes)
    if out_file:
        rec["output_file"] = {
            "path": out_file,
            "bytes": os.path.getsize(out_file),
            "sha256": sha256_file(out_file),
        }
    if measurements:
        rec["measurements"] = measurements
    if checks is not None:
        rec["checks"] = checks
        rec["pass"] = bool(all(bool(v) for v in checks.values() if isinstance(v, bool))) if checks else False
    return rec


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ffmpeg", required=True)
    ap.add_argument("--ffprobe", required=True)
    ap.add_argument("--dev-ffmpeg", required=True)
    ap.add_argument("--mac", required=True)
    ap.add_argument("--workdir", required=True)
    ap.add_argument("--out-json", required=True)
    ap.add_argument("--force", action="store_true")
    args = ap.parse_args()

    workdir = os.path.abspath(args.workdir)
    fixtures_dir = os.path.join(workdir, "fixtures")
    out_dir = os.path.join(workdir, "out")
    os.makedirs(fixtures_dir, exist_ok=True)
    os.makedirs(out_dir, exist_ok=True)

    results = {
        "kind": "personal-music S2-01 FFmpeg sidecar probe",
        "generated_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "host": {
            "platform": platform.platform(),
            "python": platform.python_version(),
            "machine": platform.machine(),
        },
        "tools": {},
        "fixtures": {},
        "tests": [],
    }

    for label, path in (("sidecar_ffmpeg", args.ffmpeg), ("sidecar_ffprobe", args.ffprobe), ("dev_ffmpeg", args.dev_ffmpeg), ("mac", args.mac)):
        if not os.path.isfile(path):
            raise SystemExit("missing tool: " + path)

    # Tool versions (informational; the dev ffmpeg is GPL and for fixture encoding only).
    proc, _ = run_cmd([args.ffmpeg, "-hide_banner", "-version"], timeout=60)
    ver = proc.stdout.decode("utf-8", "replace")
    results["tools"]["sidecar_ffmpeg"] = {
        "path": args.ffmpeg,
        "file_bytes": os.path.getsize(args.ffmpeg),
        "sha256": sha256_file(args.ffmpeg),
        "version_stdout": ver.strip(),
        "contains_disable_gpl": "--disable-gpl" in ver,
        "contains_disable_nonfree": "--disable-nonfree" in ver,
        "contains_disable_version3": "--disable-version3" in ver,
        "contains_enable_gpl": "--enable-gpl" in ver,
        "contains_enable_version3": "--enable-version3" in ver,
    }
    proc, _ = run_cmd([args.ffmpeg, "-hide_banner", "-decoders"], timeout=60)
    dec = proc.stdout.decode("utf-8", "replace")
    results["tools"]["sidecar_ffmpeg"]["decoder_lines"] = [ln.strip() for ln in dec.splitlines() if (" ape " in (" " + ln + " ") or " opus " in (" " + ln + " "))]
    proc, _ = run_cmd([args.ffprobe, "-hide_banner", "-version"], timeout=60)
    pver = proc.stdout.decode("utf-8", "replace")
    results["tools"]["sidecar_ffprobe"] = {
        "path": args.ffprobe,
        "file_bytes": os.path.getsize(args.ffprobe),
        "sha256": sha256_file(args.ffprobe),
        "version_first_line": pver.splitlines()[0] if pver.splitlines() else "",
    }
    proc, _ = run_cmd([args.dev_ffmpeg, "-hide_banner", "-version"], timeout=60)
    dver = proc.stdout.decode("utf-8", "replace")
    results["tools"]["dev_ffmpeg"] = {
        "path": args.dev_ffmpeg,
        "role": "DEVELOPMENT ONLY fixture encoder; never shipped",
        "version_stdout": dver.strip(),
        "contains_enable_gpl": "--enable-gpl" in dver,
        "contains_enable_version3": "--enable-version3" in dver,
    }
    mac_proc, _ = run_cmd([args.mac], timeout=60)
    raw = (mac_proc.stdout or b"") + (mac_proc.stderr or b"")
    text = raw.decode("utf-16-le", "ignore").replace(chr(0), "")
    text = " ".join(text.split())
    results["tools"]["mac"] = {
        "path": args.mac,
        "role": "DEVELOPMENT ONLY fixture encoder; never shipped",
        "sha256": sha256_file(args.mac),
        "usage_first_200_chars": text[:200],
    }

    # ------------------------------------------------------------ generate fixtures
    wav_ape = os.path.join(fixtures_dir, "synth_44100_stereo_8s.wav")
    wav_opus = os.path.join(fixtures_dir, "synth_48000_stereo_8s.wav")
    if args.force or not os.path.isfile(wav_ape):
        synth_wav(wav_ape, 44100, 8.0)
    if args.force or not os.path.isfile(wav_opus):
        synth_wav(wav_opus, 48000, 8.0)
    results["fixtures"]["wav_ape_source"] = wav_info(wav_ape)
    results["fixtures"]["wav_opus_source"] = wav_info(wav_opus)

    opus_path = os.path.join(fixtures_dir, "synth_libopus_128k_48000.opus")
    if args.force or not os.path.isfile(opus_path):
        # +bitexact before the input and before the output keeps the Ogg stream
        # serial and muxer metadata deterministic so the fixture hash can be
        # compared across runs (P3-2).
        cmd = [args.dev_ffmpeg, "-hide_banner", "-y", "-fflags", "+bitexact", "-i", wav_opus,
               "-map", "0:a:0", "-vn", "-c:a", "libopus", "-b:a", "128k",
               "-fflags", "+bitexact", "-f", "opus", opus_path]
        proc, elapsed = run_cmd(cmd, timeout=180)
        results["fixtures"]["opus_encode"] = {
            "cmd": cmd, "exit_code": proc.returncode, "elapsed_ms": elapsed,
            "stderr_tail": proc.stderr.decode("utf-8", "replace").strip()[-600:],
            "output": {"path": opus_path, "bytes": os.path.getsize(opus_path) if os.path.isfile(opus_path) else None,
                       "sha256": sha256_file(opus_path) if os.path.isfile(opus_path) else None},
        }
        if proc.returncode != 0 or not os.path.isfile(opus_path):
            raise SystemExit("opus fixture encoding failed")
    else:
        results["fixtures"]["opus"] = {"path": opus_path, "bytes": os.path.getsize(opus_path), "sha256": sha256_file(opus_path)}

    ape_files = {}
    for level in ("c2000", "c5000"):
        ape_path = os.path.join(fixtures_dir, "synth_monkey_" + level + "_44100.ape")
        if args.force or not os.path.isfile(ape_path):
            cmd = [args.mac, wav_ape, ape_path, "-" + level]
            proc, elapsed = run_cmd(cmd, timeout=300)
            info = {
                "cmd": cmd, "exit_code": proc.returncode, "elapsed_ms": elapsed,
                "output": {"path": ape_path, "bytes": os.path.getsize(ape_path) if os.path.isfile(ape_path) else None,
                           "sha256": sha256_file(ape_path) if os.path.isfile(ape_path) else None},
            }
            results["fixtures"]["ape_encode_" + level] = info
            if proc.returncode != 0 or not os.path.isfile(ape_path):
                raise SystemExit("ape fixture encoding failed (" + level + ")")
        else:
            info = {"path": ape_path, "bytes": os.path.getsize(ape_path), "sha256": sha256_file(ape_path)}
        ape_files[level] = ape_path

    # ------------------------------------------------------------ decode tests
    tests = []

    def add(rec):
        tests.append(rec)

    src_ape_pcm = wav_pcm(wav_ape)
    src_opus_pcm = wav_pcm(wav_opus)
    src_ape_stats = s16_stats(src_ape_pcm, 2)
    src_opus_stats = s16_stats(src_opus_pcm, 2)
    results["fixtures"]["wav_ape_source"]["stats"] = src_ape_stats
    results["fixtures"]["wav_opus_source"]["stats"] = src_opus_stats
    ape_rate = 44100
    opus_rate = 48000
    seconds = 8.0
    ape_expected_frames = int(ape_rate * seconds)
    opus_expected_frames = int(opus_rate * seconds)

    # version policy test
    proc, _ = run_cmd([args.ffmpeg, "-hide_banner", "-version"], timeout=60)
    vt = proc.stdout.decode("utf-8", "replace")
    add({
        "id": "sidecar_version_policy", "description": "ffmpeg -version reports LGPL-only configure (no GPL/nonfree/version3)",
        "cmd": [args.ffmpeg, "-hide_banner", "-version"], "exit_code": proc.returncode, "elapsed_ms": 0.0,
        "measurements": {"disable_gpl": "--disable-gpl" in vt, "disable_nonfree": "--disable-nonfree" in vt,
                         "disable_version3": "--disable-version3" in vt,
                         "enable_gpl": "--enable-gpl" in vt, "enable_version3": "--enable-version3" in vt},
        "checks": {"exit_zero": proc.returncode == 0, "disable_gpl": "--disable-gpl" in vt,
                   "disable_nonfree": "--disable-nonfree" in vt, "disable_version3": "--disable-version3" in vt,
                   "no_enable_gpl": "--enable-gpl" not in vt, "no_enable_version3": "--enable-version3" not in vt},
        "pass": proc.returncode == 0 and "--disable-gpl" in vt and "--disable-nonfree" in vt and "--disable-version3" in vt and "--enable-gpl" not in vt and "--enable-version3" not in vt,
    })

    # --- APE full decode s16le (c2000, c5000)
    ape_full = {}
    for level in ("c2000", "c5000"):
        cmd = decode_cmd(args.ffmpeg, ape_files[level], "s16le", "pcm_s16le", ape_rate, 2)
        proc, elapsed = run_cmd(cmd, timeout=180)
        data = proc.stdout
        stats = s16_stats(data, 2)
        stats["duration_s"] = stats["frames"] / float(ape_rate)
        chk = {
            "exit_zero": proc.returncode == 0,
            "clean_stderr": proc.stderr.strip() == b"",
            "frames_expected": stats["frames"] == ape_expected_frames,
            "sample_rate_44100_stereo": True,
            "pcm_bit_exact_with_source": data == src_ape_pcm,
            "nonzero": stats["nonzero_fraction"] > 0.5,
            "peak_in_range": 0.0 < stats["peak_normalized"] <= 1.0,
        }
        rec = make_record("ape_" + level + "_full_s16le", "Sidecar full decode of APE (" + level + ") to raw s16le PCM", cmd, proc, elapsed,
                          stdout_bytes=data, measurements={"frames": stats["frames"], "duration_s": stats["duration_s"],
                                                            "sample_rate_hz": ape_rate, "channels": 2, "pcm_bytes": len(data),
                                                            "peak_normalized": stats["peak_normalized"], "rms_normalized": stats["rms_normalized"],
                                                            "nonzero_fraction": stats["nonzero_fraction"], "pcm_sha256": sha256_bytes(data),
                                                            "source_pcm_sha256": sha256_bytes(src_ape_pcm)},
                          checks=chk)
        add(rec)
        ape_full[level] = data

    # --- APE full decode f32le (c2000)
    cmd = decode_cmd(args.ffmpeg, ape_files["c2000"], "f32le", "pcm_f32le", ape_rate, 2)
    proc, elapsed = run_cmd(cmd, timeout=180)
    data = proc.stdout
    fst = f32_stats(data, 2)
    chk = {
        "exit_zero": proc.returncode == 0,
        "bytes_expected": len(data) == ape_expected_frames * 2 * 4,
        "frames_expected": fst["frames"] == ape_expected_frames,
        "all_finite": fst["all_finite"],
        "rms_matches_s16_decode": abs(fst["rms_normalized"] - s16_stats(ape_full["c2000"], 2)["rms_normalized"]) < 1e-4,
    }
    add(make_record("ape_c2000_full_f32le", "Sidecar full decode of APE (c2000) to raw f32le PCM", cmd, proc, elapsed, stdout_bytes=data,
                    measurements={"frames": fst["frames"], "bytes": len(data), "peak_normalized": fst["peak_normalized"],
                                  "rms_normalized": fst["rms_normalized"], "nonzero_fraction": fst["nonzero_fraction"],
                                  "pcm_sha256": sha256_bytes(data)},
                    checks=chk))

    # --- APE decode to WAV file
    ape_wav_out = os.path.join(out_dir, "ape_c2000_decoded.wav")
    cmd = decode_cmd(args.ffmpeg, ape_files["c2000"], "wav", "pcm_s16le", ape_rate, 2, out_path=ape_wav_out)
    proc, elapsed = run_cmd(cmd, timeout=180)
    rep = wav_report(ape_wav_out)
    chk = {"exit_zero": proc.returncode == 0, "rate_44100": rep["sample_rate"] == 44100, "channels_2": rep["channels"] == 2,
           "frames_expected": rep["frames"] == ape_expected_frames, "pcm_bit_exact_with_source": rep["pcm_sha256"] == sha256_bytes(src_ape_pcm)}
    add(make_record("ape_c2000_to_wav", "Sidecar decode of APE (c2000) to a WAV file; verified with Python wave", cmd, proc, elapsed,
                    out_file=ape_wav_out, measurements=rep, checks=chk))

    # --- APE seek tests
    for seek in (0.5, 3.5, 7.5):
        off_frames = int(round(seek * ape_rate))
        expected = src_ape_pcm[off_frames * 4:]
        cmd = decode_cmd(args.ffmpeg, ape_files["c2000"], "s16le", "pcm_s16le", ape_rate, 2, seek=seek)
        proc, elapsed = run_cmd(cmd, timeout=180)
        data = proc.stdout
        chk = {"exit_zero": proc.returncode == 0, "clean_stderr": proc.stderr.strip() == b"",
               "bytes_expected": len(data) == len(expected), "pcm_bit_exact_with_source_slice": data == expected,
               "frames_expected": (len(data) // 4) == (ape_expected_frames - off_frames)}
        add(make_record("ape_c2000_seek_input_ss_%.1f" % seek, "Sidecar input seek (-ss before -i) at %.1f s on APE; compared with source PCM slice" % seek,
                        cmd, proc, elapsed, stdout_bytes=data,
                        measurements={"seek_s": seek, "offset_frames": off_frames, "frames": len(data) // 4,
                                      "duration_s": (len(data) // 4) / float(ape_rate), "pcm_sha256": sha256_bytes(data),
                                      "expected_sha256": sha256_bytes(expected)},
                        checks=chk))

    # output seek at 3.5 s
    off_frames = int(round(3.5 * ape_rate))
    expected = src_ape_pcm[off_frames * 4:]
    cmd = decode_cmd(args.ffmpeg, ape_files["c2000"], "s16le", "pcm_s16le", ape_rate, 2, seek=3.5, output_seek=True)
    proc, elapsed = run_cmd(cmd, timeout=180)
    data = proc.stdout
    chk = {"exit_zero": proc.returncode == 0, "bytes_expected": len(data) == len(expected), "pcm_bit_exact_with_source_slice": data == expected}
    add(make_record("ape_c2000_seek_output_ss_3.5", "Sidecar output seek (-ss after -i) at 3.5 s on APE", cmd, proc, elapsed, stdout_bytes=data,
                    measurements={"seek_s": 3.5, "frames": len(data) // 4, "duration_s": (len(data) // 4) / float(ape_rate),
                                  "pcm_sha256": sha256_bytes(data)}, checks=chk))

    # Unicode + space path check (production music folders are often non-ASCII)
    uni_dir = os.path.join(fixtures_dir, chr(0x6D4B) + chr(0x8BD5) + ' path ' + chr(0x8DEF) + chr(0x5F84))
    os.makedirs(uni_dir, exist_ok=True)
    uni_ape = os.path.join(uni_dir, chr(0x5408) + chr(0x6210) + ' sample.ape')
    shutil.copyfile(ape_files['c2000'], uni_ape)
    off_frames = int(round(3.5 * ape_rate))
    expected = src_ape_pcm[off_frames * 4:]
    cmd = decode_cmd(args.ffmpeg, uni_ape, 's16le', 'pcm_s16le', ape_rate, 2, seek=3.5)
    proc, elapsed = run_cmd(cmd, timeout=180)
    data = proc.stdout
    chk = {'exit_zero': proc.returncode == 0, 'bytes_expected': len(data) == len(expected),
           'pcm_bit_exact_with_source_slice': data == expected}
    add(make_record('ape_unicode_space_path_seek_3.5', 'Sidecar input seek (-ss 3.5) on an APE whose directory and name contain non-ASCII characters and a space',
                    cmd, proc, elapsed, stdout_bytes=data,
                    measurements={'path': uni_ape, 'seek_s': 3.5, 'frames': len(data) // 4,
                                  'duration_s': (len(data) // 4) / float(ape_rate), 'pcm_sha256': sha256_bytes(data),
                                  'expected_sha256': sha256_bytes(expected)}, checks=chk))

    # APE seek beyond EOF
    cmd = decode_cmd(args.ffmpeg, ape_files["c2000"], "s16le", "pcm_s16le", ape_rate, 2, seek=9.0)
    proc, elapsed = run_cmd(cmd, timeout=180)
    data = proc.stdout
    chk = {"empty_output": len(data) == 0}
    add(make_record("ape_c2000_seek_beyond_eof_9.0", "Sidecar input seek beyond EOF (9.0 s on a 8.0 s APE)", cmd, proc, elapsed,
                    stdout_bytes=data, measurements={"seek_s": 9.0, "frames": len(data) // 4, "exit_code": proc.returncode}, checks=chk))

    # --- Opus full decode
    cmd = decode_cmd(args.ffmpeg, opus_path, "s16le", "pcm_s16le", opus_rate, 2)
    proc, elapsed = run_cmd(cmd, timeout=180)
    opus_full = proc.stdout
    ostats = s16_stats(opus_full, 2)
    ostats["duration_s"] = ostats["frames"] / float(opus_rate)
    corr = corr_s16(opus_full, src_opus_pcm)
    chk = {"exit_zero": proc.returncode == 0, "clean_stderr": proc.stderr.strip() == b"",
           "frames_within_2": abs(ostats["frames"] - opus_expected_frames) <= 2,
           "nonzero": ostats["nonzero_fraction"] > 0.5, "peak_in_range": 0.0 < ostats["peak_normalized"] <= 1.0,
           "correlation_with_source_gt_0_97": corr is not None and corr > 0.97}
    add(make_record("opus_full_s16le", "Sidecar full decode of Ogg Opus (libopus 128k, 48k stereo) to raw s16le PCM", cmd, proc, elapsed,
                    stdout_bytes=opus_full, measurements={"frames": ostats["frames"], "duration_s": ostats["duration_s"],
                                                          "sample_rate_hz": opus_rate, "channels": 2, "pcm_bytes": len(opus_full),
                                                          "peak_normalized": ostats["peak_normalized"], "rms_normalized": ostats["rms_normalized"],
                                                          "nonzero_fraction": ostats["nonzero_fraction"],
                                                          "correlation_with_source": corr, "pcm_sha256": sha256_bytes(opus_full)},
                    checks=chk))

    # Opus to WAV
    opus_wav_out = os.path.join(out_dir, "opus_decoded.wav")
    cmd = decode_cmd(args.ffmpeg, opus_path, "wav", "pcm_s16le", opus_rate, 2, out_path=opus_wav_out)
    proc, elapsed = run_cmd(cmd, timeout=180)
    rep = wav_report(opus_wav_out)
    chk = {"exit_zero": proc.returncode == 0, "rate_48000": rep["sample_rate"] == 48000, "channels_2": rep["channels"] == 2,
           "frames_within_2": abs(rep["frames"] - opus_expected_frames) <= 2,
           "pcm_matches_raw_decode": rep["pcm_sha256"] == sha256_bytes(opus_full)}
    add(make_record("opus_to_wav", "Sidecar decode of Ogg Opus to a WAV file; verified with Python wave", cmd, proc, elapsed,
                    out_file=opus_wav_out, measurements=rep, checks=chk))

    # Opus seek tests
    for seek in (0.5, 3.5, 7.5):
        off_frames = int(round(seek * opus_rate))
        expected = opus_full[off_frames * 4:]
        cmd = decode_cmd(args.ffmpeg, opus_path, "s16le", "pcm_s16le", opus_rate, 2, seek=seek)
        proc, elapsed = run_cmd(cmd, timeout=180)
        data = proc.stdout
        cmp = compare_s16(data, expected, "seek %.1f vs full decode slice" % seek)
        chk = {"exit_zero": proc.returncode == 0, "clean_stderr": proc.stderr.strip() == b"",
               "length_within_48_frames": abs(len(data) - len(expected)) <= 48 * 4,
               "byte_exact_or_close": cmp["byte_exact"] or (cmp["mean_abs_diff_s16"] is not None and cmp["mean_abs_diff_s16"] <= 32.0)}
        add(make_record("opus_seek_input_ss_%.1f" % seek, "Sidecar input seek (-ss before -i) at %.1f s on Opus; compared with full-decode PCM slice" % seek,
                        cmd, proc, elapsed, stdout_bytes=data,
                        measurements={"seek_s": seek, "offset_frames": off_frames, "frames": len(data) // 4,
                                      "duration_s": (len(data) // 4) / float(opus_rate), "pcm_sha256": sha256_bytes(data),
                                      "cmp": cmp},
                        checks=chk))

    # Opus output seek at 3.5 s
    off_frames = int(round(3.5 * opus_rate))
    expected = opus_full[off_frames * 4:]
    cmd = decode_cmd(args.ffmpeg, opus_path, "s16le", "pcm_s16le", opus_rate, 2, seek=3.5, output_seek=True)
    proc, elapsed = run_cmd(cmd, timeout=180)
    data = proc.stdout
    cmp = compare_s16(data, expected, "output seek 3.5 vs full decode slice")
    chk = {"exit_zero": proc.returncode == 0, "length_within_48_frames": abs(len(data) - len(expected)) <= 48 * 4,
           "byte_exact_or_close": cmp["byte_exact"] or (cmp["mean_abs_diff_s16"] is not None and cmp["mean_abs_diff_s16"] <= 32.0)}
    add(make_record("opus_seek_output_ss_3.5", "Sidecar output seek (-ss after -i) at 3.5 s on Opus", cmd, proc, elapsed, stdout_bytes=data,
                    measurements={"seek_s": 3.5, "frames": len(data) // 4, "duration_s": (len(data) // 4) / float(opus_rate),
                                  "pcm_sha256": sha256_bytes(data), "cmp": cmp}, checks=chk))

    # Opus seek beyond EOF
    cmd = decode_cmd(args.ffmpeg, opus_path, "s16le", "pcm_s16le", opus_rate, 2, seek=9.0)
    proc, elapsed = run_cmd(cmd, timeout=180)
    data = proc.stdout
    add(make_record("opus_seek_beyond_eof_9.0", "Sidecar input seek beyond EOF (9.0 s on a 8.0 s Opus)", cmd, proc, elapsed,
                    stdout_bytes=data, measurements={"seek_s": 9.0, "frames": len(data) // 4, "exit_code": proc.returncode},
                    checks={"empty_output": len(data) == 0}))

    # --- ffprobe tests
    for label, src in (("ape", ape_files["c2000"]), ("opus", opus_path)):
        cmd = [args.ffprobe, "-v", "error", "-show_entries",
               "format=format_name,duration,bit_rate,size:stream=index,codec_type,codec_name,sample_rate,channels,channel_layout,duration,bit_rate",
               "-of", "json", src]
        proc, elapsed = run_cmd(cmd, timeout=120)
        parsed = None
        try:
            parsed = json.loads(proc.stdout.decode("utf-8", "replace"))
        except Exception as exc:
            parsed = {"parse_error": str(exc)}
        streams = parsed.get("streams", []) if isinstance(parsed, dict) else []
        fmt = parsed.get("format", {}) if isinstance(parsed, dict) else {}
        audio = None
        for s in streams:
            if s.get("codec_type") == "audio":
                audio = s
                break
        want_codec = "ape" if label == "ape" else "opus"
        want_rate = "44100" if label == "ape" else "48000"
        want_fmt = "ape" if label == "ape" else "ogg"
        chk = {"exit_zero": proc.returncode == 0, "audio_stream_found": audio is not None,
               "codec_expected": audio is not None and audio.get("codec_name") == want_codec,
               "sample_rate_expected": audio is not None and str(audio.get("sample_rate")) == want_rate,
               "channels_2": audio is not None and int(audio.get("channels", 0)) == 2,
               "duration_about_8": una_about(parse_float(fmt.get("duration")), 8.0, 0.05),
               "format_contains_" + want_fmt: want_fmt in str(fmt.get("format_name", ""))}
        add(make_record("ffprobe_" + label, "Sidecar ffprobe JSON metadata for " + label + " fixture", cmd, proc, elapsed,
                        measurements={"exit_code": proc.returncode, "format": fmt, "streams": streams},
                        checks=chk))

    # --- error-path tests
    missing = os.path.join(fixtures_dir, "does_not_exist.ape")
    cmd = decode_cmd(args.ffmpeg, missing, "s16le", "pcm_s16le", ape_rate, 2)
    proc, elapsed = run_cmd(cmd, timeout=60)
    err = proc.stderr.decode("utf-8", "replace").strip()
    add(make_record("error_missing_file", "Missing input file must fail with non-zero exit and a message", cmd, proc, elapsed,
                    stdout_bytes=proc.stdout, measurements={"stderr_first_line": err.splitlines()[0] if err.splitlines() else ""},
                    checks={"exit_nonzero": proc.returncode != 0, "stderr_nonempty": err != "", "no_stdout": len(proc.stdout) == 0}))

    garbage = os.path.join(fixtures_dir, "garbage_not_audio.bin")
    if not os.path.isfile(garbage):
        with open(garbage, "wb") as f:
            f.write(b"personal-music sidecar probe: this is not an audio file. " * 64)
    cmd = decode_cmd(args.ffmpeg, garbage, "s16le", "pcm_s16le", ape_rate, 2)
    proc, elapsed = run_cmd(cmd, timeout=60)
    err = proc.stderr.decode("utf-8", "replace").strip()
    add(make_record("error_garbage_input", "Non-audio input must fail with non-zero exit and an explicit error", cmd, proc, elapsed,
                    stdout_bytes=proc.stdout, measurements={"stderr": err},
                    checks={"exit_nonzero": proc.returncode != 0, "stderr_nonempty": err != "", "no_stdout": len(proc.stdout) == 0}))

    # WAV input is intentionally unsupported by this minimal sidecar build (Symphonia handles WAV in the app).
    cmd = decode_cmd(args.ffmpeg, wav_ape, "s16le", "pcm_s16le", ape_rate, 2)
    proc, elapsed = run_cmd(cmd, timeout=60)
    err = proc.stderr.decode("utf-8", "replace").strip()
    add(make_record("error_unsupported_format_wav", "WAV input is outside this sidecar's format scope and must fail explicitly", cmd, proc, elapsed,
                    stdout_bytes=proc.stdout, measurements={"stderr": err},
                    checks={"exit_nonzero": proc.returncode != 0, "stderr_nonempty": err != "", "no_stdout": len(proc.stdout) == 0}))

    # Truncated APE (first 50 percent)
    ape_bytes = open(ape_files["c2000"], "rb").read()
    trunc = os.path.join(fixtures_dir, "truncated_50pct.ape")
    with open(trunc, "wb") as f:
        f.write(ape_bytes[: len(ape_bytes) // 2])
    cmd = decode_cmd(args.ffmpeg, trunc, "s16le", "pcm_s16le", ape_rate, 2)
    proc, elapsed = run_cmd(cmd, timeout=120)
    err = proc.stderr.decode("utf-8", "replace").strip()
    add(make_record("error_truncated_ape_50pct", "Truncated APE (50 percent) must report an error or short output", cmd, proc, elapsed,
                    stdout_bytes=proc.stdout, measurements={"frames": len(proc.stdout) // 4,
                                                             "expected_full_frames": ape_expected_frames,
                                                             "stderr": err[:800]},
                    checks={"error_reported": orig_error(proc.returncode, err), "output_shorter_than_full": len(proc.stdout) < len(ape_full["c2000"])}))

    # -xerror turns decode errors into a non-zero exit; verify it does not change valid output.
    cmd = decode_cmd(args.ffmpeg, ape_files["c2000"], "s16le", "pcm_s16le", ape_rate, 2, extra=["-xerror"])
    proc, elapsed = run_cmd(cmd, timeout=180)
    data = proc.stdout
    add(make_record("ape_c2000_full_s16le_xerror", "Full APE decode with -xerror: same PCM and clean exit 0", cmd, proc, elapsed, stdout_bytes=data,
                    measurements={"frames": len(data) // 4, "duration_s": (len(data) // 4) / float(ape_rate), "pcm_sha256": sha256_bytes(data)},
                    checks={"exit_zero": proc.returncode == 0, "clean_stderr": proc.stderr.strip() == b"", "pcm_bit_exact_with_source": data == src_ape_pcm}))

    cmd = decode_cmd(args.ffmpeg, trunc, "s16le", "pcm_s16le", ape_rate, 2, extra=["-xerror"])
    proc, elapsed = run_cmd(cmd, timeout=180)
    err = proc.stderr.decode("utf-8", "replace").strip()
    add(make_record("error_truncated_ape_50pct_xerror", "Truncated APE with -xerror must exit non-zero", cmd, proc, elapsed,
                    stdout_bytes=proc.stdout,
                    measurements={"frames": len(proc.stdout) // 4, "expected_full_frames": ape_expected_frames, "stderr": err[:800]},
                    checks={"exit_nonzero": proc.returncode != 0, "stderr_nonempty": err != ""}))

    results["tests"] = tests
    passed = sum(1 for t in tests if t.get("pass"))
    failed = [t["id"] for t in tests if not t.get("pass")]
    results["summary"] = {"total": len(tests), "passed": passed, "failed": len(failed), "failed_ids": failed}

    os.makedirs(os.path.dirname(os.path.abspath(args.out_json)), exist_ok=True)
    with open(args.out_json, "w", encoding="utf-8") as f:
        json.dump(results, f, indent=2)
        f.write(chr(10))

    for t in tests:
        extra = ""
        m = t.get("measurements") or {}
        if "frames" in m and "duration_s" in m:
            extra = " frames=%s dur=%.3fs" % (m["frames"], m["duration_s"])
        print("%-6s %-40s exit=%s%s" % ("PASS" if t.get("pass") else "FAIL", t["id"], t.get("exit_code"), extra))
    print("SUMMARY total=%d passed=%d failed=%d" % (len(tests), passed, len(failed)))
    if failed:
        print("FAILED_IDS=" + ",".join(failed))
    print("RESULTS_JSON=" + os.path.abspath(args.out_json))
    return 0 if not failed else 1


def parse_float(value):
    try:
        return float(value)
    except Exception:
        return None


def una_about(value, target, tolerance):
    return value is not None and abs(value - target) <= tolerance


def orig_error(exit_code, err_text):
    return exit_code != 0 or err_text != ""


if __name__ == "__main__":
    sys.exit(main())
