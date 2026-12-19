# IDIA by IORA

**在 AI 看到之前，保护你的数据。**

[English](README.md) · [官网](https://idia.cc/) · [下载 macOS 2.1 预览版](https://github.com/leosu1245-cell/IDIATrue/releases/download/v2.1.0/IDIA-by-IORA-v2.1.0-macOS-arm64.zip) · [校验文件与源代码](https://github.com/leosu1245-cell/IDIATrue/releases/tag/v2.1.0)

![隐私中心深色外观](docs/screenshots/Privacy-Center-Dark.png)

[浅色外观](docs/screenshots/Privacy-Center-Light.png) · [文本脱敏](docs/screenshots/Text-Review.png) · [文件扫描](docs/screenshots/File-Scanner.png)

## 安装和兼容性

上方下载和截图对应已发布的 **2.1**。要体验自动识别应用等新功能，请[从源码构建](#构建和测试) **2.3 本地预览版**。

在配备 Apple 芯片且运行 macOS 14 或更高版本的 Mac 上，将 ZIP 解压并把 **IDIA by IORA.app** 拖入「应用程序」。这个预览版采用本机临时签名，未经 Apple 公证。macOS 可能阻止打开，也可以按下方说明从源码构建。

此分支提供独立实现的 SwiftUI 客户端，沿用 [IDIA 官网](https://idia.cc/) 的品牌。它可以与 [1.1.3 Beta](https://github.com/leosu1245-cell/IDIATrue/tree/e238ad6bbb7406e56f5bc76a54cccc75d32eb915) 共存。两个版本的密钥和恢复格式不兼容。若有旧版生成的文件，请保留旧版用于还原。

## 2.1 的隐私中心

启动后进入隐私中心。点「检查文本」进入左右对照视图，也可以把单个受支持的文件拖到首页。已有草稿时可直接继续检查，粘贴覆盖前会请求确认。如果手动取消保护某一项，复制前会提示仍有多少项保持明文。

默认采用石墨深色外观。窗口右上角的日月按钮可快速切换深浅色。在「偏好设置」还能选择跟随系统、简体中文、繁体中文或英文。[主视觉素材及制作记录](Resources/Studio-Art.md) 随源码保留。

| 快捷键 | 操作 |
| --- | --- |
| ⌘K | 搜索功能。用方向键选择并按回车打开 |
| ⌘1 至 ⌘9 | 按侧栏顺序直达九个页面 |
| ⌃⌘S | 展开或收起侧栏 |
| ⌘[ | 返回上一个页面 |
| ⌘O | 选择文件进行扫描 |
| ⇧⌘C | 在文本页复制脱敏文本 |
| ⌘S | 在文件检查页另存副本 |
| ⇧⌘L | 确认后清空并锁定当前工作区 |

## 快速体验

从「应用程序」打开 **IDIA by IORA**。新版默认简体中文，右上角的问号可以重放交互演示。扫描、OCR、加密和恢复均在本机进行。放入 iCloud Drive 的文件可能由系统同步。真实私密资料建议放在本机不同步的目录。

1. 在「文本脱敏」填入示例，查看邮箱和电话。把 Alex Chen 加到「临时标签」后勾选要隐藏的内容。普通复制只输出标记，附加恢复数据会同时复制完整原文的加密副本。
2. 在「文件扫描」打开[虚构的联系人示例](Examples/Shared/brief.txt)，核对选项并预览副本。另存时使用新文件名。受支持的输出格式可以附加加密原件，也可以另存密码备份。
3. 在「解密与还原」选择上一步的副本，或者粘贴完整恢复文本。若要保留 AI 的修改，解密后再粘贴带标记的结果，或选择返回的文本、DOCX 和 XLSX。仅完全匹配的标记会被还原。检查重复、缺失或错位的内容。用后选择「清除并锁定」。
4. 在「Agent 隐私防护 → 高级设置」运行本地自检。自检用虚构邮箱和临时文本文件验证脱敏与目录访问限制。它在隔离目录使用默认规则，不向外部模型发送数据。

## 2.3 本地预览版的自动防护

首次启动时，IDIA 根据应用签名和 Bundle ID 识别 WorkBuddy、WorkBuddy AI、Cursor 或 Grok Build（共用同一 ID）、ChatGPT · Codex 和 Claude。内置规则直接生效，需要保护的姓名或项目代号可另加到「自定义标签」。

1. 按 **⌘8** 打开「应用与授权」，授予 macOS 辅助功能权限。已识别的应用会自动开启草稿提醒，手动关闭的选择会保留。提醒只检查前台应用中获得焦点、可写的多行文本框，无法阻止原生发送、上传或读取文件。
2. 按 **⌘6** 进入「Agent 隐私防护」，在「自动防护」点「准备接入」。核对并确认后，IDIA 只为已识别的客户端新建缺少的用户级配置，已有文件保持原样。请让客户端重新加载配置，按提示审核信任，再用虚构数据验证。

| 客户端 | 默认配置位置 | 检查范围 |
| --- | --- | --- |
| WorkBuddy | `~/.workbuddy/mcp.json` | 只检查提交给 IDIA MCP 工具的文本，无文件权限 |
| Codex | `~/.codex/hooks.json` | 提示词和受支持的工具参数 |
| Cursor / Grok Build | `~/.cursor/hooks.json` | 仅通过 `beforeSubmitPrompt` 检查提示词 |
| Claude Code | `~/.claude/settings.json` | 提示词和受支持的工具参数。仅检测到 CLI 时提供 |

MCP 默认自动脱敏，仅检查经 IDIA 转发的请求和响应。钩子命中一律拒绝，无法检查工具返回的文件正文。还可单独为 Codex 项目配置检查、设置文件收件夹或代理已有 MCP 工具。详见[接入与权限说明](GATEWAY.md)。

**网页端**需单独[安装浏览器扩展](Browser/README.md)并授予站点访问权限。扩展新增 `grok.com`，也支持 Claude（`claude.ai`）。Safari 扩展使用独立沙盒，未共享主程序词库或附件恢复公钥，开发签名可能限制加载。

## 数据、格式与限制

| 范围 | 实现与限制 |
| --- | --- |
| 检测 | 本地规则识别邮箱、常见电话、IPv4、中国身份证、美国 SSN、通过校验的银行卡、部分凭据和自定义词。姓名和内部代号建议手工标记。误报、漏报都可能发生。未勾选项会保留明文。 |
| 文本与表格 | 识别 TXT、MD、LOG、CSV、TSV、JSON、DOCX、XLSX。纯文本替换可能改变结构化数据语法。Office 处理跨样式段落、表格单元格及部分内嵌图片。被替换的公式单元格可能变为静态文本。宏、不安全压缩项和部分复杂结构会被拒绝。 |
| PDF 和图像 | 使用 PDFKit 和 Vision。图片导出 PNG，OCR 命中时可能遮盖整行。PDF 会栅格化并失去可搜索文字，必须检查输出。图片和 PDF 使用加密原件恢复，不支持对改写后的像素逐标记还原。 |
| 容量 | App 输入上限 150 MiB，Office 最多 10,000 项，解压合计不超过 500 MiB。浏览器文件和 MCP 文本有更低的独立限制。 |
| 恢复 | 可嵌入恢复数据的文件包括 TXT、MD、LOG、DOCX、XLSX、PNG 和 PDF。AES-GCM 密钥保存在本机钥匙串。浏览器宿主使用 Curve25519 公钥封装。独立密码备份使用 PBKDF2-HMAC-SHA256 和 AES-GCM。仅支持新版格式，旧版资料请用原版解密。标记本身不含原值，编辑或转换后可能丢失恢复数据。 |
| 本机存储 | 标签组和可选审计记录保存在用户应用支持目录的 IDIA by IORA 子目录。标签按明文保存。网关日志包含时间、方法、工具名、方向、决定和数量。临时预览会生成本地文件，关闭预览所在页面、清除并锁定或正常退出时清理。锁定不会清除系统剪贴板或永久保存的文件。 |
| 分发 | 交付包适配当前 Apple Silicon Mac，最低目标 macOS 14，本地临时签名。未使用 Developer ID 进行正式分发或 Apple 公证。 |

## 构建和测试

打开根目录的 **IDIA.xcodeproj** 并运行共享方案 **IDIA**，或者用 Xcode 打开 **Package.swift** 查看模块和单测。共享方案会调用 SwiftPM 和打包脚本，生成含 MCP 网关、钩子程序、本机宿主与 Safari 扩展的应用。只运行 SwiftPM 主可执行目标不会自动组装全部资源。

Xcode 从本机的构建产物目录运行应用。单独运行构建脚本时，应用写入 `~/Library/Caches/cc.idia.iora.mac/Build/Release/`。两种方式都会在项目中生成 `dist/IDIA-by-IORA-macOS.zip`。iCloud Drive 可能为展开的应用包添加 Finder 信息，影响严格签名校验。请保留 ZIP 格式，安装时在本机非同步目录解压。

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
node Scripts/test-browser.cjs .build/release/idia-host --dom
```

构建使用 Xcode、Swift 和 macOS 系统框架。最后一项额外需要 Playwright 和 Chrome。Vision 测试需要本机服务可用。部分样本测试需要从团队 DMG 将 Samples 放到 Reference/Samples。测试用例不会连接真实 AI 账号。
