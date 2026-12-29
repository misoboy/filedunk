# FileDunk

[한국어](README.ko.md)

[![CI](https://github.com/misoboy/filedunk/actions/workflows/ci.yml/badge.svg)](https://github.com/misoboy/filedunk/actions/workflows/ci.yml)
[![CodeQL](https://github.com/misoboy/filedunk/actions/workflows/codeql.yml/badge.svg)](https://github.com/misoboy/filedunk/actions/workflows/codeql.yml)
[![Engine coverage](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fmisoboy%2Ffiledunk%2Fbadges%2Fcoverage.json)](https://github.com/misoboy/filedunk/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![Platform: macOS 14+](https://img.shields.io/badge/platform-macOS%2014%2B-lightgrey.svg)
![Swift 6](https://img.shields.io/badge/Swift-6-orange.svg)

**Drop files, and the AI already on your Mac reads them and leaves the result as a file.** Press Control while dragging and a donut menu opens at the cursor. This is a prototype.

![An app log full of 500 errors and a DB log are dropped on the Root cause slice, and a result file naming a batch job appears next to them](docs/images/demo-en.gif)

*The menu, progress panel and result are real. The desktop and cursor are drawn, and the wait is shortened.*

## Promises

1. One drop and it is done. The result is always a new file next to the original, or in ~/FileDunk/results if that folder is read-only.
2. The name, format and layout of results are fixed. If the AI leaves part of the layout out, FileDunk tells you.
3. Originals are never changed or overwritten.
4. The AI reads only copies of the files you drop. If the chosen agent is unavailable, FileDunk stops instead of sending them elsewhere.

FileDunk does not merge images or PDFs, convert formats, or do other work that needs no understanding of the content. [AGENTS.md](AGENTS.md) (Korean) has the rules for what goes in.

## Install

Needs macOS 14 or later, and Claude Code, Antigravity or Ollama. Redaction works without any of them.

1. Download the DMG from [Releases](https://github.com/misoboy/filedunk/releases) and drag FileDunk to Applications.
2. The app is not notarized by Apple, so macOS blocks it the first time. Press **Done**, then go to **System Settings > Privacy & Security** and press **Open Anyway**.
3. FileDunk lives in the menu bar.

## Use

1. Start dragging a file in Finder.
2. Press Control while dragging.
3. Drop it on a slice. Dropping in the center cancels.

## Results

| | Rule |
|---|---|
| Name | `original.Action.md`, `original and 2 more.Action.md` for several files, numbered if taken |
| Format | AI results are always `.md`. Only redaction keeps the original format |
| Count | One when processed together, one per file when processed separately |
| Layout | As written in the action's `states` and `sections`. If something is missing or out of order, the result is still saved and the progress panel says so |

Root cause starts with one of `Cause confirmed`, `Likely` or `Not enough material`. When one pass is not enough:

- **Material is missing:** get what "Missing material" lists and drop it with the originals and the earlier result. FileDunk rechecks the earlier result and writes a new one.
- **It needs hands-on work:** drop the result file into your usual agent app and continue there.

FileDunk never reruns a job on its own.

## Agents

Choose the default agent, model and effort in Settings from the menu bar icon. Installed tools and their model lists are read from the tools themselves.

| Agent | Status |
|---|---|
| Claude Code | Supported. Web, editing and commands verified as blocked |
| Antigravity | Supported. Editing, commands and URL reading verified as blocked. Web search cannot be turned off |
| Ollama | Connected, not yet tested with real runs. Text and documents up to 30 KB |
| Grok, Codex, Gemini CLI | Detected only. Will open once limiting file access is verified |

If the chosen agent is unavailable, FileDunk stops instead of sending files elsewhere.

## Actions

Add, edit, hide and reorder actions in Settings. Each file type can have up to 8, and the list on the left shows how many are used. You can add extensions there and choose which actions appear for each. Actions are saved as `.md` files in `~/FileDunk/actions`, so you can also write them by hand:

```
---
name: Tidy meeting notes
icon: calendar
match: document, .txt, .md
per-file: yes
sections: Decisions, To-dos
---
Separate decisions from things to do.
```

`icon` is an SF Symbols name. `match` takes `text`, `document`, `pdf`, `image` or `.ext`, and `!.ext` leaves one out. `per-file: yes` makes one result per file instead of one for all, and `min-files: 2` shows the action only when several files are dropped. `sections` lists the headings a result must have, in order. `states` lists the verdicts for the top line, most certain first; the last one means the material was not enough. All of these are optional.

## Files it can read

- Text files (logs, code, csv and more), PDF, images (png, jpg, gif, webp)
- Documents, as text only: docx, doc, rtf, odt, xlsx, pptx, hwp, hwpx. Pictures, charts and formatting are left out
- Not supported: xls, ppt, Hangul 97 and older, password protected or distribution-locked documents

## Safety

- The agent reads only a temporary copy of the files you drop. An action file cannot raise its permissions.
- With Claude and Antigravity, file contents are sent to those companies. "Redact secrets" runs only on this computer.
- Redaction is rule based and can miss things. Check before sharing.
- Originals are never changed or overwritten.

## Languages

English and Korean. FileDunk follows the Mac's language and you can change it in Settings. Korean is the source text; add the English to `Sources/FileDunkCore/English.swift`. A test fails if one is missing.

## Build

Xcode is not needed; the Command Line Tools with Swift 6 are enough.

```sh
./scripts/bundle.sh && open build/FileDunk.app
./scripts/test.sh            # tests
./scripts/test-release.sh    # same tests on the optimized build
```

To release, update `VERSION` and `CHANGELOG.md` and push a matching tag such as `v0.1.0`. [The workflow](.github/workflows/release.yml) tests, builds the DMG and publishes it.

## Layout

- `Sources/FileDunkCore`: actions, extraction, redaction, running agents. No interface code
- `Sources/FileDunk`: macOS drag detection, donut, progress panel, settings

## License and notices

[MIT](LICENSE). No third-party libraries are included.

- 본 제품은 한글과컴퓨터의 한/글 문서 파일(.hwp) 공개 문서를 참고하여 개발하였습니다. (Developed with reference to Hancom's published HWP document format. The Korean sentence is required by its terms.)
- FileDunk is not made or endorsed by Anthropic, Google, Ollama, Hancom or others. Product names are trademarks of their owners.
