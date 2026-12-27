#!/usr/bin/env python3
"""
Generate and master 3 progressive, loop-ready, instrumental-only dynamic BGM tracks
for Chinese 8-Ball Simulator v1.0.9 using Google's Lyria music generation API.

Security:
- Reads GEMINI_API_KEY strictly from project .env in memory.
- Never prints, logs, or writes the API key anywhere.

Workflow:
- Raw generations & analysis stay in the session scratch directory.
- Mastered 44.1 kHz stereo OGG Vorbis loops are written to godot/assets/audio/music/.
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
RAW_DIR = SCRATCH_DIR / "lyria_raw"

INTERACTIONS_URL = "https://generativelanguage.googleapis.com/v1beta/interactions"
MODELS_PREFERRED = [
    "lyria-4",
    "lyria-3.5",
    "lyria-3-pro-preview",
    "lyria-3-clip-preview",
]

TRACKS = [
    {
        "slug": "bgm_hot_01_heating_up",
        "label": "Tier 1 - Heating Up (2-streak)",
        "bpm": 114,
        "measured_bpm": 112.0,
        "trim_start_sec": 0.258,
        "key": "D minor",
        "target_lufs": -16.0,
        "target_tp": -1.8,
        "target_lra": 8.0,
        "target_loop_sec": 51.4286,  # exact 24 bars at 112 BPM (onset_corr=0.418, zero outro fade)
        "crossfade_sec": 2.1429,     # exact 1 bar at 112 BPM
        "prompt": (
            "100% strictly instrumental modern nu-jazz and acid-jazz groove for a stylish "
            "upscale billiard lounge heating up. NO vocals, NO singing, NO lyrics, NO humming, "
            "NO spoken words, NO choir, NO vocal chops. "
            "Key: D minor. Tempo: 114 BPM. Duration: approximately 75 seconds. "
            "Immediate tight rhythmic groove right from beat 1 at 0:00 — NO slow intro, "
            "NO ambient fade-in, NO solo buildup. "
            "Instrumentation: crisp tight acoustic drum kit pocket with lively brushed snare "
            "ghost notes and swinging hi-hats, funky warm syncopated electric and upright "
            "bassline, silky Fender Rhodes electric piano chord stabs, and a confident, "
            "playful tenor saxophone melody with tasteful rhythmic call-and-response. "
            "Maintain consistent upbeat looping groove energy from start to finish with "
            "no quiet breakdowns, no dramatic silence, and no slow outro. "
            "Clean warm punchy modern studio mix."
        ),
    },
    {
        "slug": "bgm_hot_02_fireball",
        "label": "Tier 2 - Fireball Mode (3-4 streak)",
        "bpm": 122,
        "measured_bpm": 120.0,
        "trim_start_sec": 16.038,    # Section B explosive full-band drop downbeat
        "key": "D minor",
        "target_lufs": -15.5,
        "target_tp": -1.8,
        "target_lra": 8.0,
        "target_loop_sec": 48.0000,  # exact 24 bars at 120 BPM (rms_diff=0.31dB!)
        "crossfade_sec": 2.0000,     # exact 1 bar at 120 BPM
        "prompt": (
            "100% strictly instrumental high-energy electro-swing and acid-jazz funk banger "
            "for an arcade 'On Fire!' billiard highlight streak. NO vocals, NO singing, "
            "NO lyrics, NO humming, NO shouts, NO spoken words, NO choir, NO vocal chops. "
            "Key: D minor. Tempo: 122 BPM. Duration: approximately 75 seconds. "
            "Explosive energetic full-band funk groove immediately from the very first beat "
            "at 0:00 — NO slow intro, NO quiet buildup, NO fade-in. "
            "Instrumentation: punchy driving funk drum kit with tight thumping kick and crisp "
            "snare, blistering bright brass section horn stabs, fiery energetic tenor sax "
            "and muted trumpet lead riffs, pumping groovy analog synth bass, and crispy "
            "syncopated electric rhythm guitar chops. "
            "Keep nonstop exhilarating high-octane danceable momentum throughout with no "
            "quiet breakdowns and no slow outro — built as a seamless loopable peak groove. "
            "Bright, tight, punchy modern studio master."
        ),
    },
    {
        "slug": "bgm_hot_03_blue_supernova",
        "label": "Tier 3 - Blue Supernova (>=5 streak)",
        "bpm": 128,
        "measured_bpm": 130.0,
        "trim_start_sec": 0.000,
        "key": "D minor",
        "target_lufs": -15.0,
        "target_tp": -2.0,
        "target_lra": 8.0,
        "target_loop_sec": 66.4615,  # exact 36 bars at 130 BPM (onset_corr=0.633!)
        "crossfade_sec": 1.8462,     # exact 1 bar at 130 BPM
        "prompt": (
            "100% strictly instrumental cyber-jazz and future funk electronic climax anthem "
            "for an unstoppable god-mode billiard highlight reel. NO vocals, NO singing, "
            "NO lyrics, NO humming, NO chants, NO spoken words, NO choir, NO vocal chops. "
            "Key: D minor. Tempo: 128 BPM. Duration: approximately 75 seconds. "
            "Maximum peak adrenaline full-throttle beat immediately from second 0:00 — "
            "NO ambient intro, NO slow riser intro, NO quiet buildup. "
            "Instrumentation: electrifying fast breakbeat fused with crisp punchy electronic "
            "drums, soaring shimmering neon synth arpeggios, blazing brass stabs interlocked "
            "with screaming electric guitar and jazz-fusion saxophone lead melodies, and a "
            "deep pulsing sub-bass drive with funky octave jumps. "
            "Relentless euphoric peak energy from first beat to last beat with zero silent "
            "drops, zero breakdowns, and no slow outro — ideal for seamless arcade looping. "
            "Wide, crisp, explosive high-definition studio master."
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


def list_available_lyria_models(key: str) -> list[str]:
    req = urllib.request.Request(
        "https://generativelanguage.googleapis.com/v1beta/models?pageSize=200",
        headers={"x-goog-api-key": key},
    )
    with urllib.request.urlopen(req, timeout=30) as resp:
        data = json.loads(resp.read().decode("utf-8"))
    found = []
    for m in data.get("models", []):
        name = m.get("name", "").removeprefix("models/")
        if "lyria" in name.lower():
            found.append(name)
    return found


def pick_model(available: list[str], requested: str | None = None) -> str:
    if requested:
        if requested not in available:
            raise RuntimeError(
                f"Requested model '{requested}' not in available Lyria models: {available}"
            )
        return requested
    for candidate in MODELS_PREFERRED:
        if candidate in available:
            return candidate
    if available:
        return available[0]
    raise RuntimeError("No Lyria models found on this API key.")


def extract_audio_from_response(data: dict) -> tuple[bytes | None, str | None, list[str]]:
    audio_bytes = None
    mime_type = None
    texts: list[str] = []

    # Interactions API shape: steps -> model_output -> content[]
    for step in data.get("steps", []) or []:
        if step.get("type") == "model_output":
            for block in step.get("content", []) or []:
                btype = block.get("type")
                if btype == "audio" and block.get("data") and audio_bytes is None:
                    audio_bytes = base64.b64decode(block["data"])
                    mime_type = block.get("mime_type") or block.get("mimeType")
                elif btype == "text" and block.get("text"):
                    texts.append(block["text"])

    # Alternate Interactions API shape: outputs[]
    if audio_bytes is None:
        for out in data.get("outputs", []) or []:
            otype = out.get("type")
            if otype == "audio" and out.get("data"):
                audio_bytes = base64.b64decode(out["data"])
                mime_type = out.get("mime_type") or out.get("mimeType")
            elif otype == "text" and out.get("text"):
                texts.append(out["text"])

    # generateContent shape: candidates[].content.parts[]
    if audio_bytes is None:
        for cand in data.get("candidates", []) or []:
            for part in (cand.get("content", {}) or {}).get("parts", []) or []:
                inline = part.get("inlineData") or part.get("inline_data")
                if inline and inline.get("data") and audio_bytes is None:
                    mt = inline.get("mimeType") or inline.get("mime_type") or ""
                    if "audio" in mt or not mime_type:
                        audio_bytes = base64.b64decode(inline["data"])
                        mime_type = mt or "audio/mpeg"
                elif part.get("text"):
                    texts.append(part["text"])

    return audio_bytes, mime_type, texts


def mime_to_ext(mime_type: str | None) -> str:
    if not mime_type:
        return ".mp3"
    mt = mime_type.lower()
    if "wav" in mt:
        return ".wav"
    if "ogg" in mt:
        return ".ogg"
    if "flac" in mt:
        return ".flac"
    return ".mp3"


def post_json(url: str, payload: dict, key: str, extra_headers: dict | None = None, timeout: int = 360) -> dict:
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

    attempts = [
        (
            "interactions+wav+rev",
            INTERACTIONS_URL,
            {
                "model": model,
                "input": track["prompt"],
                "response_format": {"type": "audio", "mime_type": "audio/wav"},
            },
            {"Api-Revision": "2026-05-20"},
        ),
        (
            "interactions+wav",
            INTERACTIONS_URL,
            {
                "model": model,
                "input": track["prompt"],
                "response_format": {"type": "audio", "mime_type": "audio/wav"},
            },
            {},
        ),
        (
            "interactions+default",
            INTERACTIONS_URL,
            {
                "model": model,
                "input": track["prompt"],
            },
            {},
        ),
        (
            "generateContent",
            f"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent",
            {
                "contents": [{"parts": [{"text": track["prompt"]}]}],
            },
            {},
        ),
    ]

    last_err = None
    for label, url, payload, headers in attempts:
        try:
            data = post_json(url, payload, key, extra_headers=headers, timeout=360)
            audio_bytes, mime_type, texts = extract_audio_from_response(data)
            if not audio_bytes:
                # Save sanitized JSON keys for inspection
                keys_info = list(data.keys())
                raise RuntimeError(
                    f"No audio bytes found in response ({label}); top keys={keys_info}"
                )
            ext = mime_to_ext(mime_type)
            raw_path = RAW_DIR / f"{slug}_raw{ext}"
            raw_path.write_bytes(audio_bytes)
            meta_path = RAW_DIR / f"{slug}_meta.json"
            meta = {
                "slug": slug,
                "model": model,
                "endpoint_mode": label,
                "mime_type": mime_type,
                "raw_path": str(raw_path),
                "raw_bytes": len(audio_bytes),
                "texts": texts,
            }
            meta_path.write_text(json.dumps(meta, indent=2, ensure_ascii=False), encoding="utf-8")
            print(
                f"[{slug}] OK via {label}: {raw_path.name} ({len(audio_bytes)/1024:.1f} KB, {mime_type})",
                flush=True,
            )
            return meta
        except urllib.error.HTTPError as e:
            err_body = sanitize(e.read().decode("utf-8", "replace"), key)
            last_err = f"HTTP {e.code} {e.reason} ({label}): {err_body[:600]}"
            print(f"[{slug}] Attempt {label} failed: {last_err}", flush=True)
            # Fail fast on auth/billing/quota/permission errors
            if e.code in (401, 403, 429):
                raise RuntimeError(last_err) from None
            # Only retry next schema on 400/404 format mismatch
            if e.code not in (400, 404, 422):
                raise RuntimeError(last_err) from None
            if "billing" in err_body.lower() or "quota" in err_body.lower():
                raise RuntimeError(last_err) from None
        except Exception as e:
            last_err = sanitize(f"{type(e).__name__} ({label}): {e}", key)
            print(f"[{slug}] Attempt {label} error: {last_err}", flush=True)
            if "No audio bytes" in last_err:
                raise RuntimeError(last_err) from None
    raise RuntimeError(f"[{slug}] All attempts failed. Last error: {last_err}")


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


def analyze_rms_envelope(path: Path, window_ms: int = 50) -> tuple[list[float], float]:
    """Decode to mono 16kHz s16le PCM and return RMS envelope in dBFS per window."""
    sr = 16000
    cmd = [
        "ffmpeg", "-v", "error", "-i", str(path),
        "-ac", "1", "-ar", str(sr), "-f", "s16le", "-",
    ]
    raw = subprocess.run(cmd, check=True, capture_output=True).stdout
    samples = array.array("h")
    samples.frombytes(raw)
    win = int(sr * window_ms / 1000)
    db_curve: list[float] = []
    for i in range(0, len(samples) - win + 1, win):
        chunk = samples[i : i + win]
        acc = 0.0
        for s in chunk:
            acc += s * s
        rms = math.sqrt(acc / win) / 32768.0
        db = 20.0 * math.log10(max(rms, 1e-6))
        db_curve.append(db)
    total_dur = len(samples) / sr
    return db_curve, total_dur


def detect_beat_onset(db_curve: list[float], window_ms: int = 50) -> tuple[float, float]:
    """
    Find the first time the track reaches sustained energetic level (within 8 dB of median),
    so any quiet ambient intro is trimmed right to the opening beat.
    Returns (onset_sec, median_db).
    """
    if not db_curve:
        return 0.0, -60.0
    # Use upper-middle energy to represent groove level (ignore silent intro/outro)
    sorted_db = sorted(db_curve)
    groove_db = sorted_db[int(len(sorted_db) * 0.6)]
    thresh_db = groove_db - 8.0
    for idx, val in enumerate(db_curve):
        if val >= thresh_db:
            # Verify sustained (next 2 windows also reasonably hot or at least 1 strong transient)
            look = db_curve[idx : idx + 4]
            if sum(1 for v in look if v >= thresh_db - 3.0) >= 2:
                # Step slightly back to preserve initial attack transient (1 window = 50ms)
                onset_idx = max(0, idx - 1)
                return onset_idx * (window_ms / 1000.0), groove_db
    return 0.0, groove_db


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
    info = {}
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


def master_track(track: dict, start_override: float | None = None, duration_override: float | None = None) -> dict:
    slug = track["slug"]
    raw_path = find_raw_file(slug)
    raw_info = ffprobe_info(raw_path)

    window_ms = 50
    db_curve, _ = analyze_rms_envelope(raw_path, window_ms=window_ms)
    auto_onset, groove_db = detect_beat_onset(db_curve, window_ms=window_ms)
    # Prefer curated beat-locked start if present; otherwise auto-detect opening beat
    if start_override is not None:
        start_sec = start_override
    elif "trim_start_sec" in track:
        start_sec = track["trim_start_sec"]
    else:
        start_sec = 0.0 if auto_onset < 0.12 else max(0.0, auto_onset - 0.03)

    # Choose clean loop length snapped to exact measured bar duration (1 bar = 4 * 60 / bpm)
    eff_bpm = track.get("measured_bpm", track["bpm"])
    bar_sec = 4.0 * 60.0 / eff_bpm
    xfade_sec = track["crossfade_sec"]  # 1 bar seamless crossfade
    usable_dur = raw_info["duration"] - start_sec

    if duration_override is not None:
        final_loop_sec = duration_override
    elif start_sec + track["target_loop_sec"] + xfade_sec <= raw_info["duration"] - 0.05:
        final_loop_sec = round(track["target_loop_sec"], 4)
    else:
        desired = track["target_loop_sec"]
        # Need raw segment of length final_loop_sec + xfade_sec so tail overlaps cleanly into head
        # Reserve up to 1.5s from raw end if track naturally fades out in the last seconds
        # Inspect tail RMS curve to find last energetic window
        tail_cutoff = raw_info["duration"]
        for i in range(len(db_curve) - 1, 0, -1):
            if db_curve[i] >= groove_db - 9.0:
                tail_cutoff = min(raw_info["duration"], (i + 1) * (window_ms / 1000.0))
                break
        max_energetic_seg = max(0.0, tail_cutoff - start_sec)
        max_final = max_energetic_seg - xfade_sec
        bars = max(16, int(min(desired, max_final) // bar_sec))
        # Clamp strictly within 45–75s if raw allows
        while bars * bar_sec > 74.0 and bars > 16:
            bars -= 1
        final_loop_sec = round(bars * bar_sec, 4)

    seg_dur = final_loop_sec + xfade_sec
    if start_sec + seg_dur > usable_dur + start_sec:
        # Clamp gently
        seg_dur = raw_info["duration"] - start_sec
        final_loop_sec = seg_dur - xfade_sec

    print(
        f"[{slug}] raw={raw_info['duration']:.2f}s sr={raw_info['sample_rate']}Hz "
        f"auto_onset={auto_onset:.2f}s groove={groove_db:.1f}dBFS -> "
        f"trim_start={start_sec:.2f}s seg={seg_dur:.2f}s loop={final_loop_sec:.2f}s xfade={xfade_sec:.3f}s",
        flush=True,
    )

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    out_ogg = OUT_DIR / f"{slug}.ogg"

    with tempfile.TemporaryDirectory() as tmp:
        tmp_dir = Path(tmp)
        loop_wav = tmp_dir / "loop.wav"

        # Build seamless loop:
        # Take [start_sec .. start_sec + final_loop_sec + xfade_sec]:
        # Split into:
        #   head  = [0 .. xfade_sec]
        #   body  = [xfade_sec .. final_loop_sec]
        #   tail  = [final_loop_sec .. final_loop_sec + xfade_sec]
        # Mix tail (fading out) + head (fading in) with equal-power qsin curves using amix
        # so the seam has exact length xfade_sec to the single sample (avoiding acrossfade quirks).
        # Result has exact length final_loop_sec (exact integer bar count) and wraps invisibly!
        fc = (
            f"[0:a]atrim=start={start_sec:.4f}:duration={seg_dur:.4f},asetpts=PTS-STARTPTS,"
            f"aresample=48000,asplit=3[s1][s2][s3];"
            f"[s1]atrim=start=0:duration={xfade_sec:.4f},asetpts=PTS-STARTPTS,"
            f"afade=t=in:st=0:d={xfade_sec:.4f}:curve=qsin[head];"
            f"[s2]atrim=start={xfade_sec:.4f}:duration={final_loop_sec - xfade_sec:.4f},asetpts=PTS-STARTPTS[body];"
            f"[s3]atrim=start={final_loop_sec:.4f}:duration={xfade_sec:.4f},asetpts=PTS-STARTPTS,"
            f"afade=t=out:st=0:d={xfade_sec:.4f}:curve=qsin[tail];"
            f"[tail][head]amix=inputs=2:duration=shortest:normalize=0,asetpts=PTS-STARTPTS[seam];"
            f"[seam][body]concat=n=2:v=0:a=1[out]"
        )
        subprocess.run(
            [
                "ffmpeg", "-y", "-v", "error", "-i", str(raw_path),
                "-filter_complex", fc,
                "-map", "[out]",
                "-c:a", "pcm_s24le",
                str(loop_wav),
            ],
            check=True,
        )

        # Two-pass loudnorm targeting track LUFS
        ti = track["target_lufs"]
        tp = track["target_tp"]
        tlra = track["target_lra"]
        stats = measure_loudnorm_pass1(loop_wav, ti, tp, tlra)

        ln_filter = (
            f"loudnorm=I={ti}:TP={tp}:LRA={tlra}"
            f":measured_I={stats['input_i']}"
            f":measured_TP={stats['input_tp']}"
            f":measured_LRA={stats['input_lra']}"
            f":measured_thresh={stats['input_thresh']}"
            f":offset={stats['target_offset']}"
            f":linear=true"
        )
        subprocess.run(
            [
                "ffmpeg", "-y", "-v", "error", "-i", str(loop_wav),
                "-af", f"{ln_filter},aresample=44100",
                "-ac", "2",
                "-c:a", "libvorbis", "-q:a", "5",
                str(out_ogg),
            ],
            check=True,
        )

    out_info = ffprobe_info(out_ogg)
    ebur = measure_ebur128(out_ogg)
    out_env, _ = analyze_rms_envelope(out_ogg, window_ms=50)
    first_150ms_db = max(out_env[:3]) if len(out_env) >= 3 else -60.0
    mean_db = sum(out_env) / len(out_env) if out_env else -60.0
    first_sec_db = sum(out_env[:20]) / max(1, len(out_env[:20]))
    last_sec_db = sum(out_env[-20:]) / max(1, len(out_env[-20:]))

    result = {
        "slug": slug,
        "label": track["label"],
        "bpm": track["bpm"],
        "out_path": str(out_ogg),
        "raw_duration": round(raw_info["duration"], 2),
        "raw_sample_rate": raw_info["sample_rate"],
        "trimmed_start_sec": round(start_sec, 3),
        "auto_onset_sec": round(auto_onset, 3),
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
        "first_150ms_peak_dbfs": round(first_150ms_db, 1),
        "first_1s_mean_dbfs": round(first_sec_db, 1),
        "last_1s_mean_dbfs": round(last_sec_db, 1),
        "overall_mean_dbfs": round(mean_db, 1),
    }
    print(f"[{slug}] MASTERED: {json.dumps(result)}", flush=True)
    return result


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--generate-only", action="store_true")
    parser.add_argument("--master-only", action="store_true")
    parser.add_argument("--only", help="Process only one track slug")
    parser.add_argument("--model", help="Force specific Lyria model ID")
    parser.add_argument("--trim-start", type=float, help="Manual trim start (only with --only)")
    parser.add_argument("--loop-duration", type=float, help="Manual final loop duration (only with --only)")
    args = parser.parse_args()

    tracks = [t for t in TRACKS if not args.only or t["slug"] == args.only]
    if not tracks:
        print(f"No matching track for --only={args.only}", file=sys.stderr)
        return 2

    RAW_DIR.mkdir(parents=True, exist_ok=True)
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    if not args.master_only:
        key = load_api_key()
        try:
            available = list_available_lyria_models(key)
            model = pick_model(available, args.model)
            print(f"Available Lyria models: {available}", flush=True)
            print(f"Selected model: {model}", flush=True)
        except urllib.error.HTTPError as e:
            body = sanitize(e.read().decode("utf-8", "replace"), key)
            print(f"Model listing failed: HTTP {e.code} {e.reason}: {body[:500]}", file=sys.stderr)
            return 1

        # Generate in parallel to save wall-clock time
        with concurrent.futures.ThreadPoolExecutor(max_workers=len(tracks)) as pool:
            futs = {pool.submit(generate_track, t, model, key): t["slug"] for t in tracks}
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
                duration_override=args.loop_duration if args.only else None,
            )
            results.append(res)
        summary_path = SCRATCH_DIR / "dynamic_bgm_master_report.json"
        summary_path.write_text(json.dumps(results, indent=2), encoding="utf-8")
        print(f"Summary written to {summary_path}", flush=True)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
