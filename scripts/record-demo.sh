#!/bin/zsh
# README의 움직이는 그림(docs/images/demo-ko.gif, demo-en.gif)을 다시 만든다. 실제 에이전트로 가짜 로그를 한 번 분석한다.
# 사용: ./scripts/record-demo.sh ko|en
set -euo pipefail
cd "${0:A:h:h}"
LANGUAGE="${1:-ko}"
command -v ffmpeg >/dev/null || { echo "ffmpeg가 필요합니다 (brew install ffmpeg)" >&2; exit 1; }
swift build
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/home" docs/images
echo "{\"language\":\"$LANGUAGE\",\"defaultAgent\":\"claude\"}" > "$WORK/home/settings.json"
cat > "$WORK/app.log" <<'LOG'
2026-12-29 10:00:01 INFO  api started pool.max=10
2026-12-29 10:04:58 WARN  pool active=10 idle=0 waiting=3
2026-12-29 10:05:02 ERROR GET /orders 500 PoolTimeout: could not get connection within 3000ms
2026-12-29 10:05:03 ERROR GET /orders 500 PoolTimeout: could not get connection within 3000ms
2026-12-29 10:09:40 INFO  pool active=2 idle=8 waiting=0
LOG
cat > "$WORK/db.log" <<'LOG'
2026-12-29 10:04:31 LOG process 411 (batch-report) acquired AccessExclusiveLock on relation orders
2026-12-29 10:04:33 LOG process 502 (api) still waiting for AccessShareLock on relation orders, blocked by 411
2026-12-29 10:09:38 LOG process 411 duration: 307000 ms statement: ALTER TABLE orders ADD COLUMN memo text DEFAULT gen_memo()
LOG
echo "에이전트가 분석하는 중입니다. 1~2분 걸립니다."
FILEDUNK_HOME="$WORK/home" FILEDUNK_DEMO="$WORK" "$(swift build --show-bin-path)/FileDunk"
ffmpeg -y -loglevel error -framerate 12 -i "$WORK/f-%04d.png" \
  -vf "scale=960:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=160:stats_mode=diff[p];[b][p]paletteuse=dither=none:diff_mode=rectangle" \
  "docs/images/demo-$LANGUAGE.gif"
ls -lh "docs/images/demo-$LANGUAGE.gif"
