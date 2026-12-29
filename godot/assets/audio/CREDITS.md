# Billiard Audio Assets — Credits & Licenses

All sampled billiard audio clips in this directory are derived from **Creative Commons 0 (CC0 / Public Domain)** recordings from Freesound.org, trimmed, EQ-cleaned, and normalized for real-time velocity-layered playback:

- `ball_hit_hard_1.wav`: Derived from *"billiard ball clack"* by **Za-Games** (Freesound #539854, CC0 1.0)
- `ball_hit_hard_2.wav`, `ball_hit_med_1.wav`, `ball_hit_med_2.wav`, `ball_hit_soft_1.wav`, `ball_hit_soft_2.wav`: Derived from *"Billiard Ball percussive hits.wav"* by **Cymeon** (Freesound #245397, CC0 1.0)
- `ball_hit_med_3.wav`: Derived from *"BILLIARD pool shots- CsG.wav"* by **csaszi** (Freesound #350918, CC0 1.0)
- `cue_strike_1.wav`, `cue_strike_2.wav`: Derived from *"SPRTIndor_Billiards Cue Strike x 3"* by **harrisonlace** (Freesound #886454, CC0 1.0)
- `cue_strike_3.wav`, `cue_strike_hard.wav`, `cushion_1.wav`, `cushion_2.wav`, `cushion_3.wav`, `jaw_hit_1.wav`, `jaw_hit_2.wav`: Derived from *"S02-22 Billiards cue stick hits ball.wav"* by **craigsmith** (Freesound #675330, CC0 1.0)
- `pocket_drop_1.wav`: Derived from *"B_1 pool ball falling.wav"* by **Yarmonics** (Freesound #441857, CC0 1.0)
- `pocket_drop_2.wav`, `pocket_drop_3.wav`: Derived from *"Potting snooker balls.mp3"* by **Caitlin_100** (Freesound #365525, CC0 1.0)
- `cloth_roll_loop.wav`: Procedurally generated seamless slate-backed wool cloth rolling bed (CC0 / project original).

## Original Soundtrack (`music/`)

All background music tracks in `godot/assets/audio/music/` form a unified **D-Minor Original Soundtrack** (44.1 kHz stereo Ogg Vorbis; instrumental in-match tracks + Chinese vocal lobby themes), generated via Google's **`lyria-4`** API (`tools/generate_lounge_bgm.py` and `tools/generate_dynamic_bgm.py`) and studio-mastered with FFmpeg two-pass linear loudnorm:

### Lobby Vocal Themes — Main Menu Jukebox Rotation (`-16.2 LUFS`)

- `music/bgm_lobby_01_jianghu.ogg`: *"一杆惊江湖 · 国风江湖说唱"* (D minor, `164.26s`, `-16.2 LUFS`) — Project original (Google `lyria-4`)
- `music/bgm_lobby_02_memphis.ogg`: *"八方清台 · 岭南孟菲斯"* (D minor, `165.20s`, `-16.2 LUFS`) — Project original (Google `lyria-4`)

### Tier 0 — Lounge Jazz Rotation (`-16.8 LUFS`, `2.2s` fade-out tail)

- `music/bgm_01_velvet_break.ogg`: *"Velvet Break"* (82 BPM, D minor) — Project original (Google `lyria-4`)
- `music/bgm_02_chalk_and_amber.ogg`: *"Chalk & Amber"* (88 BPM, D minor) — Project original (Google `lyria-4`)
- `music/bgm_03_rosewood_smoke.ogg`: *"Rosewood Smoke"* (92 BPM, D minor) — Project original (Google `lyria-4`)
- `music/bgm_04_neon_cushion.ogg`: *"Neon Cushion"* (98 BPM, D minor) — Project original (Google `lyria-4`)

### Tiers 1–3 — Hot-Hand Dynamic BGM Loops (Seamless bar-locked)

- `music/bgm_hot_01_heating_up.ogg`: *"Midnight Break"* (112 BPM, D minor, `-16.0 LUFS`) — Project original (Google `lyria-4`)
- `music/bgm_hot_02_fireball.ogg`: *"Cue Ball Blitz"* (120 BPM, D minor, `-15.6 LUFS`) — Project original (Google `lyria-4`)
- `music/bgm_hot_03_blue_supernova.ogg`: *"Neon Breakout"* (130 BPM, D minor, `-15.0 LUFS`) — Project original (Google `lyria-4`)
