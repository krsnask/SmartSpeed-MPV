```markdown
# SmartSpeed MPV

A lightweight Lua script for [mpv](https://mpv.io/) that automatically changes playback speed based on the timing gaps in an external `.srt` subtitle file.

- 🗣️ **Dialogue speed:** 3×
- ⏩ **Long subtitle gaps (no dialogue):** 8×
- 🎬 **Manual override:** Press `B` to toggle 2× speed; use `[` / `]` to adjust manual speed when action scenes; `Backspace` for 1×
- ⚡ **Smooth transitions:** Guarded against seeks, pauses, cache stalls, and rapid speed flapping
- ⚙️ **Customizable:** Speeds and timing windows can be changed directly in `smart_speed.lua`

---

## How it works

The script reads timestamps from the currently selected **external `.srt`** subtitle track and calculates the gaps between subtitles:

- Active dialogue / head & tail protection → **3×**
- Gaps longer than 5 seconds → **8×**
- Manual `B` mode → **2×** (adjustable)

The goal is simple: skip dead air at high speed while keeping dialogue comfortable to read and follow.

---

## Requirements

- [mpv media player](https://mpv.io/installation/)
- **Windows (recommended):** Latest 64-bit build from [zhongfly/mpv-winbuild Releases](https://github.com/zhongfly/mpv-winbuild/releases) — download `mpv-x86_64-*.7z`
- An **external `.srt`** subtitle file
- `smart_speed.lua`
- `mpv.conf` (included in this repo)

> [!IMPORTANT]
> Embedded/internal subtitles inside the video file are **not supported**. The selected subtitle track must be an external `.srt` file.

---

## Installation (Windows)

### 0. Get the recommended mpv build
For smooth 8× playback without stuttering, use the latest development build:
1. Go to **[zhongfly/mpv-winbuild Releases](https://github.com/zhongfly/mpv-winbuild/releases)**.
2. Under the latest release, download **`mpv-x86_64-*.7z`** (for 64-bit Windows).
3. Extract it and use that `mpv.exe`.

### 1. Install `smart_speed.lua`
1. Download `smart_speed.lua` from this repo.
2. Press `Win + R`, paste the path below, and press Enter:

   ```text
   %APPDATA%\mpv\scripts
   ```

3. Create the `scripts` folder if it does not exist.
4. Copy `smart_speed.lua` into it.
5. Make sure the file is named `smart_speed.lua` (not `smart_speed.lua.txt`).

Final path:

```text
C:\Users\YourName\AppData\Roaming\mpv\scripts\smart_speed.lua
```

### 2. Install `mpv.conf`
Copy the included `mpv.conf` into:

```text
C:\Users\YourName\AppData\Roaming\mpv\mpv.conf
```

Recommended contents:

```ini
# Cache — prevents 8x buffer underrun / stutter
demuxer-max-bytes=200M
demuxer-max-back-bytes=50M
demuxer-readahead-secs=60

