# IDIA by IORA

Check text and documents on your Mac before sharing them with AI. IDIA highlights sensitive details and replaces the ones you select with placeholders.

[**Download v2.3.1 preview**](https://github.com/leosu1245-cell/IDIATrue/releases/download/v2.3.1/IDIA-by-IORA-v2.3.1-macOS-arm64.zip) · [Release notes](https://github.com/leosu1245-cell/IDIATrue/releases/tag/v2.3.1) · [简体中文](README.zh-CN.md) · [Website](https://idia.cc/)

**Apple silicon · macOS 14 or later.** Unzip the download, move **IDIA by IORA.app** to **Applications**, and open it there. This preview is ad hoc signed and has no Apple notarization. macOS may block it. You can also [build from source](GATEWAY.md#构建和测试).

![Privacy center in dark mode in IDIA 2.1](docs/screenshots/Privacy-Center-Dark.png)

Screenshots show **v2.1**. [Light appearance](docs/screenshots/Privacy-Center-Light.png) · [Text review](docs/screenshots/Text-Review.png) · [File scanner](docs/screenshots/File-Scanner.png)

## Try it with fictional data

1. Open **Text scrubber** (⌘2) and choose **Try example**. Built-in checks for emails, phone numbers and other common identifiers are on by default. Add names or project codes under **Custom tags** (⌘5) and enable the group.
2. Open the [sample brief](Examples/Shared/brief.txt) in **File scanner** (⌘3). Review the preview and save a separate copy. Unchecked items stay readable. Rules and OCR can miss details.
3. To try **Restore** (⌘4), save a copy with recovery enabled and open it on the same Mac. It contains the encrypted original. Placeholders alone cannot restore the text.

## Connect an AI app

Open **AI privacy** (⌘6) → **Overview**. **Connect apps** appears only when IDIA can set up a detected client. Review the proposed changes and confirm. IDIA leaves existing settings files untouched. Reload the client, review its trust prompts and test with fictional data. Check **Activity** for recorded events.

| Where you work | What IDIA can check |
| --- | --- |
| Codex or Claude Code | Connected hooks block matching prompts and supported tool inputs. |
| Cursor or Grok Build | The Agents window hook blocks matching prompts only. |
| WorkBuddy | The default connection checks only text sent to the IDIA tool. It has no file access. |
| Local files | In **Safe folders**, put originals in **Inbox** and give the AI app access only to **Shared folder**. Text with no detected matches passes through unchanged. |

Open **Protection settings** in the upper right to choose whether to redact, ask or block when IDIA finds a match in files or routed MCP calls. Expand **Advanced** for project setup, MCP, technical logs and the local test. [See setup and limits](GATEWAY.md).

For desktop **Draft alerts** (⌘8), choose **Allow access** in **Overview** and grant macOS Accessibility access. Alerts check supported, focused text fields and cannot block sends or uploads. For websites, open **Browser guard** (⌘7), [install the extension](Browser/README.md) and grant site access.

IDIA only checks content it receives. A website can read a draft before you send it. For sensitive material, review the copy in IDIA first. Custom tags are stored locally in plain text. Keep [v1.1.3 Beta](https://github.com/leosu1245-cell/IDIATrue/tree/e238ad6bbb7406e56f5bc76a54cccc75d32eb915) to restore files created with that version.
