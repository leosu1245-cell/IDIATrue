# IDIA · Agent 隐私网关

`idia-mcp` 是一个由 MCP 客户端拉起的 macOS 命令行程序。它通过标准输入和输出读写 JSON-RPC，所有扫描在本机完成。它可以直接提供受限的本地工具，也可以作为现有 MCP 服务的前置代理。

**保护范围由接入方式决定。** 只有经过该进程的调用才会被审查。给同一个 Agent 保留文件系统、终端、网络或原服务的直连权限，仍然可能绕过 IDIA。接入前先用虚构样本验证，再关闭不需要的直连入口。外部服务保留自身的系统权限，请只运行可信的可执行文件。IDIA 无法限制外部服务自行访问网络或文件。

## 在本地验证

在本项目目录运行以下命令。测试需要随 Xcode 提供的 Python 3，无需下载模型、使用在线账号或访问真实材料。

```sh
swift build --product idia-mcp
python3 Scripts/test-gateway.py .build/debug/idia-mcp
```

测试脚本会创建临时样本并启动实际子进程，在模拟服务端检查收到的原始消息，同时核对返回文本和审计日志。10 组检查覆盖本地文件越界、符号链接和硬链接、消息双向脱敏、文本分段、发现列表、资源前缀、拒绝策略、取消和协议错误。审批功能自动测试了过长预览的拒绝路径，弹窗的实际点击需要在登录的 Mac 图形会话中验证。

## 给 Agent 提供本地只读工具

在 IDIA 的「Agent 网关」页复制接入配置。使用下列常见 `mcpServers` 格式时，将示例中的共享目录替换为本机真实绝对路径。若移动了应用，也请修改 `command`。不同客户端的配置外层可能不同，通用字段是 `command` 和 `args`。

```json
{
  "mcpServers": {
    "idia": {
      "command": "/Applications/IDIA by IORA.app/Contents/MacOS/idia-mcp",
      "args": ["--root", "/absolute/path/to/approved-folder"]
    }
  }
}
```

- 不加参数只提供 `idia_redact`。它接收 `{"text":"联系 alex@example.com"}` 并返回带随机标记的文本。如果原文已由云端模型接收，再调用此工具无法撤回已经披露的信息。
- 添加 `--root` 后提供 `idia_read_file`。让 Agent 调用 `{"path":"samples/note.txt"}`，文件内容在本机扫描后才进入 Agent 的上下文。用单独的共享目录，避免把整个主目录或工作区交给 Agent。
- 仅读取最多 1 MiB 的 UTF-8 普通文件。只接受相对路径，拒绝点开头的路径分量、符号链接、多重硬链接、跨设备文件和含 NUL 的内容。通过固定目录文件描述符和 `openat` 打开，拒绝整个文件系统根目录。指定的根目录会在启动时解析为实际目录。
- 需要每次阅读前确认时，改用 `["--root","/absolute/path/to/approved-folder","--allow","idia_redact","--ask","idia_read_file"]`。窗口会列出授权目录和相对文件路径，默认按钮为拒绝。
- 本地文件工具不提供写入、执行、递归列举或原文恢复。扫描 Office 文件、PDF 和图像时请使用桌面应用。

## 为已有 MCP 服务器加上前置审查

将客户端中原服务的 `command` 换成网关的绝对路径。把原服务的可执行文件和参数按原顺序放在 `--` 之后。网关直接启动子进程，不对参数进行 shell 展开。

```json
{
  "mcpServers": {
    "guarded-service": {
      "command": "/Applications/IDIA by IORA.app/Contents/MacOS/idia-mcp",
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

想在没有第三方服务时试验真实进程之间的代理，可以把上面的参数换成 `["--allow","idia_read_file","--","/Applications/IDIA by IORA.app/Contents/MacOS/idia-mcp","--root","/absolute/path/to/approved-folder"]`。前一个进程负责策略，后一个进程只读取授权目录。发现列表中应当只出现 `idia_read_file`。修改后重启对应 MCP 服务。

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
