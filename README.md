# NOTHING//ANIME

Cross-platform anime & video player built with **Flutter** and **`media_kit` (`libmpv`)** in a **Nothing OS** aesthetic.

## Features

- **Nothing OS Aesthetic**: Pure OLED black, dotted-matrix canvas, tabular monospace telemetry, and crimson (`#D71921`) accents.
- **Multi-Source Anime Catalog (AniLibria + AnimeVost)**: Search across both sources simultaneously (`ALL`) or browse individually (`ANILIBRIA` 1080p HLS with genre/type/ongoing filters & OP/ED skip; `ANIMEVOST` huge Russian-dubbed archive including Re:Zero & classics with direct 720p/480p MP4 streams), with smart query normalization (`Re:Zero` / `резеро`), quality switching, auto-next episode, and per-episode resume progress.
- **Instant ASCII ↔ Video Switching**: Toggle live GPU GLSL ASCII rendering (`OFF` → `ASCII MONO` → `ASCII COLOR`) without interrupting playback or audio sync.
- **Real-time Anime4K GLSL Upscaling**: Presets (`OFF`, `ECO`, `BALANCED`, `ULTRA`) tuned for both desktop GPUs and mobile devices (e.g., 1.5K displays / Snapdragon 7s Gen 3).
- **Local Library & Direct Streams**: Index local video folders (`.mkv`, `.mp4`, `.webm`, etc.) with natural episode sorting, resume timestamps, or play direct `.m3u8`/HTTP/Jellyfin stream URLs.

## Player Hotkeys (Desktop)

| Key | Action |
| --- | --- |
| `A` | Cycle ASCII shader (`OFF` / `MONO` / `COLOR`) |
| `U` | Cycle Anime4K preset (`OFF` / `ECO` / `BALANCED` / `ULTRA`) |
| `Q` | Cycle HLS quality (`1080P` / `720P` / `480P`) |
| `N` / `P` | Next / Previous episode |
| `Space` | Play / Pause |
| `S` | Smart Skip OP / `+85s` |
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

## Releases (GitHub Actions CI)

Push a version tag (e.g. `v1.0.0`) to automatically build and publish GitHub Releases for **Android APK**, **Linux x64**, **Windows x64**, and **macOS**.

## Credits

- [AniLiberty / AniLibria API v1](https://aniliberty.top)
- [media_kit](https://github.com/media-kit/media-kit) (`libmpv`)
- [Anime4K](https://github.com/bloc97/Anime4K) GLSL shaders (MIT License)
