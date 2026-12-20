<div align="center">

<a href="https://www.idia.cc/"><img src="docs/assets/hero.svg" alt="IDIA — 在 AI 看到之前，保护你的数据。本地扫描、主动审查、由你掌控。" width="100%" /></a>

# IDIA

此分支保留 **IDIA 1.1.3 Beta**。新版 Mac 应用请前往 **[IORA](https://github.com/leosu1245-cell/IDIATrue/tree/IORA)**。

### 在 AI 看到之前，保护你的数据。

面向 macOS 的 AI 隐私助手：在你把文本与文档交给 AI 之前，帮助你发现敏感信息、审查脱敏结果，并决定分享什么。

[![macOS](https://img.shields.io/badge/macOS-14%2B-13316f?style=flat-square&labelColor=13316f&logo=apple&logoColor=white)](#download)
[![Universal](https://img.shields.io/badge/Apple_silicon_%2B_Intel-Universal-13316f?style=flat-square&labelColor=13316f)](#download)
[![Beta](https://img.shields.io/badge/version-1.1.3_Beta-6d72b4?style=flat-square&labelColor=13316f)](RELEASE-NOTES.txt)
[![Languages](https://img.shields.io/badge/UI-English_·_简体中文_·_繁體中文-6d72b4?style=flat-square&labelColor=13316f)](#features)
[![Stars](https://img.shields.io/github/stars/leosu1245-cell/IDIATrue?style=flat-square&labelColor=13316f&color=9a5e94)](https://github.com/leosu1245-cell/IDIATrue/stargazers)

**[官方网站](https://www.idia.cc/)** · **[下载 macOS Beta](https://github.com/leosu1245-cell/IDIATrue/raw/e238ad6bbb7406e56f5bc76a54cccc75d32eb915/IDIA-v1.1.3-build2026100425-beta.dmg)** · **[快速上手](#quick-start)** · **[English](README.md)** · **[反馈问题](https://github.com/leosu1245-cell/IDIATrue/issues)**

</div>

---

## 在点击发送之前，多一次主动选择

一段待润色的邮件、一份准备总结的文档、一张包含联系方式的截图——你希望 AI 理解任务，里面的每一项个人信息却未必都需要被分享。

**IDIA 把隐私审查放进使用 AI 的流程里。** 先在本机扫描文本或文档，选择需要隐藏的信息，检查输出，再交给 AI。在已支持的浏览器流程中，Browser Helper 还能对附件和识别到的 ChatGPT 发送操作发起审查。

> **扫描 → 审查 → 脱敏 → 检查 → 分享**<br>
> 保留上下文，保护隐私细节。

<a id="features"></a>

## 为日常 AI 工作流设计

| 能力 | 你可以做什么 |
| :--- | :--- |
| **本地文本脱敏** | 在 Text scrubber 中扫描草稿，逐项选择发现的敏感信息，复制脱敏后的文本。 |
| **文档扫描与 OCR** | 扫描 TXT、PDF、DOCX、XLSX 及支持的图像格式，审查结果并另存脱敏副本。 |
| **浏览器内容审查** | 配置 Browser Helper 后，在支持的附件入口与识别到的 ChatGPT 发送流程中审查内容。 |
| **自定义标签与分组** | 保存自己的标签与分组，便于处理工作流中需要关注的内容。 |
| **加密恢复** | 选择包含恢复数据的输出时，可在持有匹配本地密钥的 Mac 上通过 Decode / Restore 恢复原文。 |
| **可选桌面文本提醒** | 为支持的桌面聊天应用开启辅助功能检查，审查符合条件的输入框中的文本。 |
| **适合日常使用的界面** | 英文、简体中文、繁体中文界面，Day / Night 外观，以及交互式首次使用引导。 |

**适用场景：** 整理学习与研究材料、润色日常邮件、总结工作文档，以及在使用 AI 前检查文本与附件中的敏感信息。

<a id="quick-start"></a>

## 从一条虚构邮箱开始

### 1. 安装到 Applications

[下载 IDIA 1.1.3 Beta](https://github.com/leosu1245-cell/IDIATrue/raw/e238ad6bbb7406e56f5bc76a54cccc75d32eb915/IDIA-v1.1.3-build2026100425-beta.dmg)，打开 DMG，将 **IDIA.app** 拖入 **Applications（应用程序）**，再从应用程序目录启动。需要测试文档时，将 DMG 中的 `Samples` 文件夹复制到本机。

### 2. 完成第一次本地扫描

打开 **Text scrubber**，输入这段虚构内容：

```text
Please contact alex@example.com about the demo.
```

审查邮箱检测项，选中需要隐藏的内容，再用 **Copy Censored Only** 复制结果，粘贴到本地笔记中检查。首次引导是内存中的演示；关闭引导后完成这一步，才是在实际使用文本扫描。

### 3. 试试文档，再按需连接浏览器

在 **Document scanner** 中打开 `Samples/SAMPLE.txt`，选择脱敏项并保存独立副本。需要浏览器审查时，再进入 **Browser protection**，完成对应浏览器的 Helper 配置，检查连接并刷新聊天页面。

**[阅读完整安装与配置教程 →](IDIA-SETUP-TUTORIAL.txt)**

<a id="browser-support"></a>

## 浏览器与桌面：按工作流开启

安装 App 后，可直接使用 App 内的文本与文档扫描。浏览器审查需要单独配置 Helper；桌面提醒需要按需授权辅助功能权限。

| 使用方式 | 配置方式 | 当前范围 |
| :--- | :--- | :--- |
| **Chrome / Edge / Opera** | 在 App 中准备 Helper，然后在浏览器开发者模式下加载解压的扩展 | 支持的网页附件入口，以及识别到的 ChatGPT 发送操作。 |
| **Firefox** | 在 App 中配置后，加载临时附加组件 | 重启 Firefox 后需要重新加载；本包不是商店永久安装版。 |
| **Safari** | 在 Safari 设置中启用 App 内嵌扩展，授予目标网站权限 | 使用时保持 IDIA 开启；新 Mac 上的扩展可用性仍待验证。 |
| **桌面聊天应用** | 授予辅助功能权限，并逐个开启支持的应用 | 提供文本提醒，**不拦截发送或附件**。 |

浏览器端应确认 **Helper 0.2.3** 已加载、**Check connection** 成功，再用虚构内容测试实际流程。支持情况取决于网站、输入框和附件入口；不能将一次成功测试理解为所有页面都受保护。

<a id="privacy"></a>

## 隐私处理，由你确认

- **先在本地处理。** 文本、文档扫描与 OCR 是当前版本提供的本地能力；使用 App 内扫描无需开启桌面监控。
- **选择需要隐藏的内容。** 审查检测项与最终输出，并为文件保存单独副本，保留原件。
- **区分普通脱敏与可恢复输出。** `Copy Censored Only` 不包含恢复数据；`Copy with Recovery` 包含加密原文，需要匹配的私钥才能恢复。
- **恢复密钥留在原 Mac。** 私钥保存在生成输出的 Mac 的 Keychain 中；复制 DMG 或同步文件不会迁移密钥。当前版本不提供密钥转移或同步。
- **分享与恢复都是明确操作。** `Decode` 显式恢复内容；`Save Original As` 会写出未脱敏的永久副本。`Clear and Lock` 不会删除已经保存的原件或清除已经复制到剪贴板的文本。

<details>
<summary><strong>浏览器附件和恢复文件需要注意什么？</strong></summary>

- `Censor and attach` 可能在聊天消息发送前，就将你批准的文件上传给网站。
- `Keep blocked` 保持拦截；`Ignore` 放行原始内容，不等于脱敏。
- 可恢复输出可能包含**整个原文件的加密副本**；编辑或转换格式可能移除恢复数据。只有脱敏标签不能恢复原文。
- 被阻止或无法安全处理的文档，不代表已通过扫描。请查看 App 给出的说明。

</details>

<a id="download"></a>

## 下载与版本

| 项目 | 当前公开包 |
| :--- | :--- |
| **版本** | 1.1.3 Beta · Build `2026100425` |
| **系统** | macOS 14 或更新版本 |
| **架构** | Apple silicon + Intel（Universal binary） |
| **Browser Helper** | 0.2.3 |
| **安装包** | [IDIA-v1.1.3-build2026100425-beta.dmg](https://github.com/leosu1245-cell/IDIATrue/raw/e238ad6bbb7406e56f5bc76a54cccc75d32eb915/IDIA-v1.1.3-build2026100425-beta.dmg) · 约 6.2 MB |
| **版本说明** | [RELEASE-NOTES.txt](RELEASE-NOTES.txt) |

<details>
<summary><strong>校验安装包 SHA-256</strong></summary>

在下载目录运行：

```bash
shasum -a 256 IDIA-v1.1.3-build2026100425-beta.dmg
```

本次仓库安装包的 SHA-256：

```text
91f23bb94a338f27289620c2bfd27e76cfd3b741c66c2d3258815900cf245a9f
```

此校验用于核对文件一致性，不代替 Apple 公证或安全审计。

</details>

### 当前 Beta 状态

本版本提供可下载的安装包。按照随包发布说明，**公开公证、其他 Mac 上的安装验证，以及当前构建的完整端到端验收尚未确立或完成**。检测与脱敏结果应在分享前检查，尤其是 PDF、Office 文档及图片的实际输出。

本版本不包含原生 Codex 附件拦截、Kimi 写回原型、image-vision hardening 或 Always show Review。详细状态以 [版本说明](RELEASE-NOTES.txt) 为准。

<details>
<summary><strong>macOS 首次启动提示无法验证开发者？</strong></summary>

先确认安装包来自你信任的发布者。macOS 可能在「系统设置 → 隐私与安全性」中提供「仍要打开」，仅对确认可信的副本使用。若系统提示恶意软件、文件损坏，或组织策略禁止安装，请联系发布者或管理员；部分签名问题需要发布者修复安装包。

参阅 [Apple 的官方说明](https://support.apple.com/en-nz/102445)。

</details>

## 仓库与反馈

本仓库目前用于分发 **macOS Beta 安装包与使用文档**。虽然包含 Xcode 工程文件，但尚未提供完整应用源码，也未声明开源许可证；当前不作为可从源码构建的开源项目发布。

欢迎通过 [GitHub Issues](https://github.com/leosu1245-cell/IDIATrue/issues) 提交问题、功能建议或兼容性反馈。问题报告请附上：

- IDIA 版本与 Build、Helper 版本；
- macOS 版本、浏览器或桌面应用版本；
- 使用虚构内容的复现步骤、预期行为与实际结果。

请勿在公开 Issue 中附上真实敏感内容、恢复密钥或未经处理的私人截图。安装、浏览器连接和恢复问题也可先查阅 [完整教程中的故障排查](IDIA-SETUP-TUTORIAL.txt)。

---

<div align="center">

**如果你也希望在使用 AI 时，多一份对隐私的掌控，欢迎给 IDIA 一个 Star。**

Star 帮助更多人发现项目；具体的使用反馈，帮助我们把它做得更好。

**[官方网站](https://www.idia.cc/) · [下载体验](https://github.com/leosu1245-cell/IDIATrue/raw/e238ad6bbb7406e56f5bc76a54cccc75d32eb915/IDIA-v1.1.3-build2026100425-beta.dmg) · [提交反馈](https://github.com/leosu1245-cell/IDIATrue/issues) · [English](README.md)**

</div>