# Smooth speed changes with normal voice pitch
audio-pitch-correction=yes
af=scaletempo2
audio-buffer=0.1
video-sync=audio
```

> Do **not** use `audio-pitch-correction=no` — that causes high-pitched voices at 3× / 8×.

---

## Installation (Linux / macOS)

Copy files to:

```text
~/.config/mpv/mpv.conf
~/.config/mpv/scripts/smart_speed.lua
```

Restart mpv after installing.

---

## Subtitle setup

You do **not** need to drag-and-drop the `.srt` every time if it is already next to the video or loaded in mpv.

### Option A — Automatic (recommended)
Place the video and `.srt` in the same folder with the **same base name**:

```text
Movie.mkv
Movie.srt
```

Open `Movie.mkv` in mpv. The `.srt` loads automatically — just confirm the **external `.srt` track** is selected.

### Option B — Select the subtitle track manually
If the `.srt` is already in the folder or loaded in mpv:

1. Open the video in mpv.
2. Right-click → **Subtitle**, or open the subtitle track menu (`Ctrl + Shift + S` / cycle with `j`).
3. Select the **external `.srt` track**.

SmartSpeed automatically follows whichever external `.srt` track is currently selected. **No drag-and-drop required.**

---

## Usage

1. Open the video in mpv.
2. Make sure the **external `.srt` subtitle track** is selected.
3. SmartSpeed starts automatically.

| Condition | Speed |
| --- | ---: |
| Dialogue / active subtitle | 3× |
| Head protection (`1.5s` before subtitle) | 3× |
| Tail protection (`1.0s` after subtitle) | 3× |
| Subtitle gap longer than `5s` | 8× |
| Manual mode (`B`) | 2× |
| Manual adjust (`[` / `]`) | 0.5× – 16× |
| Backspace | 1× |
| No external `.srt` selected | 1× |

---

## Controls

| Key | Action |
| --- | --- |
| `B` | Toggle manual 2× mode ON / OFF |
| `]` | Enter manual mode and increase speed by `0.5×` |
| `[` | Enter manual mode and decrease speed by `0.5×` |
| `Backspace` | Manual mode at `1×` |

Press `B` again to return to automatic SmartSpeed.

---

## Configuration

Edit the values near the top of `smart_speed.lua`:

```lua
local NORMAL_SPEED      = 1.0
local DIALOGUE_SPEED    = 3.0
local SILENCE_SPEED     = 8.0   -- use 6.0 if your system stutters at 8x
local MANUAL_SPEED      = 2.0

local HEAD_TIME         = 1.5   -- 3x starts this many sec before subtitle
local TAIL_TIME         = 1.0   -- 3x holds this many sec after subtitle
local MIN_GAP           = 5.0   -- silence speed only if full gap > this
local CHECK_INTERVAL    = 0.02
```

| Setting | Purpose |
| --- | --- |
| `NORMAL_SPEED` | Speed when no external SRT is selected |
| `DIALOGUE_SPEED` | Speed during dialogue |
| `SILENCE_SPEED` | Speed during long subtitle gaps |
| `MANUAL_SPEED` | Default speed for `B` manual toggle |
| `HEAD_TIME` | Seconds before a subtitle to switch to dialogue speed |
| `TAIL_TIME` | Seconds after a subtitle to keep dialogue speed |
| `MIN_GAP` | Minimum full gap required to use silence speed |
| `CHECK_INTERVAL` | How often playback position is checked |

---

## Troubleshooting

### Playback stays at 1×
- Confirm an **external `.srt`** track is selected.
- Verify the subtitle file contains valid SRT timestamps.
- Make sure the file ends in `.srt`, not `.txt` or `.ass`.
- Restart mpv after changing scripts or config.

### 8× stutters or freezes briefly
- Use the included `mpv.conf` (cache settings are essential for 8×).
- Update mpv to the latest build from **[zhongfly/mpv-winbuild Releases](https://github.com/zhongfly/mpv-winbuild/releases)**.
- If needed, lower `SILENCE_SPEED` in `smart_speed.lua` from `8.0` to `6.0`.

### Voices sound high-pitched
- In `mpv.conf`, ensure:
  ```ini
  audio-pitch-correction=yes
  af=scaletempo2
  ```
- Remove any `audio-pitch-correction=no` line.

### Manual speed keys don’t work
- Press `B` first to enter manual mode, or use `[` / `]` / `Backspace` directly.
- Check `input.conf` for conflicting key bindings.

### Speed changes at the wrong time
- The script follows subtitle timestamps. Use an `.srt` that matches your video release.

---

## Notes

- Subtitle gaps are treated as silence; the script does not analyse audio.
- Action scenes without subtitles may play at 8× use B for 2×.
- Embedded subtitles are ignored by design; only external `.srt` tracks are supported.
- SmartSpeed resets to `1×` when playback ends or no external `.srt` is selected.

---

## Project

GitHub: [krsnask/SmartSpeed-MPV](https://github.com/krsnask/SmartSpeed-MPV)
```
