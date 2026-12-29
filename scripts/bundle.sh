#!/bin/zsh
# swift build 결과를 build/FileDunk.app으로 묶는다. Command Line Tools만으로 동작한다.
set -euo pipefail
cd "${0:A:h:h}"
CONFIG="${1:-release}"
VERSION="$(tr -d '[:space:]' < VERSION)"
# FILEDUNK_UNIVERSAL=1이면 애플 실리콘과 인텔 양쪽에서 도는 앱을 만든다. 따로 빌드해 합치므로 Xcode가 없어도 된다.
TARGETS=("$(uname -m)")
[[ "${FILEDUNK_UNIVERSAL:-0}" == 1 ]] && TARGETS=(arm64 x86_64)
BINS=()
for arch in $TARGETS; do
  FLAGS=(-c "$CONFIG" --triple "$arch-apple-macosx14.0" --scratch-path ".build/app-$arch")
  swift build "${FLAGS[@]}" --product FileDunk
  BINS+=("$(swift build "${FLAGS[@]}" --show-bin-path)/FileDunk")
done
APP="build/FileDunk.app"
# 여기서 실패하면 먼저 만든 앱은 그대로 남는다.
mkdir -p build
lipo -create "${BINS[@]}" -output build/FileDunk.bin
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp LICENSE "$APP/Contents/Resources/LICENSE.txt"
mv build/FileDunk.bin "$APP/Contents/MacOS/FileDunk"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>FileDunk</string>
  <key>CFBundleIdentifier</key><string>io.github.misoboy.filedunk</string>
  <key>CFBundleExecutable</key><string>FileDunk</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>ko</string></array>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHumanReadableCopyright</key><string>Copyright © 2026 misoboy and FileDunk contributors. MIT License.</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSDesktopFolderUsageDescription</key><string>Reads the files you drop and saves results next to them.</string>
  <key>NSDocumentsFolderUsageDescription</key><string>Reads the files you drop and saves results next to them.</string>
  <key>NSDownloadsFolderUsageDescription</key><string>Reads the files you drop and saves results next to them.</string>
</dict></plist>
PLIST
# 폴더 접근을 물어보는 창의 한국어 문구
mkdir -p "$APP/Contents/Resources/ko.lproj" "$APP/Contents/Resources/en.lproj"
for folder in Desktop Documents Downloads; do
  echo "\"NS${folder}FolderUsageDescription\" = \"놓은 파일을 읽고 결과를 원본 옆에 저장합니다.\";"
done > "$APP/Contents/Resources/ko.lproj/InfoPlist.strings"
codesign --force --sign - "$APP"
touch "$APP"
echo "완성: $APP ($VERSION, $(lipo -archs "$APP/Contents/MacOS/FileDunk"))"
