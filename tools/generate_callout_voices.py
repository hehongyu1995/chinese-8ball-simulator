#!/usr/bin/env python3
"""
Offline Seed Audio generator for Chinese 8-Ball Shot-Callout Announcer voices.
Reads ARK_API_KEY strictly from project .env in memory (never prints/logs it),
creates a single crisp tournament-announcer voice anchor, clones all 11 shot
callout clips via doubao-seed-audio-1-5-261128 (`role: reference_audio`), and
masters clean dry mono Ogg Vorbis files into godot/assets/audio/voice/.
"""

import base64
import concurrent.futures
import json
import math
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ENV_PATH = ROOT / ".env"
OUT_DIR = ROOT / "godot" / "assets" / "audio" / "voice"
SCRATCH = Path(
    "/Users/hehongyu/.t3/userdata/providers/antigravity/"
    "ac0a3dfd6dddb20962cecff6ee5fe65e19d3923be20e52c5ab52ff877f7e4c32/"
    "antigravity-acp/brain/4e5351e2-b1ee-46d1-81e4-b402bacac3fc/scratch"
)
RAW_DIR = SCRATCH / "callout_raw"
ANCHOR_WAV = SCRATCH / "voice_anchor_announcer.wav"

MODEL_ID = "doubao-seed-audio-1-5-261128"
ENDPOINT = "https://ark.cn-beijing.volces.com/api/v3/contents/generations"

ANNOUNCER_ANCHOR_PROMPT = (
    "请你扮演一位专业的中式八球大师赛现场播报员（清爽磁性、充满激情与仪式感的年轻男声，"
    "咬字极其干脆利落、中气十足、语速紧凑有节奏感，像赛车与台球锦标赛的高光播报，"
    "无背景音乐、无杂音、演播室近场干声）。\n"
    "请严格只朗读下面这段台词，不要加任何多余内容：\n"
    "空心入袋！一库翻袋！隔山打牛，漂亮进袋！"
)

CALLOUT_MANIFEST = [
    {
        "id": "callout_clean_swish",
        "mood": "极度干脆爽利、清脆带劲的大师赛高光播报男声，像完美得分提示音一样短促有力",
        "text": "空心入袋！",
    },
    {
        "id": "callout_jaw_kiss",
        "mood": "轻松俏皮又利落的大师赛播报男声，语速明快",
        "text": "擦角进袋！",
    },
    {
        "id": "callout_jaw_rattle",
        "mood": "带点惊险刺激感、干脆爽朗的大师赛播报男声",
        "text": "晃袋险进！",
    },
    {
        "id": "callout_bank",
        "mood": "激动高亢、干脆利落的大师赛高光播报男声",
        "text": "漂亮！一库翻袋！",
    },
    {
        "id": "callout_multi_bank",
        "mood": "震撼惊叹、燃爆全场的大师赛高光播报男声",
        "text": "神迹！折线神球！",
    },
    {
        "id": "callout_combo",
        "mood": "充满爆发力与钦佩感的大师赛高光播报男声",
        "text": "隔山打牛！组合进袋！",
    },
    {
        "id": "callout_carom",
        "mood": "惊喜赞叹、节奏紧凑的大师赛高光播报男声",
        "text": "绝妙折射进袋！",
    },
    {
        "id": "callout_masse",
        "mood": "燃爆全场、极富张力的大师赛高光播报男声",
        "text": "香蕉弧线！神仙扎杆！",
    },
    {
        "id": "callout_break_pot",
        "mood": "豪爽大气、节奏利落的大师赛高光播报男声",
        "text": "暴力开球！炸袋得分！",
    },
    {
        "id": "callout_double",
        "mood": "燃起连击激情、利落铿锵的大师赛高光播报男声",
        "text": "双响炮！一杆两球！",
    },
    {
        "id": "callout_triple",
        "mood": "彻底燃爆、震撼喝彩的大师赛高光播报男声",
        "text": "三连清！一杆三球！",
    },
    {
        "id": "callout_on_fire",
        "mood": "热血沸腾、如NBA巅峰连进火球觉醒般的激昂播报男声，极富爆发力",
        "text": "手感火热！火球模式开启！",
    },
    {
        "id": "callout_unstoppable",
        "mood": "彻底燃爆全场、霸气震撼的巅峰解说男声",
        "text": "无人能挡！蓝焰无双！",
    },
]


def load_api_key() -> str:
    for line in ENV_PATH.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        if k.strip() == "ARK_API_KEY":
            return v.strip().strip('"').strip("'")
    raise RuntimeError("ARK_API_KEY not found in .env")


def master_to_ogg(in_wav: Path, out_ogg: Path) -> float:
    out_ogg.parent.mkdir(parents=True, exist_ok=True)
    # Trim leading/trailing silence tightly so callouts fire instantaneously with zero dead air!
    af = (
        "highpass=f=85,"
        "silenceremove=start_periods=1:start_duration=0.02:start_threshold=-42dB,"
        "areverse,"
        "silenceremove=start_periods=1:start_duration=0.03:start_threshold=-42dB,"
        "areverse,"
        "loudnorm=I=-15.5:TP=-1.5:LRA=9,"
        "apad=pad_dur=0.04"
    )
    subprocess.run(
        [
            "ffmpeg", "-y", "-loglevel", "error",
            "-i", str(in_wav),
            "-af", af,
            "-ac", "1", "-ar", "44100",
            "-c:a", "libvorbis", "-q:a", "5",
            str(out_ogg),
        ],
        check=True,
    )
    probe = subprocess.check_output(
        [
            "ffprobe", "-v", "error",
            "-show_entries", "format=duration",
            "-of", "default=noprint_wrappers=1:nokey=1",
            str(out_ogg),
        ],
        text=True,
    ).strip()
    return float(probe) if probe else 0.0


