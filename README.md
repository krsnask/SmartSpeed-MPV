# SmartSpeed MPV
Hi everyone 🚀 Built SmartSpeed MPV — a lightweight Lua script for the MPV
video player that automatically changes playback speed for movies based on
the timing gaps in a selected external .srt subtitle file.

## Features
- 🗣️ Dialogue speed: **3×**
- ⏩ Long subtitle gaps (no dialogue): **8×**
- 🎬 Manual override: press **B** to toggle **2×** speed; use **[** / **]**
  to fine-tune manual speed, **Backspace** for 1×
- 📄 External subtitles: supports `.srt` subtitle files
- ⚡ Easy to use: drag and drop the video and `.srt` files into MPV
- ⚙️ Customizable: playback speeds and timing windows can be changed
  directly in the Lua script

## How it works
The script reads the timestamps from the selected external SRT subtitle
track and uses the timing gaps between subtitles to automatically adjust
playback speed.

The goal is simple: reduce time spent watching sections with no dialogue
while keeping dialogue comfortable to follow.

🔗 GitHub: https://github.com/krsnask/SmartSpeed-MPV

Feedback and suggestions are welcome! 🙌

---

SmartSpeed MPV is a lightweight Lua script for [mpv](https://mpv.io/) that
automatically changes playback speed using the timing gaps in a selected
external `.srt` subtitle file.

- Dialogue speed: **3×**
- Long subtitle gaps (no dialogue): **8×**
- Manual override: **B** toggles **2×** speed; **[** / **]** adjust the
  manual speed in 0.5× steps; **Backspace** sets 1×
- Smooth transitions: speed changes are guarded against seeking, pausing,
  and rapid flapping, so mpv never stalls during speed changes

> [!IMPORTANT]
> Requires an **external `.srt` subtitle track**. Embedded/internal
> subtitles are not supported.

## Requirements
- [mpv media player](https://mpv.io/installation/)
- An external `.srt` subtitle file
- The SmartSpeed Lua script
- `mpv.conf` (recommended, see below)

## Installation on Windows
1. Download the Lua script.
2. Rename it to `smart_speed.lua`.
3. Press `Win + R`, paste the following path, and press Enter:

   ```text
   %APPDATA%\mpv\scripts
