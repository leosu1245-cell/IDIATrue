# IORA 浏览器保护

已安装并获准访问目标网站的 IORA 扩展会在打开聊天页面时自动加载。发送前检查不需要提示词、自定义规则或“输入提醒”。IORA 会检查识别到的草稿、粘贴内容和附件，不会自动替你发送消息。宿主通过本地管道或 SafariServices 收发数据，不监听网络端口。

IORA 2.3.2 沿用原扩展的标识与本地目录，支持 `https://grok.com/` 和 `https://claude.ai/`。从早期版本升级时，浏览器可能要求你确认新增站点权限。扩展不会代为授权或修改浏览器中的停用状态。Grok 在 X 上的入口及其他子域名不在本次范围内。

## 开启与验证

1. 将新版应用放在 `/Applications/IORA.app`，在应用内选择浏览器并准备扩展。从旧版升级也要重新准备一次，以更新浏览器连接到的应用路径。设置会将扩展放在 `~/Library/Application Support/IDIA by IORA/Browser/<浏览器名>`，同时仅为所选浏览器写入名为 `cc.idia.iora.review.json` 的原生通信注册文件。
2. Chrome、Edge、Opera 分别打开 `chrome://extensions`、`edge://extensions`、`opera://extensions`，开启开发者模式，加载上一步准备的对应目录。Firefox 打开 `about:debugging#/runtime/this-firefox`，选择临时加载附加组件，在对应目录中选择 `manifest.json`。Firefox 重启后需重新加载。
3. Safari 在设置的“扩展”中启用内嵌的 IORA，并授权目标网站。未签名或仅本机临时签名的副本可能无法加载。当前 Safari 扩展使用独立沙盒，不读取主应用的自定义词表，也不附加加密恢复数据。Safari 的实际加载与权限仍需在目标设备上验证。
4. 更新后重新加载扩展并刷新聊天页面。工具栏弹窗会分别显示“这台 Mac”和“当前网页”。前者表示本地扫描器能否响应，后者表示页面审查脚本是否已加载、是否识别到输入框。若网页状态未确认，请检查站点权限，刷新网页再检查。两者均正常也不能保证每种发送入口都会被识别。修改安装位置后需重新准备对应扩展。
5. 在空白聊天草稿中输入虚构内容 `Please contact alex@example.com.`。尝试发送，检查 IORA 的审查框。选择“替换草稿”后，核对替换后的内容并清空草稿，即可完成验证，无需向服务商发送消息。**真实网站的发送操作可能直接成功，测试中只使用虚构内容。**

支持浏览器会话存储时，工具栏内可选开启“输入提醒”，也可另外设置最多 32 个会话词，每个最多 160 个 UTF-16 代码单元。输入提醒默认关闭。会话词使用浏览器的临时存储，浏览器退出后清除。Chrome、Edge、Opera、Firefox 的宿主同时读取主应用中启用的词组。扩展界面根据浏览器语言选择简体中文、繁体中文或英文。

## 审查与边界

