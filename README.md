# Quill

A system-wide grammar checker for macOS, powered by a local LLM via [Ollama](https://ollama.com). Quill lives in your menu bar and monitors text input across all apps — spelling mistakes, grammar errors, and awkward phrasing get flagged in real time with inline highlights and one-click fixes.

All processing happens locally on your machine. No data leaves your computer.

![macOS 15+](https://img.shields.io/badge/macOS-15%2B-blue)
![Swift 6](https://img.shields.io/badge/Swift-6-orange)
![License](https://img.shields.io/badge/license-MIT-green)

## Features

- **Real-time checking** — monitors text input across all apps via the macOS Accessibility API
- **Inline highlights** — red wavy underlines on errors in native apps (Notes, TextEdit, Mail); colored indicator bar for Electron apps (Slack, Claude, Discord)
- **One-click fixes** — click a correction to apply it directly to the text field
- **Rephrase suggestions** — flags grammatically correct but awkward phrasing (green underline)
- **Categories** — spelling, grammar, style, word choice, and rephrase, each with distinct colors
- **Error badge** — floating pill showing correction count near the text field
- **Corrections panel** — floating window with all current corrections (Cmd+Shift+G)
- **Error history** — persistent history of all detected errors with stats, powered by SwiftData
- **App blacklist** — exclude specific apps from monitoring (IDEs and terminals excluded by default)
- **Fully local** — uses Ollama with `qwen2.5:3b` for fast inference (~0.5s per check)

## Requirements

- macOS 15.0+
- [Ollama](https://ollama.com) installed and running
- `qwen2.5:3b` model pulled:
  ```bash
  ollama pull qwen2.5:3b
  ```
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (for building from source):
  ```bash
  brew install xcodegen
  ```

## Installation

```bash
git clone https://github.com/nicklama/Quill.git
cd Quill
make install
```

This builds the app and copies it to `/Applications/Quill.app`.

To build and launch in one step:
```bash
make run
```

## Setup

On first launch, Quill will guide you through:

1. **Accessibility permission** — required to read text from other apps. Grant in System Settings > Privacy & Security > Accessibility.
2. **Ollama connection** — Quill checks that Ollama is running and the model is available.

## Usage

Quill runs as a menu bar app (pencil icon). Type in any app and after a brief pause, corrections appear as:

- **Red wavy underline** — spelling or grammar error
- **Blue underline** — style suggestion
- **Purple underline** — word choice
- **Green underline** — rephrase suggestion
- **Red badge** — shows correction count, click to see all corrections

Click an underline or badge correction to apply the fix directly.

### Menu Bar Options

| Action | Description |
|--------|-------------|
| **Check Now** | Force-check the current text field |
| **Enable/Disable** | Toggle grammar checking |
| **Corrections Panel** | Open floating panel (Cmd+Shift+G) |
| **Error History** | Browse past corrections with stats |
| **Blacklisted Apps** | Manage excluded apps |
| **Recent Logs** | View diagnostic logs |

## Architecture

```
Quill/
├── Models/              # CorrectionResult, ErrorCategory, GrammarError (SwiftData)
├── Services/
│   ├── AccessibilityService   # AX API: text extraction, bounds, text replacement
│   ├── GrammarCheckService    # Orchestrates checking pipeline
│   └── OllamaService          # LLM API calls with few-shot prompting
├── Views/
│   ├── Overlay/         # Wavy underlines, indicator bar, badge, popovers
│   ├── MenuBar/         # Menu bar UI
│   ├── Panel/           # Floating corrections panel
│   ├── History/         # Error history + stats
│   └── Onboarding/      # First-launch setup
├── ViewModels/          # Panel and history view models
└── Utilities/           # Constants, logger, extensions
```

### How It Works

1. `AccessibilityService` monitors global key events and extracts text from the focused element
2. A `TextElementSnapshot` captures the AX element, text, and frame before the async LLM call
3. `OllamaService` sends the text with few-shot examples to get structured JSON corrections
4. `ErrorOverlayController` creates per-word underline windows (native apps) or an indicator bar (Electron apps)
5. Clicking a correction activates the target app, selects the error range via AX, and pastes the fix

## Configuration

Edit `Quill/Utilities/Constants.swift` to change:

| Setting | Default | Description |
|---------|---------|-------------|
| `ollamaModel` | `qwen2.5:3b` | Ollama model to use |
| `debounceInterval` | `0.3s` | Pause after typing before checking |
| `minimumTextLength` | `10` | Minimum characters to trigger a check |
| `maxRetries` | `2` | Retry count on LLM failure |

## Makefile

```bash
make generate   # Regenerate Xcode project from project.yml
make build      # Build the app
make install    # Build and copy to /Applications
make run        # Build, install, and launch
make clean      # Remove build artifacts
make uninstall  # Remove from /Applications
```

## License

MIT
