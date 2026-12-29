# Changelog

## 0.1.1

- Fixed good documents sometimes being reported as damaged. The last part of the extracted text could be lost.
- Fixed waiting past the time limit when a helper program left something running.
- Fixed the app quitting when an agent stopped before reading its whole prompt. You now see the agent's error instead.

macOS blocks the app the first time because it is not notarized by Apple: press Done, then System Settings > Privacy & Security > Open Anyway.

## 0.1.0

First release.

- Drag files, press Control and drop them on a donut menu. The AI agent on your Mac reads copies and leaves a new result file next to the original.
- Works with Claude Code and Antigravity. Ollama is connected but not yet tested with real runs.
- Ten built-in actions, including summary, root cause, translation and code review, plus your own.
- Redaction of secrets runs on this Mac without AI.
- English and Korean.

The app is not notarized by Apple. macOS blocks it the first time: press Done, then System Settings > Privacy & Security > Open Anyway.
