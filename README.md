<div align="center">

<a href="https://www.idia.cc/"><img src="docs/assets/hero.svg" alt="IDIA — Protect your data before AI sees it. Local processing. You stay in control." width="100%" /></a>

# IDIA

This branch preserves **IDIA 1.1.3 Beta**. For the new Mac app, visit **[IORA](https://github.com/leosu1245-cell/IDIATrue/tree/IORA)**.

### Protect your data before AI sees it.

A privacy companion for macOS. Find sensitive information in text and documents, review redactions, and choose what you share with AI.

[![macOS](https://img.shields.io/badge/macOS-14%2B-13316f?style=flat-square&labelColor=13316f&logo=apple&logoColor=white)](#download)
[![Universal](https://img.shields.io/badge/Apple_silicon_%2B_Intel-Universal-13316f?style=flat-square&labelColor=13316f)](#download)
[![Beta](https://img.shields.io/badge/version-1.1.3_Beta-6d72b4?style=flat-square&labelColor=13316f)](RELEASE-NOTES.txt)
[![Languages](https://img.shields.io/badge/UI-English_·_简体中文_·_繁體中文-6d72b4?style=flat-square&labelColor=13316f)](#features)
[![Stars](https://img.shields.io/github/stars/leosu1245-cell/IDIATrue?style=flat-square&labelColor=13316f&color=9a5e94)](https://github.com/leosu1245-cell/IDIATrue/stargazers)

**[Website](https://www.idia.cc/)** · **[Download for macOS](https://github.com/leosu1245-cell/IDIATrue/raw/e238ad6bbb7406e56f5bc76a54cccc75d32eb915/IDIA-v1.1.3-build2026100425-beta.dmg)** · **[Quick start](#quick-start)** · **[简体中文](README.zh-CN.md)** · **[Report an issue](https://github.com/leosu1245-cell/IDIATrue/issues)**

</div>

---

## A moment of control before you send

An email to polish. A document to summarize. A screenshot with contact details. AI needs the context for your task; some of the personal information inside it may not need to be shared.

**IDIA brings privacy review into your AI workflow.** Scan text or documents locally, choose what to redact, inspect the result, then share. In supported browser workflows, Browser Helper also reviews attachments and guards recognized ChatGPT Send actions.

> **Scan → Review → Redact → Inspect → Share**<br>
> Keep the context. Protect the private details.

<a id="features"></a>

## Built around everyday AI work

| Capability | What you can do |
| :--- | :--- |
| **Local text redaction** | Scan a draft in Text scrubber, select sensitive findings, and copy the censored result. |
| **Document scanning & OCR** | Scan TXT, PDF, DOCX, XLSX and supported image formats; review findings and save a separate censored copy. |
| **Browser content review** | Configure Browser Helper to review supported attachment entry points and recognized ChatGPT Send actions. |
| **Custom tags & groups** | Save your own tags and groups for information that matters in your workflow. |
| **Encrypted recovery** | Choose recoverable output and use Decode / Restore on the Mac holding the matching local key. |
| **Optional desktop text warnings** | Enable Accessibility-based checks for eligible text fields in supported desktop chat apps. |
| **An interface for daily use** | English, Simplified Chinese and Traditional Chinese; Day / Night appearance; an interactive first-launch walkthrough. |

**Use it for:** study and research materials, everyday emails, work documents, and reviewing sensitive content in text or attachments before using AI.

<a id="quick-start"></a>

## Start with a fictional email

### 1. Install in Applications

[Download IDIA 1.1.3 Beta](https://github.com/leosu1245-cell/IDIATrue/raw/e238ad6bbb7406e56f5bc76a54cccc75d32eb915/IDIA-v1.1.3-build2026100425-beta.dmg), open the DMG, drag **IDIA.app** to **Applications**, and launch that installed copy. Copy the included `Samples` folder to your Mac if you want to try document scanning.

### 2. Run your first local scan

Open **Text scrubber** and enter this fictional example:

```text
Please contact alex@example.com about the demo.
```

Review and select the email finding. Choose **Copy Censored Only**, then paste into a local note to inspect the result. The first-launch walkthrough uses in-memory examples; this separate scan exercises the actual text workflow.

### 3. Try a document, then connect your browser

Open `Samples/SAMPLE.txt` in **Document scanner**, choose what to censor, and save a separate copy. For browser review, open **Browser protection**, configure the matching Helper, check its connection, and reload your chatbot tab.

**[Read the complete setup tutorial →](IDIA-SETUP-TUTORIAL.txt)**

<a id="browser-support"></a>

## Enable protection for your workflow

Text and document scanning are available inside the installed app. Browser review requires separate Helper setup. Optional desktop warnings require Accessibility permission.

| Workflow | Setup | Current scope |
| :--- | :--- | :--- |
| **Chrome / Edge / Opera** | Prepare the Helper in IDIA, then load the unpacked extension in browser Developer mode | Supported website attachment entry points and recognized ChatGPT Send actions. |
| **Firefox** | Configure in IDIA, then load the temporary add-on | Reload after Firefox restarts; this package is not a permanent browser-store add-on. |
| **Safari** | Enable the embedded extension in Safari settings and grant access to the intended site | Keep IDIA open; extension availability on a new Mac remains unverified. |
| **Desktop chat apps** | Grant Accessibility permission and enable supported apps individually | Advisory text warnings; **does not block Send or attachments**. |

Confirm **Helper 0.2.3** is loaded and **Check connection** succeeds, then test the actual workflow with fictional content. Coverage depends on the site, editor and attachment entry point; one successful test does not establish protection everywhere.

<a id="privacy"></a>

## You make the sharing decision

- **Process locally first.** Local text and document scanning and OCR are included in this version. Scanning inside IDIA does not require desktop monitoring.
- **Choose what to redact.** Review findings and final output. Save a separate censored file and keep your original.
- **Choose whether to include recovery data.** `Copy Censored Only` excludes recovery data. `Copy with Recovery` includes an encrypted original that requires the matching private key.
- **Recovery keys stay on the originating Mac.** The private key remains in that Mac's Keychain. Copying the DMG or syncing a file does not transfer it; this version does not provide key transfer or sync.
- **Recovery is explicit.** `Decode` restores content when requested. `Save Original As` writes a permanent uncensored copy. `Clear and Lock` does not delete saved originals or erase text already copied to the clipboard.

<details>
<summary><strong>What should I know about attachments and recoverable files?</strong></summary>

- `Censor and attach` may upload the approved file to the website before a chat message is sent.
- `Keep blocked` withholds the intercepted file. `Ignore` allows the original content; it does not redact it.
- Recoverable output can contain an **encrypted copy of the entire original**. Editing or converting the output may remove recovery data. Redaction labels alone cannot restore an original.
- A blocked or unsupported document has not been established as safe. Follow the app's explanation.

</details>

<a id="download"></a>

## Download & release details

| Item | Current public package |
| :--- | :--- |
| **Version** | 1.1.3 Beta · Build `2026100425` |
| **System** | macOS 14 or later |
| **Architecture** | Apple silicon + Intel (Universal binary) |
| **Browser Helper** | 0.2.3 |
| **Installer** | [IDIA-v1.1.3-build2026100425-beta.dmg](https://github.com/leosu1245-cell/IDIATrue/raw/e238ad6bbb7406e56f5bc76a54cccc75d32eb915/IDIA-v1.1.3-build2026100425-beta.dmg) · approximately 6.2 MB |
| **Release notes** | [RELEASE-NOTES.txt](RELEASE-NOTES.txt) |

<details>
<summary><strong>Verify the installer with SHA-256</strong></summary>

Run in the download directory:

```bash
shasum -a 256 IDIA-v1.1.3-build2026100425-beta.dmg
```

SHA-256 of the installer currently in this repository:

```text
91f23bb94a338f27289620c2bfd27e76cfd3b741c66c2d3258815900cf245a9f
```

This checks file consistency; it is not Apple notarization or a security audit.

</details>

### Current beta status

This is a downloadable beta package. As documented in the release notes, **public notarization, installation on another Mac, and complete end-to-end acceptance of the current build are not yet established or complete**. Inspect detection and redaction results before sharing, including the visible output of PDF, Office and image files.

Native Codex attachment interception, the Kimi writeback prototype, image-vision hardening and Always show Review are not included. See the [release notes](RELEASE-NOTES.txt) for the detailed status.

<details>
<summary><strong>macOS cannot verify the developer on first launch?</strong></summary>

First confirm you trust the publisher and download. macOS may offer **System Settings → Privacy & Security → Open Anyway** for a trusted copy. If macOS reports malware or damage, or your organization blocks installation, contact the publisher or administrator. Some signing issues require a corrected package.

See [Apple's official instructions](https://support.apple.com/en-nz/102445).

</details>

## Repository & feedback

This repository currently distributes the **macOS beta installer and user documentation**. It includes an Xcode project file, but not the complete application source, and does not declare an open-source license. It is not currently published as an open-source project that can be built from this repository.

Bug reports, feature ideas and compatibility feedback are welcome through [GitHub Issues](https://github.com/leosu1245-cell/IDIATrue/issues). Please include:

- IDIA version and build, plus Helper version;
- macOS and browser or desktop app versions;
- reproduction steps using fictional content, expected behavior and actual results.

Do not include real sensitive content, recovery keys or unredacted private screenshots in public issues. For installation, connection and recovery problems, start with the [setup tutorial's troubleshooting section](IDIA-SETUP-TUTORIAL.txt).

---

<div align="center">

**Want more control over what you share with AI? Give IDIA a Star.**

Stars help others discover the project. Specific feedback helps us improve it.

**[Website](https://www.idia.cc/) · [Download](https://github.com/leosu1245-cell/IDIATrue/raw/e238ad6bbb7406e56f5bc76a54cccc75d32eb915/IDIA-v1.1.3-build2026100425-beta.dmg) · [Share feedback](https://github.com/leosu1245-cell/IDIATrue/issues) · [简体中文](README.zh-CN.md)**

</div>
