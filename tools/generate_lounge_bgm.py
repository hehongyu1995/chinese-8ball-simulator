#!/usr/bin/env python3
"""
Generate and master 4 cohesive Tier-0 Lounge Jazz tracks (D minor, 82-98 BPM,
100% instrumental) using Google's Lyria (`lyria-4`) Interactions API.

Security:
- Reads GEMINI_API_KEY strictly from project .env in memory.
- Never prints, logs, or writes the API key anywhere.

Workflow:
- Raw 48 kHz WAV generations & metadata stay in the session scratch directory.
- Mastered 44.1 kHz stereo OGG Vorbis tracks (-16.8 LUFS, -1.5 dBTP, LRA 9,
  2.2s fade-out tail) are written to godot/assets/audio/music/.
"""

import argparse
import array
import base64
import concurrent.futures
import json
import math
import subprocess
import sys
import tempfile
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ENV_PATH = ROOT / ".env"
OUT_DIR = ROOT / "godot" / "assets" / "audio" / "music"
SCRATCH_DIR = Path(
    "/Users/hehongyu/.t3/userdata/providers/antigravity/"
    "ac0a3dfd6dddb20962cecff6ee5fe65e19d3923be20e52c5ab52ff877f7e4c32/"
    "antigravity-acp/brain/4e5351e2-b1ee-46d1-81e4-b402bacac3fc/scratch"
)
RAW_DIR = SCRATCH_DIR / "lyria_lounge_raw"

INTERACTIONS_URL = "https://generativelanguage.googleapis.com/v1beta/interactions"
API_REVISION = "2026-05-20"
MODEL_DEFAULT = "lyria-4"

TARGET_LUFS = -16.8
TARGET_TP = -1.5
TARGET_LRA = 9.0
SILENCE_DB = -45.0
PRE_ROLL_SEC = 0.050
FADE_OUT_SEC = 2.2
MAX_KEEP_SEC = 105.0
TRIM_TRIGGER_SEC = 110.0

TRACKS = [
    {
        "slug": "bgm_01_velvet_break",
        "title": "Velvet Break",
        "bpm": 82,
        "key": "D minor",
        "prompt": (
            "Pure instrumental modern upscale late-night billiard lounge jazz, 82 BPM, D minor. "
            "Duration: approximately 90 seconds. "
            "Silky smooth tenor saxophone lead melody, lush warm Fender Rhodes electric piano chords, "
            "deep mellow walking upright bass, soft subtle brushed snare and gentle ride cymbal pocket. "
            "Sophisticated, relaxed, intimate modern studio recording, crystal clear warm mix, "
            "zero vocals, no singing, no lyrics, no humming, no spoken words, no crowd noise."
        ),
    },
    {
        "slug": "bgm_02_chalk_and_amber",
        "title": "Chalk & Amber",
        "bpm": 88,
        "key": "D minor",
        "prompt": (
            "Pure instrumental modern Neo-Soul Jazz Lounge, 88 BPM, D minor. "
            "Duration: approximately 90 seconds. "
            "Shimmering warm Fender Rhodes electric piano lead, mellow clean hollow-body jazz guitar "
            "voicings, warm rounded electric bassline, crisp laid-back brushed snare and rimshot groove. "
            "Focused, smooth, classy midnight Tokyo billiard club atmosphere, "
            "clean warm modern studio mix, zero vocals, no singing, no lyrics, no humming, "
            "no spoken words, no lo-fi vinyl crackle."
        ),
    },
    {
        "slug": "bgm_03_rosewood_smoke",
        "title": "Rosewood Smoke",
        "bpm": 92,
        "key": "D minor",
        "prompt": (
            "Pure instrumental cool modern Acid-Jazz Lounge, 92 BPM, D minor. "
            "Duration: approximately 90 seconds. "
            "Intimate silky Harmon-muted trumpet lead conversing gently with warm Rhodes chords, "
            "deep groove upright bass, relaxed head-nodding brushed drums and soft shaker. "
            "Smooth, stylish, refined pool hall ambiance, crystal clear warm modern studio mix, "
            "zero vocals, no singing, no lyrics, no humming, no spoken words."
        ),
    },
    {
        "slug": "bgm_04_neon_cushion",
        "title": "Neon Cushion",
        "bpm": 98,
        "key": "D minor",
        "prompt": (
            "Pure instrumental sleek modern Chill-Funk Smooth Jazz, 98 BPM, D minor. "
            "Duration: approximately 90 seconds. "
            "Expressive clean jazz guitar licks, warm subtle saxophone background swells, "
            "supple melodic bassline, crisp relaxed modern drum pocket. "
            "Upscale modern cocktail & billiards lounge vibe with gentle forward pulse, "
            "clean warm modern studio mix, zero vocals, no singing, no lyrics, no humming, "
            "no spoken words."
        ),
    },
]


