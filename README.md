# IDIA by IORA

**Review sensitive text and documents on your Mac before sharing them with AI.**

[简体中文](README.zh-CN.md) · [Website](https://idia.cc/) · [Download for Apple silicon](https://github.com/leosu1245-cell/IDIATrue/releases/download/v2.1.0/IDIA-by-IORA-v2.1.0-macOS-arm64.zip) · [Release notes and checksums](https://github.com/leosu1245-cell/IDIATrue/releases/tag/v2.1.0)

![IDIA 2.1 Privacy Center in dark mode](docs/screenshots/Privacy-Center-Dark.png)

[Light appearance](docs/screenshots/Privacy-Center-Light.png) · [Side-by-side text review](docs/screenshots/Text-Review.png) · [File scanner](docs/screenshots/File-Scanner.png)

## Install the 2.1 preview

The packaged app runs on Apple silicon with macOS 14 or later. Unzip the app and move **IDIA by IORA.app** into Applications. This preview uses an ad hoc signature and has not been notarized by Apple. macOS may block it. You can also build from source below.

This branch contains an independently implemented SwiftUI client. You can keep it alongside [IDIA 1.1.3 Beta](https://github.com/leosu1245-cell/IDIATrue/tree/e238ad6bbb7406e56f5bc76a54cccc75d32eb915). Keep that version for files it protected. Its recovery format and keys are incompatible with this preview.

## Try it with fictional data

1. Open **Preferences** with ⌘, and choose English, 简体中文 or 繁體中文. Use ⌘K to find any workspace.
2. Open **Text scrubber** and choose **Try example**. Review the email and phone tokens beside the original. Add Alex Chen as a temporary tag to protect the name too.
3. Drop the [sample brief](Examples/Shared/brief.txt) onto **Privacy center**. Check each selection and preview the copy. The original stays unchanged.
4. Save a copy with recovery enabled, then open it in **Restore** on the same Mac. Plain tokens alone cannot restore the original. The guided demo under the question mark uses an in-memory key.

## Connect tools

In the 2.2 source preview, open **Agent privacy** with ⌘6. Choose Redact, Ask me or Block for MCP calls and protected folders. Turn on **Open IDIA on a match** to see the latest decision. Project hooks for Codex block matched prompts and supported tool inputs after client review. The download above is the previous 2.1 preview.

| Feature | Setup and scope |
| --- | --- |
| [Agent gateway](GATEWAY.md) | The stdio MCP gateway checks requests and responses routed through IDIA. Start with the [text-only configuration](Examples/IDIA-text.json). A dedicated folder enables optional scoped reads. Direct connections, built-in terminal access and other network traffic remain outside its scope. |
| [Browser guard](Browser/README.md) | Configure the extension separately for supported AI sites. Browser permissions and site editors affect coverage. Safari uses a separate sandbox and may require a development signing setup. |
| Desktop alerts | Opt in per application and grant macOS Accessibility access to inspect focused, writable multiline editors. Alerts cannot stop native sends or uploads. |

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
/bin/zsh Scripts/test-inbox.zsh
node Scripts/test-browser.cjs .build/release/idia-host
```

The build produces `dist/IDIA-by-IORA-macOS.zip` with the app, MCP gateway, messaging host and Safari extension. The command-line build puts the expanded bundle in `~/Library/Caches/cc.idia.iora.mac/Build/Release/`. Xcode uses its local build products directory. Keep expanded app bundles outside synchronized folders to avoid signature issues caused by extra file metadata.

The optional browser DOM test uses Chrome and Playwright. Add `--dom` to the last command to run it. Tests requiring the legacy sample pack skip when `Reference/Samples` is absent. The sample pack is available in the [original beta disk image](https://github.com/leosu1245-cell/IDIATrue/blob/e238ad6bbb7406e56f5bc76a54cccc75d32eb915/IDIA-v1.1.3-build2026100425-beta.dmg).
