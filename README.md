# Framely

A simple native macOS app for quick video work: drag in a clip, see its
format/size/length/fps/resolution at a glance, then compress it, convert the
container, change resolution or frame rate, trim the front/back, or extract
just the audio.

## Features

- Drag-and-drop import with a live "Recent" list of in-progress and
  completed exports
- Inspect file type, size, duration, fps, resolution, and codec
- Export settings: format (MP4/MOV/MKV/WebM/GIF), quality, resolution, frame
  rate, remove-audio, and trim.
- Extract audio as a separate file (MP3/M4A/WAV)
- Hardware-accelerated encoding (VideoToolbox); cancel a running export any time


## Building

```
brew install xcodegen
xcodegen generate
xcodebuild -project Framely.xcodeproj -scheme Framely -configuration Release build
```

Then copy `Framely.app` from the build output into `/Applications`. The
build is ad-hoc signed, so no Apple Developer account is needed.

## Notes

- Everything runs locally with no network access or telemetry.
