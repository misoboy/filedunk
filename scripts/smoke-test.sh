#!/bin/zsh
# 만든 앱이 실제로 켜져서 화면을 그리는지 확인한다. 창은 띄우지 않고 그림으로만 저장한다.
set -euo pipefail
cd "${0:A:h:h}"
WORK="$(mktemp -d)"
FILEDUNK_HOME="$WORK/home" FILEDUNK_SETTINGS=about FILEDUNK_SNAPSHOT="$WORK/shot" "${1:-build/FileDunk.app}/Contents/MacOS/FileDunk" >"$WORK/log" 2>&1 &
PID=$!
trap 'kill $PID 2>/dev/null || true; rm -rf "$WORK"' EXIT
for _ in {1..40}; do
  [[ -s "$WORK/shot-about.png" ]] && { echo "확인: 앱이 켜졌습니다"; exit 0; }
  kill -0 $PID 2>/dev/null || break
  sleep 1
done
echo "앱이 켜지지 않았습니다" >&2; cat "$WORK/log" >&2; exit 1
