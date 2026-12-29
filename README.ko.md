# FileDunk

[English](README.md)

[![CI](https://github.com/misoboy/filedunk/actions/workflows/ci.yml/badge.svg)](https://github.com/misoboy/filedunk/actions/workflows/ci.yml)
[![CodeQL](https://github.com/misoboy/filedunk/actions/workflows/codeql.yml/badge.svg)](https://github.com/misoboy/filedunk/actions/workflows/codeql.yml)
[![Engine coverage](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fmisoboy%2Ffiledunk%2Fbadges%2Fcoverage.json)](https://github.com/misoboy/filedunk/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![Platform: macOS 14+](https://img.shields.io/badge/platform-macOS%2014%2B-lightgrey.svg)
![Swift 6](https://img.shields.io/badge/Swift-6-orange.svg)

**파일을 끌어다 놓기만 하면, 내 맥에 있는 AI가 읽고 결과를 파일로 남겨주는 앱이에요.** 파일을 끌면서 Control을 누르면 커서 자리에 도넛 메뉴가 떠요. 아직 초기 버전이에요.

![500 오류가 찍힌 앱 로그와 DB 로그를 원인 분석 조각에 놓자, 배치 작업을 원인으로 꼽은 결과 파일이 원본 옆에 생기는 모습](docs/images/demo-ko.gif)

*도넛과 진행 창은 실제 앱 화면이고, 결과도 AI가 진짜로 쓴 글이에요. 나머지 화면은 그림이고, 기다리는 시간은 빨리 감았어요.*

## 약속

1. 한 번 놓으면 끝나요. 결과는 언제나 새 파일로 원본 옆에 남아요. 그 폴더에 쓸 수 없으면 ~/FileDunk/results에 남아요.
2. 결과의 이름, 형식, 구성은 정해져 있어요. AI가 구성을 빠뜨리면 알려 드려요.
3. 원본은 고치거나 덮어쓰지 않아요.
4. AI는 놓은 파일의 사본만 읽어요. 고른 에이전트를 못 쓰면 다른 곳으로 보내지 않고 멈춰요.

파일 내용을 몰라도 되는 일, 예를 들어 이미지나 PDF 합치기, 형식 변환은 일부러 넣지 않았어요. 무엇을 넣고 뺄지 정한 기준은 [AGENTS.md](AGENTS.md)에 있어요.

## 설치

macOS 14 이상이어야 하고, Claude Code, Antigravity, Ollama 중 하나가 있어야 해요. 비밀값 가리기만 쓴다면 없어도 돼요.

1. [릴리스](https://github.com/misoboy/filedunk/releases)에서 DMG를 받아 FileDunk를 Applications 폴더로 옮기세요.
2. 처음 열면 macOS가 막아요. 애플의 유료 공증을 받지 않은 앱이라서 그래요. **완료**를 누르고 **시스템 설정 > 개인정보 보호 및 보안**에서 **확인 없이 열기**를 눌러 주세요. 한 번만 하면 돼요.
3. 켜지면 메뉴 막대에 아이콘이 생겨요.

## 쓰는 법

1. Finder에서 파일을 끌기 시작하세요. 여러 개도 돼요.
2. 끄는 도중에 Control을 누르세요.
3. 원하는 조각에 놓으세요. 가운데에 놓으면 취소돼요.

## 결과

| 항목 | 이렇게 나와요 |
|---|---|
| 이름 | `원본이름.지시문이름.md`. 여러 개를 놓으면 `원본이름 외 2개.지시문이름.md`, 같은 이름이 있으면 뒤에 번호가 붙어요 |
| 형식 | AI가 만든 결과는 항상 `.md`예요. 비밀값 가리기만 원본과 같은 형식이에요 |
| 개수 | 한꺼번에 처리하면 1개, 파일마다 따로 처리하면 파일 수만큼 나와요 |
| 구성 | 지시문마다 정해진 제목이 순서대로 들어가요. 빠진 게 있으면 진행 창에서 알려 드려요 |

원인 분석은 맨 위에 `원인 확인됨`, `유력함`, `자료 부족` 중 하나가 나와요. 한 번에 답이 안 나오면 이렇게 해보세요.

- **자료가 부족하대요:** 결과에 적힌 "부족한 자료"를 구해서 원본, 이전 결과와 함께 다시 놓으세요. 앞의 결론부터 다시 따져보고 새 결과를 만들어요.
- **더 깊이 파고들고 싶어요:** 결과 파일을 평소 쓰는 에이전트 앱에 끌어다 놓고 이어가세요.

FileDunk가 알아서 다시 돌리는 일은 없어요.

## 에이전트

메뉴 막대 아이콘에서 "설정..."을 열면 기본 에이전트와 모델, 난이도를 고를 수 있어요. 설치된 에이전트와 모델은 알아서 찾아요.

| 에이전트 | 상태 |
|---|---|
| Claude Code | 쓸 수 있어요. 웹, 파일 수정, 명령 실행이 막히는 것을 확인했어요 |
| Antigravity | 쓸 수 있어요. 파일 수정, 명령 실행, 웹 주소 열기가 막히는 것을 확인했어요. 웹 검색은 끌 수 없어요 |
| Ollama | 연결은 되지만 아직 실제로 돌려보지 않았어요. 30KB 이하 텍스트와 문서만 돼요 |
| Grok, Codex, Gemini CLI | 아직 못 써요. 놓은 파일만 읽게 막을 수 있는지 확인되면 열게요 |

## 지시문

도넛에 뜨는 조각 하나하나가 지시문이에요. 설정의 "지시문"에서 새로 만들거나 고치고, 끄거나 순서를 바꿀 수 있어요. 파일 종류마다 8개까지 켤 수 있고, 지금 몇 개를 쓰는지 왼쪽 목록에 나와요.

`~/FileDunk/actions` 폴더에 `.md` 파일로 저장되니 직접 써도 돼요.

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

| 항목 | 뜻 |
|---|---|
| `icon` | SF Symbols 아이콘 이름 |
| `match` | 어떤 파일에서 띄울지. `text`, `document`, `pdf`, `image`, `.확장자`를 쓰고, 빼고 싶은 확장자는 `!.확장자`로 적어요 |
| `per-file: yes` | 여러 개를 놓아도 파일마다 따로 처리해요 |
| `min-files: 2` | 두 개 이상 놓았을 때만 띄워요 |
| `sections` | 결과에 꼭 들어갈 제목을 순서대로 적어요 |
| `states` | 결과 맨 위에 적을 판정을 확실한 것부터 적어요. 마지막은 "자료가 부족하다"는 뜻으로 써요 |

`name`과 아래쪽 지시 내용만 있으면 되고, 나머지는 빼도 돼요.

## 읽을 수 있는 파일

- **그대로 읽어요:** 로그, 코드, csv 같은 텍스트 파일, PDF, 이미지(png, jpg, gif, webp)
- **글자만 뽑아서 읽어요:** docx, doc, rtf, odt, xlsx, pptx, hwp, hwpx. 그림, 차트, 서식은 빠져요
- **못 읽어요:** xls, ppt, 한글 97 이전 문서, 암호가 걸렸거나 배포용으로 잠긴 문서

## 안전

- Claude나 Antigravity를 쓰면 파일 내용이 각 회사로 전송돼요. 비밀값 가리기는 내 맥 안에서만 처리해요.
- 비밀값 가리기는 정해진 규칙으로 찾아서 놓치는 게 있을 수 있어요. 공유하기 전에 꼭 직접 확인하세요.
- 지시문 파일을 어떻게 고쳐도 에이전트가 할 수 있는 일이 늘어나지 않아요.

## 직접 빌드하기

Xcode 없이 Swift 6이 든 Command Line Tools만 있으면 돼요.

```sh
./scripts/bundle.sh && open build/FileDunk.app
./scripts/test.sh            # 테스트
./scripts/test-release.sh    # 배포용 빌드로 같은 테스트
```

- `Sources/FileDunkCore`: 지시문, 문서 읽기, 비밀값 가리기, 에이전트 실행
- `Sources/FileDunk`: 도넛, 진행 창, 설정 같은 맥 화면

화면은 한국어와 영어를 지원해요. 문구를 고치거나 더할 때는 `Sources/FileDunkCore/English.swift`에 영어도 같이 넣어 주세요. 빠지면 테스트가 실패해요.

새 버전을 낼 때는 `VERSION`과 `CHANGELOG.md`를 고치고 `v0.1.1`처럼 같은 번호로 태그를 올리면 돼요. 테스트부터 DMG 올리기까지 [워크플로](.github/workflows/release.yml)가 해요.

## 라이선스와 고지

[MIT](LICENSE) 라이선스예요. 외부 라이브러리는 쓰지 않았어요.

- 본 제품은 한글과컴퓨터의 한/글 문서 파일(.hwp) 공개 문서를 참고하여 개발하였습니다.
- FileDunk는 Anthropic, Google, Ollama, 한글과컴퓨터 등이 만들거나 보증한 제품이 아니에요. 제품 이름은 각 회사의 상표예요.
