<div align="center">
  <img src="assets/logo.png" width="112" alt="Morpho Logo" />
  <h1>Morpho</h1>
  <p><strong>Minimal, fast, and 100% offline macOS menu bar file converter.</strong></p>

  <p>
    <img src="https://img.shields.io/badge/macOS-13%2B-black?style=flat-square&logo=apple" alt="macOS 13+" />
    <img src="https://img.shields.io/badge/SwiftUI-AppKit-F05138?style=flat-square&logo=swift&logoColor=white" alt="SwiftUI" />
    <img src="https://img.shields.io/badge/Offline-100%25%20Local-16a34a?style=flat-square" alt="100% Offline" />
    <img src="https://img.shields.io/badge/Language-EN%20%7C%20TR-2563eb?style=flat-square" alt="English & Turkish" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-64748b?style=flat-square" alt="MIT License" /></a>
  </p>
</div>

---

Morpho lives quietly in your macOS menu bar (`⇄`). Drop files or folders directly onto the menu bar icon, paste screenshots from your clipboard (`⌘V`), convert across 30+ formats using Apple's native hardware-accelerated frameworks, and reveal or drag completed files straight into any app — without ever uploading a byte to the cloud.

## Screenshots

<table>
  <tr>
    <td align="center">
      <img src="assets/screenshot-home.png" alt="Morpho Drop Zone" width="260" /><br />
      <sub><strong>Minimal Drop Zone</strong></sub>
    </td>
    <td align="center">
      <img src="assets/screenshot-queue.png" alt="Morpho Conversion Queue" width="260" /><br />
      <sub><strong>Batch Queue & Finder Reveal</strong></sub>
    </td>
    <td align="center">
      <img src="assets/screenshot-settings.png" alt="Morpho Settings" width="260" /><br />
      <sub><strong>Settings (EN / TR)</strong></sub>
    </td>
  </tr>
</table>

## Highlights

- **Menu Bar Drag & Drop:** Drop files or folders directly onto the top-right Morpho icon — no need to open the window first.
- **100% On-Device & Private:** Powered by native macOS frameworks (`ImageIO`, `CoreGraphics`, `PDFKit`, `AVFoundation`, `WebKit`, `afconvert`, `textutil`). Optionally strip EXIF & GPS location metadata from converted photos.
- **Instant Clipboard Paste (`⌘V`):** Take a screenshot (`⌃⌘⇧4`) and press `⌘V` inside Morpho to convert it to JPG, WebP, PNG, or PDF.
- **Finder Reveal & Drag-Out:** Click the eye icon (`👁`) on any completed item to reveal its location in Finder, or drag the row directly into Mail, Slack, Discord, or Desktop.
- **Bilingual UI (English & Türkçe):** Switch languages anytime from **Settings → Language / Dil**.

## Supported Formats (30+)

| Category | Input / Output Formats |
| --- | --- |
| **Images** | `PNG`, `JPG / JPEG`, `WebP`, `HEIC / HEIF`, `AVIF`, `SVG`, `ICO` (multi-size `16/32/48/256px`), `GIF`, `TIFF`, `BMP` |
| **PDF & Documents** | `Images → Single or Separate PDF`, `PDF → PNG / JPG / WebP / HEIC`, `Markdown (.md) → PDF / HTML / DOCX / RTF`, `DOCX ↔ RTF ↔ ODT ↔ HTML ↔ TXT → PDF` |
| **Video** | `MOV → MP4`, `MOV / MP4 → Animated GIF` (built-in native engine), plus `WebM` & `MKV` with FFmpeg |
| **Audio** | Extract audio (`MOV / MP4 → M4A / WAV / FLAC / AIFF`), convert `MP3 / WAV / M4A / FLAC / AIFF` (`MP3` encoding with FFmpeg) |
| **Data** | `JSON ↔ CSV ↔ YAML ↔ XML ↔ PLIST`, plus `JSON / CSV → Markdown Table (.md)` & `HTML Table (.html)` |

## Installation (macOS 13 Ventura+)

### Option 1: One-Click Build & Install (`Kurulum.command`)
Clone the repo and run `Kurulum.command` (or double-click it in Finder):

```bash
git clone https://github.com/TunaZpxv/morpho.git
cd morpho
chmod +x Kurulum.command && ./Kurulum.command
```

The script automatically:
1. Generates `AppIcon.icns`,
2. Compiles an optimized Release build for your Mac,
3. Signs `Morpho.app`, copies it to `/Applications/Morpho.app`, and launches it in your menu bar.

### Option 2: Universal `.dmg` (GitHub Actions)
Pushing to `main` or tagging `v*` triggers [`.github/workflows/build-macos.yml`](.github/workflows/build-macos.yml) to build a universal (`arm64` + `x86_64`) `Morpho-macOS-Universal.dmg`.

## Optional Codecs (`MP3` / `WebM` / `MKV`)

Images, PDF, Documents, Data, `MOV → MP4`, `Video → GIF`, and `M4A/WAV/FLAC` work out of the box with zero dependencies. To enable `MP3`, `WebM`, and `MKV` encoding:

```bash
brew install ffmpeg webp libavif
```

## License

Released under the [MIT License](LICENSE).
