# Framely

![CI](../../actions/workflows/ci.yml/badge.svg)

A simple native macOS app for quick video work: drag in a clip, see its
format/size/length/fps/resolution at a glance, then compress it, convert the
container, change resolution or frame rate, trim the front/back, or extract
just the audio.

<img width="2438" height="1520" alt="Framely Demo_processed" src="https://github.com/user-attachments/assets/f3163f44-9d80-42f5-b8f4-d3b4c6e67093" />

## Features

- Drag-and-drop import with a live "Recent" list of in-progress and
  completed exports
- Inspect file type, size, duration, fps, resolution, and codec
- Export settings: format (MP4/MOV/MKV/WebM/GIF), quality, resolution, frame
  rate, remove-audio, and trim.
- Extract audio as a separate file (MP3/M4A/WAV)
- Batch export: drop several videos (or ⌘/⇧-click them in Recent) to export
  them together with shared settings, up to 3 at a time
- Hardware-accelerated encoding (VideoToolbox); cancel a running export any time


## Installation

1. Download `Framely-<version>.zip` from the [Releases](../../releases) page
   and unzip it.
2. Drag `Framely.app` into `/Applications`.
3. First launch only: this build is ad-hoc signed, not notarized by Apple,
   so Gatekeeper will refuse to open it normally. Right-click the app and
   choose **Open**, then confirm **Open** in the dialog. (If macOS doesn't
   offer that option, allow it via **System Settings → Privacy & Security →
   Open Anyway**.) After that first launch, opening it normally works fine.

## Building

```
brew install xcodegen
./scripts/generate-project.sh
xcodebuild -project Framely.xcodeproj -scheme Framely -configuration Release build
```

Then copy `Framely.app` from the build output into `/Applications`. The
build is ad-hoc signed, so no Apple Developer account is needed.

## Testing & releases

`xcodebuild test -project Framely.xcodeproj -scheme Framely -destination 'platform=macOS'`
runs the unit test suite (`FramelyTests/`). CI runs this on every push/PR.
Pushing a `v*` tag builds a Release, zips it, and publishes it to
[Releases](../../releases) automatically.

## Notes

- Everything runs locally with no network access or telemetry.
