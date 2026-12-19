# IDIA by IORA

**Review sensitive text and documents on your Mac before sharing them with AI.**

[简体中文](README.zh-CN.md) · [Website](https://idia.cc/) · [Download 2.1 for Apple silicon](https://github.com/leosu1245-cell/IDIATrue/releases/download/v2.1.0/IDIA-by-IORA-v2.1.0-macOS-arm64.zip) · [Release notes and checksums](https://github.com/leosu1245-cell/IDIATrue/releases/tag/v2.1.0)

![IDIA 2.1 Privacy Center in dark mode](docs/screenshots/Privacy-Center-Dark.png)

[Light appearance](docs/screenshots/Privacy-Center-Light.png) · [Side-by-side text review](docs/screenshots/Text-Review.png) · [File scanner](docs/screenshots/File-Scanner.png)

## Install IDIA

The published download and screenshots are for **2.1**. To try the **2.3 local preview** and its automatic app detection, [build from source](#build-and-test).

On Apple silicon with macOS 14 or later, unzip the app and move **IDIA by IORA.app** into Applications. macOS may block the ad hoc signed app because it lacks Apple notarization.

This branch contains an independently implemented SwiftUI client. You can keep it alongside [IDIA 1.1.3 Beta](https://github.com/leosu1245-cell/IDIATrue/tree/e238ad6bbb7406e56f5bc76a54cccc75d32eb915). Keep that version for files it protected. Its recovery format and keys are incompatible with this preview.

## Try it with fictional data

1. Open **Preferences** with ⌘, and choose English, 简体中文 or 繁體中文. Use ⌘K to find any workspace.
2. Open **Text scrubber** and choose **Try example**. Review the email and phone tokens beside the original. Add Alex Chen as a temporary tag to protect the name too.
3. Drop the [sample brief](Examples/Shared/brief.txt) onto **Privacy center**. Check each selection and preview the copy. The original stays unchanged.
4. Save a copy with recovery enabled, then open it in **Restore** on the same Mac. Plain tokens alone cannot restore the original. The guided demo under the question mark uses an in-memory key.

## Set up protection in 2.3

On first launch, IDIA checks app signatures and bundle IDs for WorkBuddy, WorkBuddy AI, Cursor or Grok Build (same ID), ChatGPT · Codex and Claude. Built-in rules work immediately. Custom tags are optional.

1. Open **App access (⌘8)** and grant macOS Accessibility access. Draft alerts turn on automatically for recognized apps. IDIA remembers apps you turn off. It checks only the focused, writable multiline editor in the foreground app. Alerts cannot block native sends, uploads or file reads.
2. Go to **Agent privacy (⌘6) → Automatic protection → Prepare connections**. Review and confirm the changes. IDIA creates missing user settings for detected clients only. Existing files stay untouched. Reload the client, complete any trust prompts and verify with fictional data.

| Client | Default settings file | What IDIA checks |
| --- | --- | --- |
| WorkBuddy | `~/.workbuddy/mcp.json` | Text explicitly routed through the IDIA MCP tool. No file access. |
| Codex | `~/.codex/hooks.json` | Prompts and supported tool inputs |
| Cursor / Grok Build | `~/.cursor/hooks.json` | Prompts only, via `beforeSubmitPrompt` |
| Claude Code | `~/.claude/settings.json` | Prompts and supported tool inputs. Offered only when the CLI is detected. |

The [MCP gateway](GATEWAY.md) redacts matches by default and only checks traffic routed through it. Hooks block matches in every mode and cannot inspect file contents returned by tools. You can also set up project-only Codex checks, protected folders or a proxy for existing MCP services.

For web chats, [install the browser extension](Browser/README.md) separately and grant site access. Supported sites include `claude.ai` and the newly added `grok.com`. Safari uses a separate sandbox and may require development signing.

## Privacy and recovery

Scanning and OCR run locally. Review results before sharing. Rules and OCR can miss information, and unchecked items remain readable. Scanned PDFs are flattened into images. A recoverable copy includes the encrypted original. Local recovery keys use Keychain. Custom terms are stored as plaintext in Application Support. Clear the workspace after use. This leaves saved files and the system clipboard intact.

## Build and test

Open **IDIA.xcodeproj** and run the shared **IDIA** scheme, or use Xcode's command-line tools from the project root.

```sh
/bin/zsh Scripts/build.zsh
IDIA_TEST_VISION=1 swift test
python3 Scripts/test-gateway.py .build/release/idia-mcp
python3 Scripts/test-agent-guard.py
python3 Scripts/test-codex-hook.py .build/release/idia-hook
python3 Scripts/test-client-hook.py .build/release/idia-hook
/bin/zsh Scripts/test-auto-setup.zsh
/bin/zsh Scripts/test-inbox.zsh
node Scripts/test-browser.cjs .build/release/idia-host
```

The build produces `dist/IDIA-by-IORA-macOS.zip` with the app, MCP gateway, hook executable, messaging host and Safari extension. The command-line build puts the expanded bundle in `~/Library/Caches/cc.idia.iora.mac/Build/Release/`. Xcode uses its local build products directory. Keep expanded app bundles outside synchronized folders to avoid signature issues caused by extra file metadata.

The optional browser DOM test uses Chrome and Playwright. Add `--dom` to the last command to run it. Tests requiring the legacy sample pack skip when `Reference/Samples` is absent. The sample pack is available in the [original beta disk image](https://github.com/leosu1245-cell/IDIATrue/blob/e238ad6bbb7406e56f5bc76a54cccc75d32eb915/IDIA-v1.1.3-build2026100425-beta.dmg).