def load_api_key() -> str:
    if not ENV_PATH.exists():
        raise RuntimeError(f".env not found at {ENV_PATH}")
    for line in ENV_PATH.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("GEMINI_API_KEY="):
            val = line.split("=", 1)[1].strip().strip('"').strip("'")
            if val:
                return val
    raise RuntimeError("GEMINI_API_KEY not found in .env")


def sanitize(text: str, key: str) -> str:
    if key and key in text:
        text = text.replace(key, "[REDACTED]")
    return text


def extract_audio_from_response(data: dict) -> tuple[bytes | None, str | None, list[str]]:
    audio_bytes = None
    mime_type = None
    texts: list[str] = []

    for step in data.get("steps", []) or []:
        if step.get("type") == "model_output":
            for block in step.get("content", []) or []:
                btype = block.get("type")
                if btype == "audio" and block.get("data") and audio_bytes is None:
                    audio_bytes = base64.b64decode(block["data"])
                    mime_type = block.get("mime_type") or block.get("mimeType")
                elif btype == "text" and block.get("text"):
                    texts.append(block["text"])

    if audio_bytes is None:
        for out in data.get("outputs", []) or []:
            otype = out.get("type")
            if otype == "audio" and out.get("data"):
                audio_bytes = base64.b64decode(out["data"])
                mime_type = out.get("mime_type") or out.get("mimeType")
            elif otype == "text" and out.get("text"):
                texts.append(out["text"])

    return audio_bytes, mime_type, texts


def mime_to_ext(mime_type: str | None) -> str:
    if not mime_type:
        return ".wav"
    mt = mime_type.lower()
    if "wav" in mt:
        return ".wav"
    if "ogg" in mt:
        return ".ogg"
    if "flac" in mt:
        return ".flac"
    return ".mp3"


def post_json(
    url: str,
    payload: dict,
    key: str,
    extra_headers: dict | None = None,
    timeout: int = 360,
) -> dict:
    headers = {
        "Content-Type": "application/json",
        "x-goog-api-key": key,
    }
    if extra_headers:
        headers.update(extra_headers)
    body = json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(url, data=body, headers=headers, method="POST")
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


def generate_track(track: dict, model: str, key: str) -> dict:
    slug = track["slug"]
    print(f"[{slug}] Requesting generation via {model}...", flush=True)

    payload = {
        "model": model,
        "input": track["prompt"],
        "response_format": {"type": "audio", "mime_type": "audio/wav"},
    }
    headers = {"Api-Revision": API_REVISION}

    try:
        data = post_json(INTERACTIONS_URL, payload, key, extra_headers=headers, timeout=360)
    except urllib.error.HTTPError as e:
        err_body = sanitize(e.read().decode("utf-8", "replace"), key)
        raise RuntimeError(f"[{slug}] HTTP {e.code} {e.reason}: {err_body[:600]}") from None

    audio_bytes, mime_type, texts = extract_audio_from_response(data)
    if not audio_bytes:
        raise RuntimeError(f"[{slug}] No audio bytes in response; top keys={list(data.keys())}")

    ext = mime_to_ext(mime_type)
    raw_path = RAW_DIR / f"{slug}_raw{ext}"
    raw_path.write_bytes(audio_bytes)

    usage = data.get("usage") or data.get("usage_metadata") or data.get("usageMetadata")
    meta = {
        "slug": slug,
        "title": track["title"],
        "target_bpm": track["bpm"],
        "key": track["key"],
        "model": model,
        "api_revision": API_REVISION,
        "endpoint": "v1beta/interactions",
        "mime_type": mime_type,
        "raw_path": str(raw_path),
        "raw_bytes": len(audio_bytes),
        "usage": usage,
        "texts": texts,
    }
    meta_path = RAW_DIR / f"{slug}_meta.json"
    meta_path.write_text(json.dumps(meta, indent=2, ensure_ascii=False), encoding="utf-8")
    print(
        f"[{slug}] OK: {raw_path.name} ({len(audio_bytes) / (1024 * 1024):.2f} MB, {mime_type})",
        flush=True,
    )
    return meta


