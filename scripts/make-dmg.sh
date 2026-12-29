#!/bin/zsh
# build/FileDunk.app을 DMG로 묶는다. 먼저 FILEDUNK_UNIVERSAL=1 ./scripts/bundle.sh 를 실행한다.
set -euo pipefail
cd "${0:A:h:h}"
VERSION="$(tr -d '[:space:]' < VERSION)"
APP="build/FileDunk.app"
NAME="FileDunk-$VERSION.dmg"
BUILT="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
[[ "$BUILT" == "$VERSION" ]] || { echo "앱 버전($BUILT)이 VERSION($VERSION)과 다릅니다. 다시 빌드하세요." >&2; exit 1; }
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/FileDunk.app"
ln -s /Applications "$STAGE/Applications"
cp scripts/dmg-readme.txt "$STAGE/Read me first - 먼저 읽어 주세요.txt"
rm -f "build/$NAME"
# 새 macOS는 diskutil image를 권하지만 macOS 14, 15에는 없어 hdiutil을 쓴다.
hdiutil create -volname "FileDunk $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "build/$NAME" 2> >(grep -v "is deprecated" >&2) >/dev/null
(cd build && shasum -a 256 "$NAME" | tee "$NAME.sha256")
