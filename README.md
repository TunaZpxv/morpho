# Morpho — macOS Menü Çubuğu Dosya Dönüştürücü

Virüslü, reklam dolu veya dosyalarınızı yabancı sunuculara yükleyen sitelere gitmeden; doğrudan **macOS sağ üst menü çubuğundan (Menu Bar)** tek hareketle çalışan, **%100 çevrimdışı, hızlı ve estetik** yerel macOS uygulaması.

## Öne Çıkan Özellikler

- **Üst Menü Çubuğuna Doğrudan Sürükle-Bırak:** Pencereyi açmanıza bile gerek yok; Finder'dan herhangi bir dosyayı veya klasörü sağ üstteki Morpho ikonuna sürükleyin, otomatik algılanıp açılır.
- **%100 Cihaz İçi ve Güvenli:** Hiçbir dosya internete yüklenmez. Apple'ın donanım hızlandırmalı yerel motorlarını (`ImageIO`, `CoreGraphics`, `PDFKit`, `AVFoundation`, `WebKit`, `afconvert`, `textutil`) kullanır.
- **Panodan Anında Yapıştır (`⌘V`):** macOS ekran görüntüsü (`⌃⌘⇧4`) aldığınızda doğrudan Morpho'da `⌘V` yaparak JPG, WebP, PNG veya PDF'e çevirin.
- **Dönüşen Dosyayı Sürükleyip Paylaş:** İşlem bittiğinde listedeki satırı doğrudan Mail, WhatsApp, Slack, Discord veya Masaüstü'ne sürükleyebilirsiniz.
- **Gizlilik Koruması:** Dönüştürülen fotoğraflardan GPS konum ve kamera EXIF verilerini otomatik temizleyebilir.

## Desteklenen Dosya Biçimleri (30+ Biçim)

| Kategori | Girdi / Çıktı Biçimleri |
| --- | --- |
| **Görsel** | `PNG`, `JPG / JPEG`, `WebP`, `HEIC / HEIF` (iPhone fotoğrafları), `AVIF`, `SVG`, `ICO` (çoklu boyut `16/32/48/256px`), `GIF`, `TIFF`, `BMP` |
| **PDF & Belge** | `Görseller → Tek veya Ayrı PDF`, `PDF → PNG/JPG/WebP/HEIC` (sayfa sayfa ayırma), `Markdown (.md) → PDF / HTML / DOCX / RTF`, `DOCX ↔ RTF ↔ ODT ↔ HTML ↔ TXT → PDF` |
| **Video** | `MOV → MP4` (macOS ekran kayıtları), `MOV / MP4 → Animasyonlu GIF` (ek kurulumsuz yerel motor!), FFmpeg ile `WebM`, `MKV` |
| **Ses** | Videodan ses çıkarma (`MOV/MP4 → M4A / WAV / FLAC / AIFF`), `MP3 / WAV / M4A / FLAC / AIFF` arası dönüşüm (FFmpeg varsa `MP3` çıktısı dahil) |
| **Veri** | `JSON ↔ CSV ↔ YAML ↔ XML ↔ PLIST`, ayrıca `JSON / CSV → Markdown Tablo (.md)` ve `HTML Tablo (.html)` |

## Tek Tıkla Kurulum (macOS 13 Ventura ve üzeri)

### Yöntem 1: Çift Tıkla Kur (`Kurulum.command`)
1. Klasördeki **`Kurulum.command`** dosyasına Finder'da çift tıklayın (veya Terminal'de `./Kurulum.command` çalıştırın).
2. Betik otomatik olarak:
   - Uygulama ikonunu (`AppIcon.icns`) üretir,
   - Apple Silicon / Intel işlemcinize özel optimize `Morpho.app` paketini derler ve imzalar,
   - `/Applications/Morpho.app` konumuna kopyalar ve sağ üst menü çubuğunda başlatır!

> **İpucu:** Finder ilk çalıştırmada izin sorarsa `Kurulum.command` dosyasına **Sağ Tık → Aç** diyebilir veya Terminal'de `chmod +x Kurulum.command && ./Kurulum.command` komutunu çalıştırabilirsiniz.

### Yöntem 2: Hazır `.dmg` Üretimi (GitHub Actions)
Bu klasörü bir GitHub deposuna gönderdiğinizde `.github/workflows/build-macos.yml` otomatik olarak hem Apple Silicon (`arm64`) hem Intel (`x86_64`) destekli **`Morpho-macOS-Universal.dmg`** kurulum kalıbını üretir.

## İsteğe Bağlı Gelişmiş Kodekler (MP3 / WebM / MKV)

Görsel, PDF, Belge, Veri, `MOV → MP4`, `Video → GIF` ve `M4A/WAV/FLAC` dönüşümleri hiçbir ek araç gerektirmeden her Mac'te kutudan çıktığı gibi çalışır. `MP3`, `WebM` ve `MKV` kodlamasını da açmak isterseniz:

```bash
brew install ffmpeg webp libavif
```


## Lisans

Bu proje [MIT Lisansı](LICENSE) ile lisanslanmıştır.