def ffprobe_info(path: Path) -> dict:
    cmd = [
        "ffprobe",
        "-v", "error",
        "-show_entries", "format=duration,size,bit_rate:stream=codec_name,sample_rate,channels",
        "-of", "json",
        str(path),
    ]
    res = subprocess.run(cmd, check=True, capture_output=True, text=True)
    info = json.loads(res.stdout)
    fmt = info.get("format", {})
    audio_stream = next(
        (s for s in info.get("streams", []) if s.get("codec_name") not in ("theora", "mjpeg", "png")),
        info.get("streams", [{}])[0],
    )
    return {
        "duration": float(fmt.get("duration", 0.0)),
        "size": int(fmt.get("size", 0)),
        "bit_rate": int(fmt.get("bit_rate", 0)) if fmt.get("bit_rate") else 0,
        "codec": audio_stream.get("codec_name"),
        "sample_rate": int(audio_stream.get("sample_rate", 0)),
        "channels": int(audio_stream.get("channels", 0)),
    }


def decode_mono_pcm(path: Path, sr: int = 16000) -> array.array:
    cmd = [
        "ffmpeg", "-v", "error", "-i", str(path),
        "-ac", "1", "-ar", str(sr), "-f", "s16le", "-",
    ]
    raw = subprocess.run(cmd, check=True, capture_output=True).stdout
    samples = array.array("h")
    samples.frombytes(raw)
    return samples


def rms_db_curve(samples: array.array, sr: int = 16000, window_ms: int = 10) -> list[float]:
    win = int(sr * window_ms / 1000)
    db_curve: list[float] = []
    for i in range(0, len(samples) - win + 1, win):
        acc = 0.0
        for s in samples[i : i + win]:
            acc += s * s
        rms = math.sqrt(acc / win) / 32768.0
        db_curve.append(20.0 * math.log10(max(rms, 1e-6)))
    return db_curve


def detect_silence_start(db_curve: list[float], window_ms: int = 10, thresh_db: float = SILENCE_DB) -> float:
    """Return first onset time (sec) where RMS exceeds thresh_db, minus 50ms natural breath."""
    for idx, val in enumerate(db_curve):
        if val > thresh_db:
            onset_sec = idx * (window_ms / 1000.0)
            return max(0.0, onset_sec - PRE_ROLL_SEC)
    return 0.0


def detect_trailing_silence_end(db_curve: list[float], total_dur: float, window_ms: int = 10, thresh_db: float = -50.0) -> float:
    """Return last time (sec) where RMS exceeds thresh_db, plus 0.4s tail cushion."""
    for idx in range(len(db_curve) - 1, -1, -1):
        if db_curve[idx] > thresh_db:
            return min(total_dur, (idx + 1) * (window_ms / 1000.0) + 0.4)
    return total_dur


