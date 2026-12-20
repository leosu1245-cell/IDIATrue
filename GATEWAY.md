# IORA · AI 隐私防护与 MCP 网关

[下载 v2.3.2 预览版](https://github.com/leosu1245-cell/IDIATrue/releases/download/v2.3.2/IORA-v2.3.2-macOS-arm64.dmg) · [版本说明](https://github.com/leosu1245-cell/IDIATrue/releases/tag/v2.3.2) · [快速入门](README.zh-CN.md) · [构建和测试](#构建和测试)

本版适用于运行 macOS 14 或更高版本的 Apple 芯片 Mac。应用采用临时签名（ad hoc），未经 Apple 公证，macOS 可能阻止打开。将应用从 DMG 拖入「应用程序」，再从 `/Applications/IORA.app` 启动，自动接入使用这个固定位置。

`idia-mcp` 是一个由 MCP 客户端拉起的 macOS 命令行程序。它通过标准输入和输出读写 JSON-RPC，所有扫描在本机完成。它可以直接提供受限的本地工具，也可以作为现有 MCP 服务的前置代理。

**保护范围由接入方式决定。** 只有经过该进程的调用才会被审查。给同一个 Agent 保留文件系统、终端、网络或原服务的直连权限，仍然可能绕过 IORA。接入前先用虚构样本验证，再关闭不需要的直连入口。外部服务保留自身的系统权限，请只运行可信的可执行文件。IORA 无法限制外部服务自行访问网络或文件。

## 从旧版升级

IORA 2.3.2 沿用原有的应用标识、钥匙串和本地数据目录。旧版的应用支持目录仍名为 `IDIA by IORA`。保留这个目录才能继续使用已有设置。命令名 `idia-mcp`、`idia-hook`、`idia-host` 和工具标识保持兼容。

1. 退出旧版，安装并启动 `/Applications/IORA.app`。现有客户端配置不会被自动覆盖，旧版程序请先保留。
2. 如已接入智能体，请在客户端的连接或钩子设置中核对命令。仅将旧应用路径 `/Applications/IDIA by IORA.app/Contents/MacOS/` 改为 `/Applications/IORA.app/Contents/MacOS/`，保留其余参数及引号。自定义连接器也需检查。旧版 CASE-042 示例服务会核对网关路径，升级时请用新版源码重新构建该示例服务。
3. 如已使用浏览器扩展，在「浏览器保护」中重新准备扩展，再到浏览器重新加载。客户端重启并完成信任确认后，按下文用模拟资料验证。确认原有连接都不再依赖旧版后再移除旧应用。

## 连接与验证

按 **⌘6** 打开「AI 隐私防护」。在「概览」连接客户端，在「安全文件夹」设置「收件夹」和「共享文件夹」，在「防护记录」核对已记录的事件。右上角「防护设置」可调整文件与 MCP 策略。展开其中的「高级设置」可查看项目接入、MCP 配置、技术日志和本地自检。

内置规则默认开启，可识别邮箱、常见电话、IPv4、中国身份证号、美国 SSN、部分银行卡号和凭据。姓名、内部代号或特定短语可在「自定义标签」（⌘5）添加，记得启用分组。标签按明文保存在本机，建议仅添加确实需要保护的词。规则只能作用于交给 IORA 的内容。

### 第一步，确认应用和权限

首次启动时，IORA 会核对签名和 Bundle ID，识别 WorkBuddy、WorkBuddy AI、Cursor 或 Grok Build（共用同一 ID）、ChatGPT · Codex 和 Claude。需要桌面提醒时，在「概览」点「前往授权」，授予 macOS 辅助功能权限。已识别的应用默认开启提醒，可在「输入提醒」（⌘8）逐项关闭，选择会保留。

输入提醒只检查前台应用中获得焦点、可写的多行编辑框，无法阻止原生发送、上传或文件读取，也不写入防护记录。MCP 服务和钩子可独立使用，无需辅助功能权限。网页端请打开「浏览器保护」（⌘7），另行[安装浏览器扩展](Browser/README.md)并授予站点权限。Safari 扩展使用独立沙盒，不读取主应用的标签，也不添加附件恢复数据。临时签名可能限制加载。

### 第二步，准备用户级接入

只有检测到可接入的客户端，「AI 隐私防护 → 概览」才会显示「连接应用」。点开后核对客户端和路径，再确认创建。用户级设置影响对应客户端的所有项目。IORA 只为已识别的客户端新建缺少的配置文件。已有文件不会被合并或覆盖。仅识别到应用或授予辅助功能权限都不会写入客户端配置。

| 客户端 | 默认配置文件 | 新配置的范围 |
| --- | --- | --- |
| WorkBuddy | `~/.workbuddy/mcp.json` | 添加只提供 `idia_redact` 的文本 MCP 服务。无文件读取权限，也不会拦截普通对话或其他工具 |
| Codex | `~/.codex/hooks.json` | 在 `UserPromptSubmit` 和 `PreToolUse` 检查提示词与受支持的工具参数。若 IORA 读到有效的绝对路径 `CODEX_HOME`，则用该目录下的 `hooks.json` |
| Cursor / Grok Build | `~/.cursor/hooks.json` | 只为 Agent 窗口配置 `beforeSubmitPrompt`，检查提示词，不检查工具调用或终端界面 |
| Claude Code | `~/.claude/settings.json` | 仅发现 `claude` 命令行程序后提供。检查 `UserPromptSubmit` 和 `PreToolUse`，不覆盖 Claude 普通聊天 |

### 第三步，在客户端验证

让客户端重新加载配置，核对它要求信任的命令和路径。若已有配置被保留，请检查其中是否已有 IORA。WorkBuddy 可在自定义连接器中手动添加[文本工具](Examples/IORA-text.json)。单凭配置文件存在无法确认检查已生效。

1. 在「防护设置 → 高级设置」运行本地自检。自检使用临时样本和默认规则，验证文本脱敏、文件脱敏和越界读取拦截，不会向外部模型发送数据。它不验证客户端是否实际加载了配置。
2. 使用虚构邮箱 `alex@example.com` 测试。WorkBuddy 需实际调用 `idia_redact`，默认策略下应收到占位符。启用钩子的客户端应在提交前阻止这条提示词。若客户端未加载检查，测试文本可能正常发出。
3. 在「防护记录」核对时间、处理决定和命中数。自动创建的 WorkBuddy 配置启用了本机审计。手动添加的文本工具示例未指定 `--audit`，因此不会生成 MCP 记录。

**钩子命中一律拒绝**，不会改写命令或自动批准。Codex 和 Claude Code 通过退出码 2 阻止操作，Cursor 通过 `continue: false` 拒绝提示词。Cursor 和 Claude Code 还会检查客户端提供的附件路径，不读取附件。钩子无法检查工具返回的文件正文，也无法控制客户端自身的本地历史。客户端未加载、未信任或跳过钩子时，检查不会运行。

自动配置调用应用包内的 `Contents/MacOS/idia-hook`。Codex 使用默认入口。[Cursor 协议](https://cursor.com/docs/agent/hooks)使用 `--cursor` 和 `failClosed: true`。[Claude Code 协议](https://code.claude.com/docs/en/hooks)使用 `--claude-code` 和 `onFailure: "block"`，后者需要 Claude Code v2.1.295 或更高版本。旧客户端遇到启动错误或超时可能继续执行。应用不会替用户信任检查程序。

## MCP 和安全文件夹策略

MCP 默认自动脱敏。按 ⌘6 打开右上角「防护设置」更改策略，网关在调用和返回前分别读取当前设置。未命中时遵守原工具的授权要求，命中时按下表处理。

| 规则 | 经网关的工具 | 安全文件夹 |
| --- | --- | --- |
| 自动脱敏 | 在交付前替换命中值 | 生成不含恢复块的独立副本 |
| 先询问我 | 只允许本次脱敏交付，拒绝或超时会阻止这一方向的数据 | 在应用中确认后再写入「共享文件夹」 |
| 直接拦截 | 阻止该请求或结果 | 不交付该版本 |

响应阶段的拦截无法撤销已经执行的工具操作。更改策略不会追回历史副本。保护设置文件在用户应用支持目录的 `IDIA by IORA/agent-guard.json`。缺省行为为自动脱敏，损坏的设置会导致调用失败。打开命中跳转后，已安装在应用程序目录中的 IORA 通过固定 URL 打开防护页，不在 URL 中传递原文、路径或命中详情。MCP 需要配置本机审计路径才能在页面中展示对应记录。高级设置的审计开关仅影响新导出的配置。收件夹和项目钩子会在本机记录决定和命中数。

### 自动交付文件

在「AI 隐私防护 → 安全文件夹」创建「收件夹」和「共享文件夹」。把原件放在「收件夹」第一层，只向 Agent 开放「共享文件夹」。仅在 IORA 运行且监控开启期间处理本机 TXT、MD 和简单 DOCX，单文件上限为 8 MiB。Word 仅重建可核验的文本，保留复杂版式请使用手动文件扫描。未命中的正文会原样交付。先用模拟资料确认自定义规则，再使用正式资料。

处理状态按文件名与内容生成不含明文的标记，重启、暂停、删除输出或修改标签不会让同名同内容的文件自动重投。需要再次交付时，请改名重新投递。IORA 只在「共享文件夹」新增副本，不改写已有文件，也不监控 Agent 对副本的后续修改。

### 只为单个 Codex 项目接入

如只需保护一个项目，可跳过用户级配置，在「防护设置 → 高级设置」选择 Codex 项目接入。IORA 仅创建所选项目内的 `.codex/hooks.json`，保留已有同名文件。在 Codex 审核并信任后再创建任务。停用时在客户端禁用相应钩子，或移除 IORA 创建且未经修改的项目配置。详见 [Codex Hooks 文档](https://learn.chatgpt.com/docs/hooks)。

### 引导 WorkBuddy 选择工具

WorkBuddy 支持的项目可通过项目内的[规则](https://www.workbuddy.cn/docs/ide/User-guide/Rules)指定已有连接器，使日常问题无需重复写工具名。项目规则引导 Agent 选择工具，不能禁止应用绕行。模拟案卷的专用工具与固定样本说明见 [WorkBuddy 示例](Examples/WorkBuddyCase/README.md)。

## 构建和测试

用 Xcode 打开根目录的 **IORA.xcodeproj**，运行共享的 **IORA** 方案，或在项目根目录执行下面的构建脚本。两种方式都会将主程序、MCP 网关、钩子程序、浏览器宿主和 Safari 扩展组装为 `dist/IORA-macOS.zip`。直接运行 SwiftPM 的主程序目标不会组装完整应用。

命令行构建将展开的应用放在 `~/Library/Caches/cc.idia.iora.mac/Build/Release/`，Xcode 使用本机的构建产物目录。建议在非同步目录解压应用。iCloud Drive 可能为展开的应用包添加额外的 Finder 元数据，影响签名校验。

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

构建需要 Xcode。测试还使用 Python 3 和 Node.js。Vision 测试要求本机服务可用，浏览器 DOM 测试需另装 Chrome 和 Playwright，在最后一条命令后加 `--dom`。缺少 `Reference/Samples` 时会跳过依赖旧版样本的测试。样本见[原版 Beta 安装镜像](https://github.com/leosu1245-cell/IDIATrue/blob/e238ad6bbb7406e56f5bc76a54cccc75d32eb915/IDIA-v1.1.3-build2026100425-beta.dmg)。[主视觉素材及制作记录](Resources/Studio-Art.md)随源码保留。

网关测试会创建临时样本并启动实际子进程，在模拟服务端检查收到的消息，同时核对返回文本和审计日志。覆盖文件越界、符号链接和硬链接、双向脱敏、文本分段、发现列表、资源前缀、拒绝策略、取消和协议错误。钩子测试使用模拟事件，客户端实际加载和授权需另行验证。审批弹窗的点击需要在登录的 Mac 图形会话中验证。

要体验逐次确认，可先运行 `python3 Scripts/make-demo.py` 生成仅适用于本机的配置，再运行 `python3 Scripts/demo-approval.py`，尝试读取示例文件 `brief.txt`。移动项目后需重新生成配置。

## 手动文件检查与恢复

以下限制适用于桌面应用的「文件扫描」，安全文件夹、MCP 只读工具和[浏览器扩展](Browser/README.md)各有独立的格式与容量限制。

| 范围 | 实现与限制 |
| --- | --- |
| 文本与表格 | 支持 TXT、MD、LOG、CSV、TSV、JSON、DOCX、XLSX。文本替换可能改变结构化数据语法。Office 文件支持跨样式段落、表格单元格和部分内嵌图片。替换后的公式单元格可能变成静态文本。宏、不安全压缩项和部分复杂结构会被拒绝。 |
| 图像与 PDF | 图像导出为 PNG，OCR 命中时可能遮盖整行。PDF 会栅格化并失去可搜索文字。务必复核输出。图片和 PDF 使用加密原件恢复，不支持逐标记还原改写后的像素。 |
| 容量 | 桌面文件输入上限 150 MiB。Office 最多 10,000 项，解压后合计不超过 500 MiB。 |
| 恢复 | TXT、MD、LOG、DOCX、XLSX、PNG、PDF 可附加恢复数据。可恢复副本包含加密原件，编辑或格式转换可能丢失恢复数据。恢复改写后的文本、DOCX 或 XLSX 时，只有完全匹配的标记才会被替换，请检查缺失、重复和错位。 |
| 密钥与存储 | AES-GCM 密钥使用本机钥匙串。浏览器宿主使用 Curve25519 公钥封装。独立密码备份使用 PBKDF2-HMAC-SHA256 和 AES-GCM。旧版密钥和恢复格式不兼容。「清除并锁定」不会清除系统剪贴板或另存的文件。 |

## 给 Agent 提供本地只读工具

在「AI 隐私防护 → 防护设置 → 高级设置」展开 MCP 配置并复制。使用下列常见 `mcpServers` 格式时，将示例中的授权目录替换为本机真实绝对路径。若移动了应用，也请修改 `command`。不同客户端的配置外层可能不同，通用字段是 `command` 和 `args`。

```json
{
  "mcpServers": {
    "idia": {
      "command": "/Applications/IORA.app/Contents/MacOS/idia-mcp",
      "args": ["--root", "/absolute/path/to/approved-folder"]
    }
  }
}
```

- 不加参数只提供 `idia_redact`。它接收 `{"text":"联系 alex@example.com"}` 并返回带随机标记的文本。如果原文已由云端模型接收，再调用此工具无法撤回已经披露的信息。
- 添加 `--root` 后提供 `idia_read_file`。让 Agent 调用 `{"path":"samples/note.txt"}`，文件内容在本机扫描后才进入 Agent 的上下文。使用独立的授权目录，避免把整个主目录或工作区交给 Agent。
- 仅读取最多 1 MiB 的 UTF-8 普通文件。只接受相对路径，拒绝点开头的路径分量、符号链接、多重硬链接、跨设备文件和含 NUL 的内容。通过固定目录文件描述符和 `openat` 打开，拒绝整个文件系统根目录。指定的根目录会在启动时解析为实际目录。
- 需要每次阅读前确认时，改用 `["--root","/absolute/path/to/approved-folder","--allow","idia_redact","--ask","idia_read_file"]`。窗口会列出授权目录和相对文件路径，默认按钮为拒绝。
- 本地文件工具不提供写入、执行、递归列举或原文恢复。扫描 Office 文件、PDF 和图像时请使用桌面应用。

## 为已有 MCP 服务器加上前置审查

将客户端中原服务的 `command` 换成网关的绝对路径。把原服务的可执行文件和参数按原顺序放在 `--` 之后。网关直接启动子进程，不对参数进行 shell 展开。

```json
{
  "mcpServers": {
    "guarded-service": {
      "command": "/Applications/IORA.app/Contents/MacOS/idia-mcp",
      "args": [
        "--allow", "search,lookup",
        "--ask", "save_draft",
        "--deny", "delete",
        "--resource-prefix", "docs://public/",
        "--", "/absolute/path/to/trusted-server", "serve"
      ]
    }
  }
}
```

想在没有第三方服务时试验真实进程之间的代理，可以把上面的参数换成 `["--allow","idia_read_file","--","/Applications/IORA.app/Contents/MacOS/idia-mcp","--root","/absolute/path/to/approved-folder"]`。前一个进程负责策略，后一个进程只读取授权目录。发现列表中应当只出现 `idia_read_file`。修改后重启对应 MCP 服务。

### 策略如何生效

1. 外部工具默认拒绝。按精确名称匹配，优先级依次为 `--deny`、`--ask`、`--allow`。不支持通配符。只对允许和待确认的工具返回发现信息。
2. `--allow` 仍会先扫描嵌套参数、数值和序列化的 JSON 文本。密码、令牌等敏感字段会整体替换。如果敏感值跨越同一数组中相邻的文本片段，网关会拒绝该消息。检测到敏感对象键、显式二进制载荷或无法安全改写的资源地址时也会拒绝。脱敏可能改变数值类型或语义。不要直接放行能执行任意命令、写文件或对外发送消息的宽权限工具。
3. `--ask` 显示本地程序、工具和将转发的脱敏参数。仅在选择「仅允许本次」后继续。超过 1,200 个字符、含不可见格式控制符、等待超过 30 秒或等待中收到新客户端消息的请求会被拒绝。审批依赖 macOS 图形会话。
4. `resources/list` 和 `resources/read` 仅允许配置的 URI 前缀。前缀须以 `/` 结束。百分号编码、点路径、查询参数和片段不进入此通道。禁止在身份、授权令牌或私密路径中使用资源 URI。
5. 下游返回的文本和对象再次在本机扫描。对图像、音频、二进制资源、需要追加交互的结果和未识别的内容块执行拒绝。下游错误详情、日志、通知及反向请求不会传给 Agent。已开始的下游操作可能在响应被拒绝、取消或超时后仍然生效。
6. 下游仅获得精简的 `PATH` 和 `LANG`。如确有需要，可在 `--` 前使用 `--pass-env NAME,OTHER_NAME` 显式传递指定环境变量。只向受信任的本地服务传递必要的授权，避免把密钥写进命令行或策略文件。

也可使用 `--policy /absolute/path/to/policy.json`。以下字段均为可选字符串数组，命令行和策略文件的同类列表会合并。未知字段和无效值会导致启动失败。文件中包含需要识别的自定义明文词，应存放在仅本人可读的本地目录，避免上传或同步。

```json
{
  "allow": ["search", "lookup"],
  "ask": ["save_draft"],
  "deny": ["delete"],
  "resourcePrefixes": ["docs://public/"],
  "terms": ["虚构项目代号"]
}
```

每次处理请求和下游响应时，网关还会读取桌面应用内已启用的标签。无法读取已有规则时拒绝继续。修改命令行策略或独立 JSON 策略文件后要重启对应 MCP 服务。

## 审计和限制

- 使用 `--audit /absolute/path/to/events.jsonl` 开启追加式日志，父目录需已存在。新文件权限为 `0600`。旧文件须为当前用户所有的私有普通文件。日志记录 UTC 时间、固定方法名、已批准的工具名、方向、决定和命中数，不保存路径、参数、结果、未知工具名或客户端标识。现有日志不会自动轮换。无法安全记录时网关停止。
- 同时最多有 16 个下游请求。每条消息上限 4 MiB，单个文本字段上限 1 MiB，嵌套深度上限 32，单个下游请求等待时间约 60 秒。异常、失联或超时后请核实操作状态再决定是否重试。
- 检测依赖规则，可能漏报或误报。加密、混淆、未知编码、跨消息拆分、自然语言中的身份线索和未配置的业务机密无法保证识别。网关不会把敏感原文映射回 Agent。客户端身份为协议自报，边界是本机可信配置的进程与工具策略。
- 实现的是 MCP stdio 的工具和文本资源子集。支持初始化握手，以及 2026-07-28 逐请求元数据和 `server/discover`。代理两端应采用兼容版本。未提供 HTTP、A2A、系统级流量截获、强身份认证或多轮授权链。

协议依据可查阅 MCP 官方的[标准输入输出传输](https://modelcontextprotocol.io/specification/2026-07-28/basic/transports/stdio)、[协议版本兼容性](https://modelcontextprotocol.io/specification/2026-07-28/basic/versioning)、[工具](https://modelcontextprotocol.io/specification/2026-07-28/server/tools)和[资源](https://modelcontextprotocol.io/specification/2026-07-28/server/resources)。
