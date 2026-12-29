#!/bin/zsh
# 앱은 최적화 빌드로 나간다. 최적화했을 때만 생기는 문제를 잡으려고 같은 테스트를 그 조건으로 돌린다.
exec "${0:A:h}/test.sh" -c release -Xswiftc -enable-testing --scratch-path "${0:A:h:h}/.build/release-test" "$@"
