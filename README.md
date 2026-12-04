# NOTHING//ANIME

Cross-platform anime & video player built with **Flutter** and **`media_kit` (`libmpv`)** in a **Nothing OS** aesthetic.

## Features

- **Nothing OS Aesthetic**: Pure OLED black, dotted-matrix canvas, tabular monospace telemetry, and crimson (`#D71921`) accents.
- **Instant ASCII ↔ Video Switching**: Toggle live GPU GLSL ASCII rendering (`OFF` → `ASCII MONO` → `ASCII COLOR`) without interrupting playback or audio sync.
- **Real-time Anime4K GLSL Upscaling**: Presets (`OFF`, `ECO`, `BALANCED`, `ULTRA`) tuned for both desktop GPUs and mobile devices (e.g., 1.5K displays / Snapdragon 7s Gen 3).
- **Local Library & Direct Streams**: Index local video folders (`.mkv`, `.mp4`, `.webm`, etc.) with natural episode sorting, resume timestamps, or play direct `.m3u8`/HTTP/Jellyfin stream URLs.
- **AniList Metadata Catalog**: Browse trending anime and search titles via the official AniList GraphQL API.

## Player Hotkeys (Desktop)

| Key | Action |
| --- | --- |
| `A` | Cycle ASCII shader (`OFF` / `MONO` / `COLOR`) |
| `U` | Cycle Anime4K preset (`OFF` / `ECO` / `BALANCED` / `ULTRA`) |
| `Space` | Play / Pause |
| `S` | `+85s` Opening Skip |
| `Left` / `Right` | Seek `-10s` / `+10s` |
| `F` | Toggle Fullscreen |
| `M` | Mute / Unmute |

## Arch Linux Dependencies

```bash
sudo pacman -S --needed base-devel clang cmake ninja pkgconf gtk3 xz mpv libepoxy git
```

## Run Locally

```bash
flutter pub get
flutter run -d linux
```

## Credits

- [media_kit](https://github.com/media-kit/media-kit) (`libmpv`)
- [Anime4K](https://github.com/bloc97/Anime4K) GLSL shaders (MIT License)