def ensure_anchor(api_key: str) -> str:
    if not ANCHOR_WAV.exists() or ANCHOR_WAV.stat().st_size < 16000:
        print("Generating clean tournament announcer voice anchor...", flush=True)
        payload = {
            "model": MODEL_ID,
            "content": [{"type": "text", "text": ANNOUNCER_ANCHOR_PROMPT}],
        }
        req = urllib.request.Request(
            ENDPOINT,
            data=json.dumps(payload).encode("utf-8"),
            headers={
                "Authorization": f"Bearer {api_key}",
                "Content-Type": "application/json",
            },
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=120) as resp:
            body = json.loads(resp.read().decode("utf-8"))
        audio_url = body["content"]["audios"][0]["url"]
        raw_tmp = RAW_DIR / "_anchor_raw.wav"
        RAW_DIR.mkdir(parents=True, exist_ok=True)
        urllib.request.urlretrieve(audio_url, raw_tmp)
        subprocess.run(
            [
                "ffmpeg", "-y", "-loglevel", "error",
                "-i", str(raw_tmp),
                "-af", "highpass=f=85,loudnorm=I=-16:TP=-1.5:LRA=9",
                "-ac", "1", "-ar", "24000",
                str(ANCHOR_WAV),
            ],
            check=True,
        )
        print(f"Created announcer anchor: {ANCHOR_WAV.name} ({ANCHOR_WAV.stat().st_size} B)", flush=True)
    b64 = base64.b64encode(ANCHOR_WAV.read_bytes()).decode("ascii")
    return f"data:audio/wav;base64,{b64}"


def generate_one(item: dict, api_key: str, anchor_uri: str, retries: int = 3) -> dict:
    cid = item["id"]
    raw_wav = RAW_DIR / f"{cid}.wav"
    out_ogg = OUT_DIR / f"{cid}.ogg"
    prompt = (
        "请你完全保持参考音频里这位大师赛播报男声的音色、质感与干脆节奏，无背景音乐、无杂音。\n"
        f"语气要求：{item['mood']}。\n"
        f"请严格只播报下面这句短语，不要添加任何多余字句：\n{item['text']}"
    )
    payload = {
        "model": MODEL_ID,
        "content": [
            {"type": "text", "text": prompt},
            {
                "type": "audio_url",
                "role": "reference_audio",
                "audio_url": {"url": anchor_uri},
            },
        ],
    }
    data = json.dumps(payload).encode("utf-8")
    last_err = ""
    for attempt in range(1, retries + 1):
        t0 = time.time()
        try:
            req = urllib.request.Request(
                ENDPOINT,
                data=data,
                headers={
                    "Authorization": f"Bearer {api_key}",
                    "Content-Type": "application/json",
                },
                method="POST",
            )
            with urllib.request.urlopen(req, timeout=120) as resp:
                body = json.loads(resp.read().decode("utf-8"))
            audio_url = body["content"]["audios"][0]["url"]
            RAW_DIR.mkdir(parents=True, exist_ok=True)
            urllib.request.urlretrieve(audio_url, raw_wav)
            ogg_dur = master_to_ogg(raw_wav, out_ogg)
            usage = body.get("usage", {})
            dur_ms = int(usage.get("duration_ms", 0))
            billed_sec = math.ceil(dur_ms / 1000.0) if dur_ms > 0 else math.ceil(ogg_dur)
            print(
                f"[OK] {cid:20s} | ogg={ogg_dur:4.2f}s | billed={billed_sec:2d}s (~¥{billed_sec/60.0:.3f}) | {time.time()-t0:.1f}s",
                flush=True,
            )
            return {"id": cid, "ok": True, "ogg_dur": round(ogg_dur, 2), "billed_sec": billed_sec}
        except Exception as exc:
            last_err = str(exc)
            print(f"[WARN] {cid} attempt {attempt}: {last_err[:150]}", flush=True)
            if attempt < retries:
                time.sleep(2.0 * attempt)
    return {"id": cid, "ok": False, "error": last_err}


def main() -> int:
    api_key = load_api_key()
    anchor_uri = ensure_anchor(api_key)
    results = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        futs = [pool.submit(generate_one, item, api_key, anchor_uri) for item in CALLOUT_MANIFEST]
        for fut in concurrent.futures.as_completed(futs):
            results.append(fut.result())
    ok = [r for r in results if r.get("ok")]
    billed = sum(r.get("billed_sec", 0) for r in ok)
    print(f"\nCALLOUT VOICES DONE: {len(ok)}/{len(CALLOUT_MANIFEST)} | billed={billed}s (~¥{billed/60.0:.2f})", flush=True)
    return 0 if len(ok) == len(CALLOUT_MANIFEST) else 1


if __name__ == "__main__":
    raise SystemExit(main())
