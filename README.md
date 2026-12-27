# SmartSpeed MPV

Hi everyone! 🚀 I built **SmartSpeed MPV**, a lightweight Lua script for the [MPV video player](https://mpv.io/) that automatically changes movie playback speed based on the timing gaps in a selected external `.srt` subtitle file.

The goal is simple: move through long sections without dialogue more quickly while keeping dialogue easier to follow.

## Features

- 🗣️ **Dialogue speed:** 3×
- ⏩ **Long subtitle gaps:** 6× by default when the gap between subtitles is longer than 5 seconds
- ⏱️ **Dialogue head protection:** switches to 3× one second before a subtitle starts
- ⏱️ **Dialogue tail protection:** keeps 3× for one second after a subtitle ends
- 🎬 **Manual override:** press **B** to enter manual mode at 2×; press **B** again to return to Auto mode
- ⏩ **Manual speed controls:** while in manual mode, use MPV's **[** and **]** keys to adjust speed and **Backspace** to reset to 1×
- 📄 **External subtitles:** uses the selected external `.srt` subtitle track
- ⚡ **Easy to use:** load a video in MPV, then load and select its external `.srt` file
- ⚙️ **Customizable:** change playback speeds and timing windows directly in the Lua script

## How it works

SmartSpeed reads the start and end timestamps from the selected external SRT file. It uses those timestamps to identify dialogue intervals and the gaps between them, then selects the appropriate playback speed.

- Before a subtitle starts, SmartSpeed switches to 3× within the configured head window.
- During a subtitle and its tail window, playback stays at 3×.
- When the gap between subtitles is longer than the configured minimum, playback switches to the silence speed (6× by default).
- Before the next subtitle, playback returns to 3×.

Overlapping subtitle timings are merged so that overlapping intervals are not simply discarded. Playback speed updates are paused while MPV is paused or seeking.

🔗 **GitHub:** https://github.com/krsnask/SmartSpeed-MPV

Feedback, bug reports, and suggestions are welcome! 🙌

---

## Requirements

- [MPV media player](https://mpv.io/installation/)
- An external `.srt` subtitle file
- The SmartSpeed Lua script

> **Important:** SmartSpeed requires a selected external `.srt` subtitle track. Embedded/internal subtitles are not used for timing. A separate `mpv.conf` file is not required.

## Installation on Windows

1. Download `SmartSpeed-MPV-Best.lua`.
2. Press **Win + R**, enter the following path, and press Enter:

   ```text
   %APPDATA%\mpv\scripts
   ```

3. If the `scripts` folder does not exist, create it.
4. Copy `SmartSpeed-MPV-Best.lua` into the `scripts` folder. You can rename it to `smartspeed.lua` if you prefer.
5. Restart MPV.

## Usage

1. Open a video in MPV.
2. Load its external `.srt` subtitle file.
3. Make sure the external SRT track is selected/enabled.
4. SmartSpeed will automatically control playback speed.
5. Press **B** to enter manual mode at 2×. While in manual mode, use **[** and **]** to adjust playback speed or **Backspace** to reset to 1×. Press **B** again to resume Auto mode.

## Customize

Open the Lua file in a text editor and edit the settings near the top:

```lua
local NORMAL_SPEED   = 1.0
local DIALOGUE_SPEED = 3.0
local SILENCE_SPEED  = 6.0
local MANUAL_SPEED   = 2.0

local HEAD_TIME      = 1.0
local TAIL_TIME      = 1.0
local MIN_GAP        = 5.0
local CHECK_INTERVAL = 0.05
```

To use 8× during long subtitle gaps, change `SILENCE_SPEED = 6.0` to `SILENCE_SPEED = 8.0`. Higher playback speeds may cause dropped frames or audio/video glitches depending on the video, codec, and computer.

## Notes

- SmartSpeed uses only the **selected external `.srt` subtitle track**.
- If no external SRT is selected or the file cannot be loaded, playback returns to normal 1× speed.
- MPV's **[**, **]**, and **Backspace** key bindings remain available while manual mode is active.
- No separate `mpv.conf` file is needed. Keep your existing MPV configuration.

## Feedback

Feedback, bug reports, and suggestions are welcome.

GitHub: https://github.com/krsnask/SmartSpeed-MPV
