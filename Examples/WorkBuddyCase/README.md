# WorkBuddy 与 IDIA 的模拟案卷测试

这个本地示例让 WorkBuddy 经 IDIA 的 stdio MCP 网关读取 CASE-042，并在独立的脱敏 Word 副本末尾写入复核意见。它只接受固定的合成样本及配套词表。它没有注册原生 A2A 服务，也无法监控其他应用直接读取文件。

## 在本机回归测试

在仓库根目录执行以下命令。需要已安装的 IDIA by IORA、Xcode 命令行工具和本地测试包 `dist/IDIA-A2A`。测试包包含 `模拟民事起诉状及附件.docx` 和 `policy.json`，未随源码提交。测试使用临时目录和独立审计日志，无需连接 WorkBuddy。

```zsh
stage=$(mktemp -d /private/tmp/idia-workbuddy.XXXXXXXX)
Examples/WorkBuddyCase/build.zsh "$stage/idia-case-042"
python3 Examples/WorkBuddyCase/test.py "$stage/idia-case-042" dist/IDIA-A2A
```

## 在 WorkBuddy 中运行

将原件及 `policy.json` 放在同一个仅供本机服务使用的目录，另建一个只含脱敏材料的工作组目录。所有路径均需为不经过符号链接的绝对路径。将编译的程序放入持久目录。用以下方式生成模板，目标文件必须尚不存在。

```zsh
"$server" --prepare "$sourceDoc" "$policy" "$template"
```

使用 WorkBuddy 的 Custom connectors 配置 stdio 服务。将 `command` 设为 `/Applications/IDIA by IORA.app/Contents/MacOS/idia-mcp`，将下面各项作为独立参数，使用实际路径替代变量。请保留模板的本机副本，只把脱敏模板的副本放进工作组。启用后应显示两个可用工具。

```zsh
--policy "$policy" --allow idia_case_read,idia_case_edit --audit "$audit" -- "$server" "$sourceDoc" "$template" "$outputDir"
```

要在 IDIA 的 Agent gateway 中查看活动，将审计文件设为当前用户的 `~/Library/Application Support/IDIA by IORA/gateway.jsonl` 对应的绝对路径。WorkBuddy 新任务只选择输出目录，保留默认权限。在同一连接中先调用 `idia_case_read({})`，再调用 `idia_case_edit({"review":"中文纯文本复核意见"})`。每次保存都会生成新文件。不要把原件或规则文件附加给模型。

在 IDIA 的 Gateway activity 中刷新。首次实测读取响应为 Redacted 74，写入请求与响应均为 Allowed 0。额外启用的本地标签可能改变命中数。若没有新的审计记录，请先确认 WorkBuddy 调用的是此连接器。可在 Custom connectors 中关闭该服务。

## 用普通问题复测

将同目录的 `CODEBUDDY.template.md` 复制到单独的模拟案卷工作组，命名为 `CODEBUDDY.md`。不要覆盖已有规则。确认服务名为 `idia-case-042`、两个工具已启用。在该工作组新建对话，问“帮我核对这份模拟起诉状里实际支出了多少钱，银行回单有没有重复计算？”。

在 IDIA 2.2 按 ⌘6，最近一次命中的时间应对应刚刚的任务。只看到模型回答不能证明调用经过网关。有新读取记录且响应显示脱敏 74 处，才符合本样例的预期。固定策略只适用于本合成样本，无法替代通用文件的标签设置。
