# IDIA by IORA

把文字或文件交给 AI 前，先在 Mac 上检查一遍。IDIA 会标出可能敏感的内容，把你选中的部分替换成占位符。

[**下载 v2.3.1 预览版**](https://github.com/leosu1245-cell/IDIATrue/releases/download/v2.3.1/IDIA-by-IORA-v2.3.1-macOS-arm64.zip) · [版本说明](https://github.com/leosu1245-cell/IDIATrue/releases/tag/v2.3.1) · [English](README.md) · [官网](https://idia.cc/)

适用于 **Apple 芯片 Mac，最低要求 macOS 14**。解压后把 **IDIA by IORA.app** 拖入「应用程序」，再从那里打开。预览版采用本机临时签名（ad hoc），未经 Apple 公证，macOS 可能阻止打开。你也可以[从源码构建](GATEWAY.md#构建和测试)。

![IDIA 2.1 隐私中心深色外观](docs/screenshots/Privacy-Center-Dark.png)

界面截图均来自 **v2.1**。[浅色外观](docs/screenshots/Privacy-Center-Light.png) · [文本脱敏](docs/screenshots/Text-Review.png) · [文件扫描](docs/screenshots/File-Scanner.png)

## 先用虚构资料试一次

1. 打开「文本脱敏」（⌘2），点「填入示例」。内置规则默认开启，可识别邮箱、电话等常见信息。要保护特定姓名或项目代号，在「自定义标签」（⌘5）添加并启用相应分组。
2. 在「文件扫描」（⌘3）打开[示例文件](Examples/Shared/brief.txt)，核对预览后另存副本。未勾选的内容仍是明文，规则和图像识别也可能漏检。
3. 想试试「解密与还原」（⌘4），另存时附加恢复数据，再在同一台 Mac 上打开副本。可恢复副本包含加密原件，单独的占位符无法还原。

## 连接 AI 应用

按 **⌘6** 打开「AI 隐私防护」。只有检测到可接入的客户端，「概览」才会显示「连接应用」。点击后核对并确认，IDIA 只会新建缺少的配置，保留已有文件。让客户端重新加载配置，按提示审核信任，再用虚构数据验证。可在「防护记录」查看已记录的事件。

| 使用场景 | IDIA 能检查什么 |
| --- | --- |
| Codex、Claude Code | 客户端加载检查程序后，提示词和受支持的工具参数命中时会被阻止。 |
| Cursor、Grok Build | 只在 Agent 窗口提交提示词前检查，命中时阻止提交。 |
| WorkBuddy | 默认只检查交给 IDIA 工具的文本，没有读取文件的权限。 |
| 本机文件 | 在「安全文件夹」中把原件放入「收件夹」，只把「共享文件夹」授权给 AI 应用。未检测到敏感信息的正文会原样交付。 |

在右上角的「防护设置」中，可为文件和经 IDIA 转发的 MCP 调用选择自动脱敏、询问或拦截。展开「高级设置」可查看项目接入、MCP、技术日志和本地自检。详见[接入方式和限制](GATEWAY.md)。

使用「输入提醒」（⌘8）时，在「概览」点「前往授权」，授予 macOS 辅助功能权限。提醒只检查支持的当前输入框，无法阻止发送或上传。使用网页聊天时，请打开「浏览器保护」（⌘7），另行[安装扩展](Browser/README.md)并授予站点权限。

IDIA 只能检查它收到的内容。网页可能在发送前读取草稿，敏感资料建议先在 IDIA 中处理，再粘贴脱敏结果。自定义标签在本机以明文保存。旧版生成的文件请保留 [1.1.3 Beta](https://github.com/leosu1245-cell/IDIATrue/tree/e238ad6bbb7406e56f5bc76a54cccc75d32eb915) 用于还原。