- 覆盖清单列明的 ChatGPT、Claude、Grok、Gemini、Copilot、Perplexity、DeepSeek、Poe、豆包和腾讯元宝 HTTPS 顶层页面。识别常见的 textarea、富文本编辑器、发送按钮、Enter 和表单提交。支持单页应用动态替换编辑器。多个可见草稿无法与发送按钮唯一对应时，会暂停该操作，请在目标输入框中按回车。批准只对本页同一输入框中的同一份草稿短时有效，改变草稿后重新审查。
- 仅使用 `nativeMessaging` 和 `storage` 权限，以及清单内的具体网站匹配规则。工具栏检查通过当前标签页的 ID 询问顶层审查脚本，只接收加载和输入框识别状态。不会提取页面标题、URL 或草稿内容用于状态显示。详见 [Chrome 标签页权限说明](https://developer.chrome.com/docs/extensions/reference/api/tabs) 与 [Mozilla 标签页消息文档](https://developer.mozilla.org/en-US/docs/Mozilla/Add-ons/WebExtensions/API/tabs/sendMessage)。
- 附件选择、文件拖放、文件粘贴会先进入审查。可继续拦截、选择需要隐藏的内容后生成独立副本，或经两次确认使用原文。文件会重新扫描，检查摘要和选项，再生成带随机文件名的副本。网站收到附件后可能立即上传。多文件中取消任一文件会取消整批操作。原文件不写回。
- 单文件限 12 MiB，一批最多 8 个文件、合计 24 MiB，输出每个最多 16 MiB。草稿最多 20 万个 UTF-16 代码单元，单次审查最多显示 1,500 项。支持类型以主应用 DocumentEngine 为准，包括 TXT、DOCX、XLSX、PDF 和常见图片。识别质量取决于文本结构与 OCR，图像与 PDF 需人工核对。草稿写回只包含替换后的文本。
- Chrome、Edge、Opera、Firefox 的附件审查可勾选“附加加密恢复数据”，每个文件默认关闭。仅 TXT、MD、LOG、DOCX、XLSX、PDF 和 PNG 输出支持此功能，其他受支持的图片会转换为 PNG。生成的副本包含整个加密原件和所选项目的映射，网站也会收到这些密文。文件经转换或编辑后，恢复数据可能遗失。请在原 Mac 的 IORA 主程序中选择这份副本进行解密。
- 生成可恢复附件时，宿主只读取应用在准备扩展时导出的本机公钥，私钥留在主应用一侧。未配置、密钥无效、格式不受支持或输出超过上限时，操作被阻止。若提示公钥问题，请先在主程序的“浏览器保护”中重新准备扩展。
- 识别到的操作若遇连接失败、格式不支持、选项失效、文档重扫不一致或无法确认写回，扩展会保持拦截，无自动原文回退。网页本身可以读取或自动保存已输入的文字。扩展无法约束网页自身的所有网络请求、脱离文档的文件选择器、跨域框架、自定义上传控件或不被识别的发送入口。网站也可能不接受合成附件事件。存在疑问时先用主应用生成脱敏文本或副本，再把结果交给网站。

## 可复现验证

在工程根目录构建 `swift build -c release --product idia-host` 后运行下列命令。第一项仅需 Node.js，第二项额外需要 Playwright 和 Chrome，可设置 `IDIA_CHROME` 指定测试浏览器。

```sh
node Scripts/test-browser.cjs .build/release/idia-host
node Scripts/test-browser.cjs .build/release/idia-host --dom
```

测试在临时 HOME 中检查四种浏览器的注册文件，使用真实 Swift 宿主和本机消息帧验证 Grok、Claude、ChatGPT 来源校验、选择性替换、会话词、摘要校验、错误阻断和大响应分帧。使用临时密钥验证加密附件的原始文件、文件名和替换映射，以及公钥缺失、损坏和格式不支持时的拦截。离线 Chrome 测试使用临时用户目录、合成网页和测试通信适配器，覆盖弹窗状态、输入提醒关闭时的发送前审查、动态编辑器、多草稿、按键和鼠标释放、粘贴、拖放、文件选择和断连。测试不会修改日常浏览器设置，也不会访问真实 AI 服务。实际扩展安装、浏览器对宿主的启动、第三方网页兼容性与 Safari 加载需单独验证。

如需移除，在对应浏览器中删除扩展，再移除该浏览器专用的扩展目录与注册文件。为兼容旧版，目录名仍包含 `IDIA by IORA`。路径均位于用户个人的 `~/Library/Application Support/` 下。

| 浏览器 | 扩展相对路径 | 注册文件所在相对目录 |
|---|---|---|
| Chrome | IDIA by IORA/Browser/chrome | Google/Chrome/NativeMessagingHosts |
| Edge | IDIA by IORA/Browser/edge | Microsoft Edge/NativeMessagingHosts |
| Opera | IDIA by IORA/Browser/opera | com.operasoftware.Opera/NativeMessagingHosts |
| Firefox | IDIA by IORA/Browser/firefox | Mozilla/NativeMessagingHosts |

原生通信实现参考 [Chrome Native Messaging](https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging)、[Mozilla WebExtensions](https://developer.mozilla.org/en-US/docs/Mozilla/Add-ons/WebExtensions/Native_messaging) 和 [Safari Web Extension Messaging](https://developer.apple.com/documentation/safariservices/messaging-between-the-app-and-javascript-in-a-safari-web-extension)。
