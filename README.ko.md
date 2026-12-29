# FileDunk

[English](README.md)

[![CI](https://github.com/misoboy/filedunk/actions/workflows/ci.yml/badge.svg)](https://github.com/misoboy/filedunk/actions/workflows/ci.yml)
[![CodeQL](https://github.com/misoboy/filedunk/actions/workflows/codeql.yml/badge.svg)](https://github.com/misoboy/filedunk/actions/workflows/codeql.yml)
[![Engine coverage](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fmisoboy%2Ffiledunk%2Fbadges%2Fcoverage.json)](https://github.com/misoboy/filedunk/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![Platform: macOS 14+](https://img.shields.io/badge/platform-macOS%2014%2B-lightgrey.svg)
![Swift 6](https://img.shields.io/badge/Swift-6-orange.svg)

**파일을 끌어다 놓기만 하면, 내 컴퓨터에 있는 AI가 내용을 읽고 결과를 파일로 남겨주는 맥 앱.** 파일을 끌면서 Control을 누르면 커서에 도넛 메뉴가 뜬다. 시제품이다.

![500 오류가 찍힌 앱 로그와 DB 로그를 원인 분석 조각에 놓자, 배치 작업을 원인으로 꼽은 결과 파일이 원본 옆에 생기는 모습](docs/images/demo-ko.gif)

*도넛과 진행 창은 실제 앱 화면이고, 결과도 AI가 진짜로 쓴 글이에요. 나머지 화면은 그림이고, 기다리는 시간은 빨리 감았어요.*

## 약속

1. 한 번 놓으면 끝나요. 결과는 언제나 새 파일로 원본 옆에 남아요. 그 폴더에 쓸 수 없으면 ~/FileDunk/results에 남아요.
2. 결과의 이름, 형식, 구성은 정해져 있어요. AI가 구성을 빠뜨리면 알려 드려요.
3. 원본은 고치거나 덮어쓰지 않아요.
4. AI는 놓은 파일의 사본만 읽어요. 고른 에이전트를 못 쓰면 다른 곳으로 보내지 않고 멈춰요.

이미지나 PDF 합치기, 형식 변환처럼 내용을 이해할 필요가 없는 일은 하지 않는다. 기능을 넣고 빼는 기준은 [AGENTS.md](AGENTS.md)에 있다.

## 설치

macOS 14 이상, 그리고 Claude Code, Antigravity, Ollama 중 하나가 필요하다. 비밀값 가리기는 없어도 된다.

1. [릴리스](https://github.com/misoboy/filedunk/releases)에서 DMG를 받아 FileDunk를 Applications로 끌어다 놓는다.
2. 애플 공증을 받지 않아 처음 한 번은 macOS가 막는다. **완료**를 누른 뒤 **시스템 설정 > 개인정보 보호 및 보안**에서 **확인 없이 열기**를 누른다.
3. FileDunk는 메뉴 막대에 있다.

## 쓰는 법

1. Finder에서 파일을 끌기 시작한다.
2. 끄는 도중에 Control을 누른다.
3. 원하는 조각 위에 놓는다. 가운데에 놓으면 취소다.

## 결과

| 항목 | 규칙 |
|---|---|
| 이름 | `원본이름.지시문이름.md`. 여러 개면 `원본이름 외 2개.지시문이름.md`, 겹치면 뒤에 번호 |
| 형식 | AI 결과는 항상 `.md`. 비밀값 가리기만 원본과 같은 형식 |
| 개수 | 한꺼번에 처리하면 1개, 파일마다 따로 처리하면 파일 수만큼 |
| 구성 | 지시문의 `states`와 `sections`에 적힌 대로. 빠지거나 순서가 다르면 저장은 하고 진행 창에 표시한다 |

원인 분석은 맨 위에 `원인 확인됨`, `유력함`, `자료 부족` 중 하나를 적는다. 한 번에 끝나지 않으면 이렇게 한다.

- **자료가 부족할 때:** 결과의 "부족한 자료"를 구해 원본, 이전 결과와 함께 다시 놓는다. 이전 결과를 다시 확인해 새 결과를 만든다.
- **직접 조사해야 할 때:** 결과 파일을 쓰던 에이전트 앱에 끌어다 놓고 이어간다.

자동으로 다시 돌리지는 않는다.

## 에이전트

메뉴 막대 아이콘의 "설정..."에서 기본 에이전트와 에이전트별 모델, 난이도를 고른다. 설치된 도구와 모델 목록은 각 도구에 물어서 가져온다.

| 에이전트 | 상태 |
|---|---|
| Claude Code | 지원. 웹, 수정, 명령 실행 차단 확인 |
| Antigravity | 지원. 수정, 명령 실행, 주소 읽기 차단 확인. 웹 검색은 끌 수 없다 |
| Ollama | 연결만 구현, 실제 실행은 시험 전. 30KB 이하 글자 파일과 문서 |
| Grok, Codex, Gemini CLI | 설치 여부만 찾는다. 파일 접근 제한을 확인한 뒤 연다 |

고른 에이전트를 쓸 수 없으면 다른 곳으로 보내지 않고 멈춘다.

## 지시문

설정의 "지시문"에서 추가, 수정, 끄기, 순서 변경을 한다. 한 파일 종류에 최대 8개까지 켤 수 있고, 왼쪽 목록에서 종류별로 몇 개를 쓰는지 보인다. `~/FileDunk/actions`의 `.md` 파일로 저장되므로 직접 써도 된다.

```
---
name: 회의록 정리
icon: calendar
match: document, .txt, .md
per-file: yes
sections: 결정된 것, 할 일
---
결정된 것과 할 일을 나눠서 정리해 줘.
```

`icon`은 SF Symbols 이름, `match`는 `text`, `document`, `pdf`, `image` 또는 `.확장자`. `!.확장자`는 그 확장자만 뺀다. 설정 왼쪽 목록에서 확장자를 더하고 종류별로 띄울 지시문을 고를 수도 있다. `per-file: yes`는 파일마다 따로 처리해 결과를 하나씩 만들고, `min-files: 2`는 여러 개를 놓았을 때만 띄운다. `sections`는 결과에 꼭 들어갈 제목을 순서대로, `states`는 결과 맨 위에 적을 판정을 확실한 것부터 쉼표로 적는다. `states`의 마지막은 자료가 부족하다는 뜻으로 쓴다. 모두 생략할 수 있다. 에이전트와 모델은 지시문이 아니라 설정에서 전역으로 정한다.

## 읽을 수 있는 파일

- 글자 파일(로그, 코드, csv 등), PDF, 이미지(png, jpg, gif, webp)
- 글자만 뽑아서 넘기는 문서: docx, doc, rtf, odt, xlsx, pptx, hwp, hwpx. 그림, 차트, 서식은 빠진다
- 못 읽는 것: xls, ppt, 한글 97 이전 문서, 암호나 배포용으로 잠근 문서

## 안전

- 에이전트는 놓은 파일의 임시 사본만 읽는다. 지시문 파일로 권한을 올릴 수 없다.
- Claude와 Antigravity를 쓰면 파일 내용이 각 회사로 전송된다. "비밀값 가리기"는 이 컴퓨터 안에서만 처리한다.
- 비밀값 가리기는 규칙 기반이라 놓칠 수 있다. 공유하기 전에 직접 확인해야 한다.
- 원본을 고치거나 덮어쓰지 않는다.

화면 언어는 한국어와 영어. 맥의 언어를 따르고 설정에서 바꿀 수 있다. 문구를 고치거나 더하면 `Sources/FileDunkCore/English.swift`에 영어를 같이 넣는다. 빠지면 테스트가 실패한다.

## 빌드

Xcode 없이 Swift 6이 든 Command Line Tools만 있으면 된다.

```sh
./scripts/bundle.sh && open build/FileDunk.app
./scripts/test.sh            # 테스트
./scripts/test-release.sh    # 배포용 빌드로 같은 테스트
```

배포하려면 `VERSION`과 `CHANGELOG.md`를 고치고 `v0.1.0`처럼 같은 버전의 태그를 올린다. [워크플로](.github/workflows/release.yml)가 테스트하고 DMG를 만들어 올린다.

## 구조

- `Sources/FileDunkCore`: 작업 정의, 가리기, 에이전트 실행. 화면 코드 없음
- `Sources/FileDunk`: 맥 전용 드래그 감지, 도넛, 진행 패널

## 라이선스와 고지

[MIT](LICENSE). 외부 라이브러리는 포함하지 않는다.

- 본 제품은 한글과컴퓨터의 한/글 문서 파일(.hwp) 공개 문서를 참고하여 개발하였습니다.
- FileDunk는 Anthropic, Google, Ollama, 한글과컴퓨터 등이 만들거나 보증한 제품이 아니다. 제품 이름은 각 회사의 상표다.
