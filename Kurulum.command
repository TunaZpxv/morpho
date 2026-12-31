#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

echo "=================================================="
echo "  Morpho — macOS Menü Çubuğu Dosya Dönüştürücü"
echo "=================================================="
echo ""

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "Hata: Bu kurulum betiği yalnızca macOS üzerinde çalıştırılabilir."
    exit 1
fi

if ! command -v swift >/dev/null 2>&1; then
    echo "Xcode Komut Satırı Araçları (Command Line Tools) bulunamadı."
    echo "Açılan pencerede 'Yükle'ye tıkladıktan sonra bu dosyayı tekrar çalıştırın."
    xcode-select --install || true
    exit 1
fi

APP_NAME="Morpho"
BUILD_DIR="build"
APP_BUNDLE="${BUILD_DIR}/${APP_NAME}.app"

rm -rf "${BUILD_DIR}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS"
mkdir -p "${APP_BUNDLE}/Contents/Resources"

echo "[1/4] Uygulama ikonu oluşturuluyor..."
if swift Scripts/generate_icon.swift "${BUILD_DIR}/AppIcon.iconset" && command -v iconutil >/dev/null 2>&1; then
    iconutil -c icns "${BUILD_DIR}/AppIcon.iconset" -o "${APP_BUNDLE}/Contents/Resources/AppIcon.icns" || true
fi

echo "[2/4] Morpho yerel macOS ikili dosyası derleniyor (Release)..."
if [[ "${UNIVERSAL_BUILD:-0}" == "1" ]]; then
    swift build -c release --arch arm64 --arch x86_64
    BIN_PATH="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/${APP_NAME}"
else
    swift build -c release
    BIN_PATH="$(swift build -c release --show-bin-path)/${APP_NAME}"
fi

echo "[3/4] ${APP_NAME}.app uygulama paketi hazırlanıyor ve imzalanıyor..."
cp "${BIN_PATH}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
chmod +x "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
cp Info.plist "${APP_BUNDLE}/Contents/Info.plist"

# Ad-hoc code sign for clean local launch & SMAppService support
codesign --force --deep --sign - "${APP_BUNDLE}"

if [[ "${SKIP_INSTALL:-0}" == "1" ]]; then
    echo "Derleme tamamlandı: ${APP_BUNDLE}"
    exit 0
fi

echo "[4/4] Uygulamalar klasörüne kuruluyor ve başlatılıyor..."
pkill -x "${APP_NAME}" >/dev/null 2>&1 || true

TARGET_DIR="/Applications"
if [[ ! -w "/Applications" ]]; then
    TARGET_DIR="${HOME}/Applications"
    mkdir -p "${TARGET_DIR}"
fi

rm -rf "${TARGET_DIR}/${APP_NAME}.app"
cp -R "${APP_BUNDLE}" "${TARGET_DIR}/${APP_NAME}.app"
xattr -cr "${TARGET_DIR}/${APP_NAME}.app" >/dev/null 2>&1 || true

open "${TARGET_DIR}/${APP_NAME}.app"

echo ""
echo "✅ Kurulum tamamlandı! '${TARGET_DIR}/${APP_NAME}.app' başlatıldı."
echo "👉 Sağ üst macOS menü çubuğundaki '⇄' Morpho ikonuna tıklayabilir"
echo "   veya Finder'dan dosyaları doğrudan o ikona sürükleyebilirsiniz."
