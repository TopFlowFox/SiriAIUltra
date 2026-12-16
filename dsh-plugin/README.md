# SiriAIUltra bridge for DeepSeek Harness

这个 DSH 插件在 Harness 自己的本地 Web 服务里注册一个仅回环可用的桥接接口。
SiriAIUltra 原生服务发现它以后，会把 Siri 的每个提问送进**同一个固定的
DeepSeek Harness 会话**，拿回最终回复，再按 Siri 熟悉的 SSE 格式交回。

- 模型和密钥全部使用 Harness 自己的设置，不在 SiriAIUltra 控制面板里另外配置。
- 会话由插件保存的 `sessionId` 固定；Siri 新建会话、会话过期都不会让它换会话。
  插件重启、Harness 重启后仍会恢复该会话。上下文压缩仍由 Harness 自己负责。
- 桥接只监听 Harness 现有 Web 地址的 `/api/siriaiultra` 路径，使用一个保存在
  `~/.dsh/siriaiultra-bridge.json`（权限 0600）里的随机令牌；不开公网端口。
- 当前只连通文字对话。写作工具、视觉、画图还没有专门的格式转换；需要等桥接
  响应支持工具调用或图片附件后再逐步接。
- DSH 设置里会出现「SiriAIUltra」页：可以在 **DeepSeek Harness** 和
  **SiriAIUltra 自有模型** 之间切换 Siri 的后端，并点按钮在默认浏览器打开
  SiriAIUltra 原来的控制面板。选自有模型后到面板的「模型」页配置，切换即时生效。

安装（在 DSH 里让 agent 做，或在 DSH 的插件管理里选择本地目录）：

```text
把当前 SiriAIUltra 项目的 dsh-plugin/ 作为本地 DSH 插件安装到当前 profile 并启用。
```

卸载插件会移除桥接路由；SiriAIUltra 检测不到桥接时会回到控制面板里原有的模型设置。
