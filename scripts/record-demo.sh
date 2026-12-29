#!/bin/zsh
# README의 움직이는 그림(docs/images/demo-ko.gif, demo-en.gif)을 다시 만든다. 실제 에이전트로 가짜 로그를 한 번 분석한다.
# 사용: ./scripts/record-demo.sh ko|en
set -euo pipefail
cd "${0:A:h:h}"
LANGUAGE="${1:-ko}"
command -v ffmpeg >/dev/null || { echo "ffmpeg가 필요합니다 (brew install ffmpeg)" >&2; exit 1; }
swift build
# FILEDUNK_DEMO_WORK에 폴더를 주면 에이전트 결과를 남겨 두고, 다음에는 그림만 다시 그린다.
WORK="${FILEDUNK_DEMO_WORK:-$(mktemp -d)}"
[[ -n "${FILEDUNK_DEMO_WORK:-}" ]] || trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/home" docs/images
rm -f "$WORK"/f-*.png(N)
echo "{\"language\":\"$LANGUAGE\",\"defaultAgent\":\"claude\"}" > "$WORK/home/settings.json"
cat > "$WORK/app.log" <<'LOG'
10:00:01 INFO  api started, pool.max=10
10:04:20 INFO  GET /orders 200 38ms
10:04:58 WARN  pool active=10 idle=0 waiting=3
10:05:02 ERROR GET /orders 500 PoolTimeout: no connection within 3000ms
10:05:03 ERROR GET /orders 500 PoolTimeout: no connection within 3000ms
10:09:40 INFO  pool active=2 idle=8 waiting=0
LOG
cat > "$WORK/db.log" <<'LOG'
10:04:31 LOG   pid 411 (batch-report) acquired AccessExclusiveLock on orders
10:04:33 LOG   pid 502 (api) waiting for AccessShareLock on orders, blocked by pid 411
10:09:38 LOG   pid 411 took 307000 ms: ALTER TABLE orders ADD COLUMN memo
LOG
echo "에이전트가 분석하는 중입니다. 1~2분 걸립니다."
FILEDUNK_HOME="$WORK/home" FILEDUNK_DEMO="$WORK" "$(swift build --show-bin-path)/FileDunk"
ffmpeg -y -loglevel error -framerate 15 -i "$WORK/f-%04d.png" \
  -vf "split[a][b];[a]palettegen=max_colors=256:stats_mode=full[p];[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle" \
  "docs/images/demo-$LANGUAGE.gif"
ls -lh "docs/images/demo-$LANGUAGE.gif"