def estimate_bpm(samples: array.array, sr: int = 16000, min_bpm: float = 65.0, max_bpm: float = 125.0) -> float:
    """Pure-Python onset-envelope autocorrelation BPM estimator (uses full-band + transient flux)."""
    hop = 160  # 10 ms per frame -> 100 Hz envelope
    n_frames = len(samples) // hop
    if n_frames < 500:
        return 0.0

    # Analyze up to 60s from middle to avoid intros/outros
    max_frames = min(n_frames, 6000)
    start_frame = max(0, (n_frames - max_frames) // 2)
    env = []
    for f in range(start_frame, start_frame + max_frames):
        base = f * hop
        acc = 0.0
        for s in samples[base : base + hop]:
            acc += s * s
        env.append(math.sqrt(acc / hop) / 32768.0)

    # Half-wave rectified positive log-energy flux (emphasizes percussion/chord onsets)
    log_env = [math.log(max(v, 1e-5)) for v in env]
    flux = [max(0.0, log_env[i] - log_env[i - 1]) for i in range(1, len(log_env))]
    mean_f = sum(flux) / len(flux)
    flux = [v - mean_f for v in flux]

    fps = sr / hop  # 100.0
    lag_min = int(fps * 60.0 / max_bpm)
    lag_max = int(fps * 60.0 / min_bpm)

    best_lag = lag_min
    best_score = -1e18
    scores = {}
    for lag in range(lag_min, lag_max + 1):
        # Mild harmonic weighting toward 2x and 4x bar lags stabilizes half/double-time ambiguity
        limit = len(flux) - lag
        s1 = 0.0
        for i in range(0, limit, 2):
            s1 += flux[i] * flux[i + lag]
        score = s1 / max(1, limit // 2)
        if lag * 2 < len(flux) - 10:
            limit2 = len(flux) - lag * 2
            s2 = 0.0
            for i in range(0, limit2, 4):
                s2 += flux[i] * flux[i + lag * 2]
            score += 0.35 * (s2 / max(1, limit2 // 4))
        scores[lag] = score
        if score > best_score:
            best_score = score
            best_lag = lag

    # Parabolic interpolation around best_lag for sub-BPM precision
    if lag_min < best_lag < lag_max:
        y0, y1, y2 = scores[best_lag - 1], scores[best_lag], scores[best_lag + 1]
        denom = (y0 - 2 * y1 + y2)
        if abs(denom) > 1e-12:
            delta = 0.5 * (y0 - y2) / denom
            refined_lag = best_lag + max(-0.5, min(0.5, delta))
        else:
            refined_lag = float(best_lag)
    else:
        refined_lag = float(best_lag)

    return round(60.0 * fps / refined_lag, 1)


def choose_phrase_trim_end(db_curve_50ms: list[float], start_sec: float, target_max_sec: float = MAX_KEEP_SEC) -> float:
    """
    If raw track exceeds TRIM_TRIGGER_SEC, pick a natural low-energy phrase dip
    between 90s and target_max_sec after start_sec.
    """
    step = 0.05
    search_start = start_sec + 90.0
    search_end = start_sec + target_max_sec
    i0 = max(0, int(search_start / step))
    i1 = min(len(db_curve_50ms) - 1, int(search_end / step))
    if i1 <= i0:
        return target_max_sec
    # Use 0.5s sliding window average to find a relaxed phrase breath
    win = 10
    best_idx = i1
    best_avg = 1e9
    for i in range(i0, max(i0 + 1, i1 - win)):
        avg = sum(db_curve_50ms[i : i + win]) / win
        if avg < best_avg:
            best_avg = avg
            best_idx = i + win // 2
    return round(best_idx * step - start_sec, 2)


def measure_loudnorm_pass1(path: Path, target_i: float, target_tp: float, target_lra: float) -> dict:
    cmd = [
        "ffmpeg", "-hide_banner", "-nostats", "-i", str(path),
        "-af", f"loudnorm=I={target_i}:TP={target_tp}:LRA={target_lra}:print_format=json",
        "-f", "null", "-",
    ]
    res = subprocess.run(cmd, check=True, capture_output=True, text=True)
    text = res.stderr
    start = text.rfind("{")
    end = text.rfind("}")
    if start == -1 or end == -1:
        raise RuntimeError(f"Failed to parse loudnorm JSON for {path}")
    return json.loads(text[start : end + 1])


def measure_ebur128(path: Path) -> dict:
    cmd = [
        "ffmpeg", "-hide_banner", "-nostats", "-i", str(path),
        "-filter_complex", "ebur128=peak=true",
        "-f", "null", "-",
    ]
    res = subprocess.run(cmd, check=True, capture_output=True, text=True)
    out = res.stderr
    info: dict[str, float] = {}
    for line in out.splitlines():
        s = line.strip()
        if s.startswith("I:") and "LUFS" in s:
            info["lufs"] = float(s.split()[1])
        elif s.startswith("LRA:") and "LU" in s:
            info["lra"] = float(s.split()[1])
        elif s.startswith("Peak:") and "dBFS" in s:
            info["peak_dbfs"] = float(s.split()[1])
    return info


def find_raw_file(slug: str) -> Path:
    for ext in (".wav", ".flac", ".mp3", ".ogg"):
        p = RAW_DIR / f"{slug}_raw{ext}"
        if p.exists():
            return p
    raise FileNotFoundError(f"No raw file found for {slug} in {RAW_DIR}")


def master_track(
    track: dict,
    start_override: float | None = None,
    duration_override: float | None = None,
) -> dict:
    slug = track["slug"]
    raw_path = find_raw_file(slug)
    raw_info = ffprobe_info(raw_path)

    sr = 16000
    samples = decode_mono_pcm(raw_path, sr=sr)
    db_10ms = rms_db_curve(samples, sr=sr, window_ms=10)
    db_50ms = rms_db_curve(samples, sr=sr, window_ms=50)
    measured_bpm = estimate_bpm(samples, sr=sr)

    auto_start = detect_silence_start(db_10ms, window_ms=10, thresh_db=SILENCE_DB)
    start_sec = start_override if start_override is not None else auto_start

    active_end = detect_trailing_silence_end(db_10ms, raw_info["duration"], window_ms=10, thresh_db=-50.0)
    available_dur = max(0.0, active_end - start_sec)

    if duration_override is not None:
        keep_dur = min(duration_override, raw_info["duration"] - start_sec)
        trimmed_for_length = True
    elif available_dur > TRIM_TRIGGER_SEC:
        keep_dur = choose_phrase_trim_end(db_50ms, start_sec, target_max_sec=MAX_KEEP_SEC)
        trimmed_for_length = True
    else:
        keep_dur = available_dur
        trimmed_for_length = False

    fade_start = max(0.0, keep_dur - FADE_OUT_SEC)
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    out_ogg = OUT_DIR / f"{slug}.ogg"

    print(
        f"[{slug}] raw={raw_info['duration']:.2f}s sr={raw_info['sample_rate']}Hz "
        f"est_bpm={measured_bpm} start_trim={start_sec:.3f}s keep_dur={keep_dur:.2f}s "
        f"fade_out={FADE_OUT_SEC:.1f}s (len_trim={trimmed_for_length})",
        flush=True,
    )

    with tempfile.TemporaryDirectory() as tmp:
        tmp_wav = Path(tmp) / "trimmed.wav"
        af_trim = (
            f"atrim=start={start_sec:.4f}:duration={keep_dur:.4f},"
            f"asetpts=PTS-STARTPTS,"
            f"afade=t=in:st=0:d=0.015:curve=qsin,"
            f"afade=t=out:st={fade_start:.4f}:d={FADE_OUT_SEC:.4f}:curve=qsin"
        )
        subprocess.run(
            [
                "ffmpeg", "-y", "-v", "error", "-i", str(raw_path),
                "-af", af_trim,
                "-c:a", "pcm_s24le",
                str(tmp_wav),
            ],
            check=True,
        )

        stats = measure_loudnorm_pass1(tmp_wav, TARGET_LUFS, TARGET_TP, TARGET_LRA)
        ln_filter = (
            f"loudnorm=I={TARGET_LUFS}:TP={TARGET_TP}:LRA={TARGET_LRA}"
            f":measured_I={stats['input_i']}"
            f":measured_TP={stats['input_tp']}"
            f":measured_LRA={stats['input_lra']}"
            f":measured_thresh={stats['input_thresh']}"
            f":offset={stats['target_offset']}"
            f":linear=true"
        )
        subprocess.run(
            [
                "ffmpeg", "-y", "-v", "error", "-i", str(tmp_wav),
                "-af", f"{ln_filter},aresample=44100",
                "-ac", "2",
                "-c:a", "libvorbis", "-q:a", "5",
                str(out_ogg),
            ],
            check=True,
        )

    out_info = ffprobe_info(out_ogg)
    ebur = measure_ebur128(out_ogg)
    out_samples = decode_mono_pcm(out_ogg, sr=sr)
    out_db_50ms = rms_db_curve(out_samples, sr=sr, window_ms=50)
    first_200ms_db = max(out_db_50ms[:4]) if len(out_db_50ms) >= 4 else -60.0
    last_500ms_db = sum(out_db_50ms[-10:]) / max(1, len(out_db_50ms[-10:]))

    meta_path = RAW_DIR / f"{slug}_meta.json"
    reported_text = ""
    if meta_path.exists():
        m = json.loads(meta_path.read_text(encoding="utf-8"))
        texts = m.get("texts") or []
        if texts:
            reported_text = texts[0]

    result = {
        "slug": slug,
        "title": track["title"],
        "target_bpm": track["bpm"],
        "estimated_audio_bpm": measured_bpm,
        "key": track["key"],
        "out_path": str(out_ogg),
        "raw_duration": round(raw_info["duration"], 2),
        "raw_sample_rate": raw_info["sample_rate"],
        "trimmed_start_sec": round(start_sec, 3),
        "trimmed_for_length": trimmed_for_length,
        "fade_out_sec": FADE_OUT_SEC,
        "duration": round(out_info["duration"], 2),
        "size_bytes": out_info["size"],
        "size_mb": round(out_info["size"] / (1024 * 1024), 2),
        "bit_rate_kbps": round(out_info["bit_rate"] / 1000, 1),
        "sample_rate": out_info["sample_rate"],
        "channels": out_info["channels"],
        "codec": out_info["codec"],
        "lufs": ebur.get("lufs"),
        "lra": ebur.get("lra"),
        "peak_dbfs": ebur.get("peak_dbfs"),
        "first_200ms_peak_dbfs": round(first_200ms_db, 1),
        "last_500ms_mean_dbfs": round(last_500ms_db, 1),
        "lyria_meta_header": "\n".join(reported_text.splitlines()[:8]) if reported_text else "",
    }
    print(f"[{slug}] MASTERED: {json.dumps(result, ensure_ascii=False)}", flush=True)
    return result


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--generate-only", action="store_true")
    parser.add_argument("--master-only", action="store_true")
    parser.add_argument("--only", help="Process only one track slug")
    parser.add_argument("--model", default=MODEL_DEFAULT, help="Lyria model ID")
    parser.add_argument("--trim-start", type=float, help="Manual trim start (only with --only)")
    parser.add_argument("--duration", type=float, help="Manual keep duration (only with --only)")
    args = parser.parse_args()

    tracks = [t for t in TRACKS if not args.only or t["slug"] == args.only]
    if not tracks:
        print(f"No matching track for --only={args.only}", file=sys.stderr)
        return 2

    RAW_DIR.mkdir(parents=True, exist_ok=True)
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    if not args.master_only:
        key = load_api_key()
        with concurrent.futures.ThreadPoolExecutor(max_workers=len(tracks)) as pool:
            futs = {pool.submit(generate_track, t, args.model, key): t["slug"] for t in tracks}
            errors = []
            for fut in concurrent.futures.as_completed(futs):
                slug = futs[fut]
                try:
                    fut.result()
                except Exception as e:
                    errors.append(f"{slug}: {sanitize(str(e), key)}")
            if errors:
                print("GENERATION ERRORS:", file=sys.stderr)
                for err in errors:
                    print("  " + err, file=sys.stderr)
                return 1

    if not args.generate_only:
        results = []
        for t in tracks:
            res = master_track(
                t,
                start_override=args.trim_start if args.only else None,
                duration_override=args.duration if args.only else None,
            )
            results.append(res)
        summary_path = SCRATCH_DIR / "lounge_bgm_master_report.json"
        summary_path.write_text(json.dumps(results, indent=2, ensure_ascii=False), encoding="utf-8")
        print(f"Summary written to {summary_path}", flush=True)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
