# SiriAIUltra

> 这是旧版 Node 宿主的说明，仅供对照。默认安装器现在是原生 Swift 版，见项目根目录的 [README.md](</Users/neartop/SiriAIUltra/README.md>)。

不依赖 Surge、Loon、Quantumult X、Stash、Shadowrocket 等第三方代理客户端的 macOS Siri 本地模型网关。

它把本机的千问 Siri 请求引到 `127.0.0.1:443` 的自写 HTTPS 服务上，复用
[siri-llm](https://github.com/githubdulong/Script/tree/master/BabyBackup/siri-llm)
已经做好的协议解析、SSE 拼装和供应商适配，然后用你自己的模型（DeepSeek、OpenAI、Claude、Gemini、Grok、中转等）回答。
不建 VPN、不装 Network Extension、不依赖任何代理 App。

## 它做什么

- Siri 对话（含本地会话追问）
- 写作工具里的「撰写」
- 相机视觉智能
- 通过模型工具调用画图，并把生成的图片用本地地址交回 Siri
- 千问设置页的账号名显示
- 完整的网页设置面板（模型、密钥、提示词、测试连接、模型列表、画图测试）

这些能力和上游 `siri-llm` 1.6.2 一致。我们没有重写协议逻辑：运行时直接执行上游
`dist/SiriLLM.*.js`，在 Node 里提供 Surge 兼容的最小宿主 API。

## 系统要求

- macOS 27.3 或更新版本，并且系统里的 Siri 已经接入千问（国行 Apple 智能）。
- Node.js 20.3 或更新版本（**只在从源码安装时需要**；这台 Mac 目前是
  `/usr/local/bin/node`，24.14.0）。`install` 会把当前 Node 可执行文件复制进
  安装副本的 `runtime/node`；安装完成后的 LaunchDaemon 和 `siriaiultra` 命令
  都不再依赖系统 Node，可以从 PATH 里移除 Node 而不影响已安装的版本。
- 管理员密码：安装要写 `/etc/hosts`、系统钥匙串、`/Library/LaunchDaemons`。
- 你自己的模型 API Key，或者可访问的 OpenAI 兼容服务。`siri-llm` 原有的供应商配置都可用。

## 快速开始

在项目目录里：

```bash
# 方式一：双击 Finder 里的 一键安装.command

# 方式二：在终端里运行
./一键安装.command
```

也可以直接使用 CLI：

```bash
node bin/siriaiultra.mjs install
```

`install` 会自动通过 `sudo` 重新执行，终端里会要求输入 Mac 管理员密码。

安装完成后，打开：

<https://oauth2-open.qianwen.com/gateway/oauth/banned>

或者运行 `siriaiultra open`。因为 `/etc/hosts` 已经被接管，这个地址会跳到本机的
设置面板。在「模型」页选择服务商、填 API Key、点「测试连接」并保存即可。
之后对 Siri 说「问千问……」，它会用你配置的模型回答。

### Node 是 Mac 自带的吗？

不是。macOS 不自带 Node.js。这台 Mac 上的 `/usr/local/bin/node` 是官方
`org.nodejs.node.pkg` 安装的 v24.14.0，可以这样确认：

```bash
pkgutil --file-info /usr/local/bin/node
# pkgid: org.nodejs.node.pkg
# pkg-version: v24.14.0
```

因此在这台已经装过 Node 的 Mac 上，不需要再做任何 Node 安装操作；双击
`一键安装.command` 会复制这份 Node 运行时到安装副本。安装完成后即使把全局
Node 卸掉，`siriaiultra status` / `logs` / `restore` 和开机服务仍能通过
install 自带的 `runtime/node` 运行。

如果要在另一台**从未装过 Node** 的 Mac 上做到不开终端、不装 Node，还需要把一份
Node 运行时预先打进项目（或另做一个自带运行时的安装包）；当前仓库没有提交
229 MB 的 Node 二进制。这台 Mac 不受影响。

也可以在安装时直接写入一组配置：

```bash
# DeepSeek 示例（省略 --model 时用 siri-llm 的默认模型 deepseek-flash）
node bin/siriaiultra.mjs install --provider deepseek --api-key 'sk-...'

# 任意 OpenAI 兼容中转
node bin/siriaiultra.mjs install --provider relay \
  --base-url 'http://127.0.0.1:11434/v1' \
  --model 'qwen3' --api-key ''

# 也可以直接写 siri-llm 自己的设置项
node bin/siriaiultra.mjs install --set Provider=deepseek --set DeepSeekKey=sk-...
```

密钥可以通过环境变量传入，避免留在 shell 历史里：

```bash
node bin/siriaiultra.mjs install --provider deepseek --api-key "$DEEPSEEK_API_KEY"
```

## 一键还原

双击 [一键还原.command](</Users/neartop/SiriAIUltra/一键还原.command>)，或者运行：

```bash
siriaiultra restore
# 未建立 /usr/local/bin/siriaiultra 时：
node bin/siriaiultra.mjs restore
```

`restore` 会停止并移除 LaunchDaemon，恢复 `/etc/hosts` 的原始内容（保留安装后
用户自己新增的 hosts 行），从系统钥匙串和 admin 信任设置里移除
`SiriAIUltra Local CA`，删除 `/usr/local/bin/siriaiultra` 和
`/Library/Application Support/SiriAIUltra`（应用副本、状态、日志、保存的 API Key）。
它不会碰网络代理设置、VPN 配置、其他证书，也不会删除工作区里的项目源码和
`第三方源码`。

## 安装改动了什么

`install` 只改这几处：

| 位置 | 内容 | 如何还原 |
| --- | --- | --- |
| `/etc/hosts` | 一段带 `>>> SiriAIUltra managed block >>>` 标记的三主机映射 | 恢复安装前备份；备份不可用时只移除标记块 |
| 系统钥匙串 | `SiriAIUltra Local CA` 与它的 SSL 信任设置 | 按 SHA-1 指纹和 Common Name 移除 |
| `/Library/LaunchDaemons/com.neartop.siriaiultra.plist` | 开机自启的 root daemon | 卸载并删除 plist |
| `/Library/Application Support/SiriAIUltra/` | 运行时副本、自带的 `runtime/node`、证书、设置、会话、日志 | 整个删除 |
| `/usr/local/bin/siriaiultra` | 启动运行时副本里 Node 的 CLI 启动器 | 只删除带 SiriAIUltra 标记的启动器 |

不改 `networksetup`、系统代理、PAC、VPN 或 Network Extension。

## 工作原理

```text
Siri / 写作工具 / 视觉智能
        │  https://prod-yabuli.qianwen.com/...
        ▼
/etc/hosts → 127.0.0.1
        │
        ▼
自写 HTTPS 服务 (127.0.0.1:443，自签本地 CA，只信任三个千问主机)
        │
        ├─ 命中 /v1/sessions/(...)?/responses → 执行 siri-llm 的 request dist
        │       ├─ 解析用户消息、选择供应商、调模型 API
        │       ├─ 画图、会话、写作/视觉逻辑也都在这个 dist 里
        │       └─ 生成千问格式的 SSE，直接返回
        ├─ 账号接口 / 设置面板接口 → 执行 account / web dist
        ├─ 本地图片路径 → 执行 image dist，返回内存中的图片字节
        └─ 同一主机下未命中的路径 → 绕过 hosts 用 DNS 结果透传到真实千问服务器
```

### 为什么不用代理 App

上游 siri-llm 的 `main.run()` 只需要几个 Surge 全局变量：`$request`、`$argument`、
`$persistentStore`、`$httpClient`、`$notification`、`$done`。
[src/shim.mjs](</Users/neartop/SiriAIUltra/src/shim.mjs>) 在 Node 进程里补出这些变量，
用 `AsyncLocalStorage` 隔离并发请求，用 JSON 文件实现持久存储，并把
`$httpClient` 接到 Node 的 `fetch`。
[src/runtime.mjs](</Users/neartop/SiriAIUltra/src/runtime.mjs>) 负责 HTTPS 监听、
路径路由和未命中路径的透传。

关键点：

- **没有项目服务器**：除非请求被放行，否则不会把 Siri 请求发给千问；模型请求是
  这个 Node 进程直接发出的。密钥不会离开你的电脑（只会发给你配置的模型厂商）。
- **只有三个主机被接管**：`prod-yabuli.qianwen.com`、`oauth2-open.qianwen.com`、
  `yabuli-sh-prod.oss-cn-shanghai.aliyuncs.com`。同主机的其他路径流式透传，
  不会误伤千问 App 的其他接口。
- **设置面板就是上游的 web 端点**：入口 `/gateway/oauth/banned` 会跳到带一次性
  令牌的 `/siri-llm/` 页面，接口仍由上游的 web-api 处理。面板可以修改
  `$argument` 的默认值之上的 `SiriLLMSettings`，保存后后续请求立即生效。
- **配置兼容**：`SiriLLMSettings` 里的 `Provider`、`DeepSeekKey`、`RelayURL` 等
  和上游一模一样。`siriaiultra install --provider ...` 只是帮你写这份设置。

更细的设计和还原不变量见 [docs/DESIGN.md](</Users/neartop/SiriAIUltra/docs/DESIGN.md>)。

## 日常命令

```bash
siriaiultra status             # 安装、hosts、launchd 状态
siriaiultra open               # 在浏览器打开设置面板入口
sudo siriaiultra logs 120      # 看最近 120 行日志
siriaiultra restore            # 还原
npm test                       # 开发测试（不需要管理员权限）
```

日志在 `/Library/Application Support/SiriAIUltra/var/logs/daemon.log`（stdout）和
`daemon.err.log`（stderr）；权限是 root-only，所以查看日志要用 `sudo`。

## 验证

```bash
npm test
```

测试不需要管理员权限，也不碰真实 hosts、系统钥匙串或网络：

- hosts 托管块写入/移除/幂等/冲突检测
- 本地 CA + 服务器证书生成、SAN 校验、过期/复用检查
- LaunchDaemon plist 生成
- 用临时 CA 和随机端口起本地桥，完整走通：
  - Siri 文字请求与 SSE
  - 会话追问（前文）
  - 写作工具 `body + refinements`
  - 视觉智能带图片
  - 画图工具调用 → 画图 API → 本地图片 URL → 图片字节
  - 账号接口、设置面板入口、令牌、`/api/state`
  - 认不出的请求和未命中路径透传

端到端测试用的是假模型上游（OpenAI 兼容），不会花钱。真实 Siri 的联调步骤：

1. 安装后运行 `siriaiultra status`，确认服务为 `running`、hosts 为「已写入」；
2. 运行 `siriaiultra open`，在面板里测试连接并保存；
3. 对 Siri 说「问千问，1 加 1 等于几」；
4. 看 `sudo siriaiultra logs` 是否出现 `[local] request ...` 和上游的请求日志。
   如果完全没有请求进来，说明这台 Mac 的 Siri 没有走 `/etc/hosts`，请看下面的边界。

2026-12-16 在本机的实装记录：管理员授权安装成功，launchd 服务为 `running`；
`oauth2-open.qianwen.com` 解析到 `127.0.0.1`，系统信任的 HTTPS 设置面板返回 200；
通过面板 API 把模型指向本地 mock 后，向 `prod-yabuli.qianwen.com` 发出的完整 Siri
协议请求返回 200 SSE 和 mock 的回答；最后执行了 `siriaiultra restore`，确认
hosts、LaunchDaemon、系统信任、`/usr/local/bin/siriaiultra` 和
`/Library/Application Support/SiriAIUltra` 全部清理，DNS 恢复公网解析。
当时这台 Mac 的「Siri AI.app」提示「Siri AI 不可用。请打开“设置”检查状态」，
所以系统的真实 Siri 语音/界面触发还没有验证；上面的请求是用和 Siri 同构的
HTTPS 请求直接打到已安装服务的。

之后又验证了自带 Node 运行时的版本：launchd 的 `ProgramArguments` 指向
`/Library/Application Support/SiriAIUltra/app/runtime/node`；把 `PATH` 限制为
`/usr/bin:/bin:/usr/sbin:/sbin`（没有 `/usr/local/bin/node`）后，
`/usr/local/bin/siriaiultra version` 仍输出 `0.1.0`，`siriaiultra restore` 也成功
走完了清理流程。当前本机保留的是安装后的可用状态（模型 API Key 需要你在设置
面板里填）。

## 边界和已知风险

- **依赖 macOS 的千问 Siri 链路**：如果以后系统改了主机名、User-Agent、请求/响应
  格式，或者 Siri 不再使用 `/etc/hosts`，这套实现会失效。当前项目是按 2026-12
  的 siri-llm 1.6.2 协议做的。它对 macOS Siri 的适配在作者的上游文档里只被部分
  提及；请先跑上面的验证步骤。
- **只监听 HTTP/1.1**：本地 HTTPS 服务没有启用 HTTP/2 或 HTTP/3。Siri 通常会回退
  HTTP/1.1；如果某次系统更新强制 HTTP/2，请求会在 TLS 之后的协商阶段失败。
- **`Policy` 参数被忽略**：没有 Surge 的策略组可路由；模型请求直接走系统网络。
  如果需要走某个代理才能访问模型 API，请用可访问的中转/国内服务，或自行在
  Node 进程外解决出网。
- **本地 CA 有风险**：安装会把 `SiriAIUltra Local CA` 设为系统 SSL 信任根。
  能读到 `/Library/Application Support/SiriAIUltra/var/certs/ca.key` 的代码就能
  签发被这台 Mac 信任的任意站点证书。该目录是 root-only，但使用完仍建议
  `siriaiultra restore` 清掉。不要把这个 CA 或私钥发给别人。
- **是 MITM，不是模型官方接口**：本项目只做本机流量改写，可能违反千问/苹果的
  使用条款；仅供学习交流。是否长期可用取决于上游服务和操作系统。
- **不是图形 App**：没有状态栏图标或菜单栏 App，靠命令行和网页设置面板操作。
  没有 iOS 的「iOS 设置 → 千问 → 反馈与申诉」入口，在 Mac 上直接打开上面的
  设置面板 URL。
- **没有移植代理客户端的全部能力**：Surge 面板、`Policy` 策略组、通知等平台
  特性未实现；`siriaiultra logs` 代替平台日志。账号余额等上游逻辑仍在，但
  只对支持余额的服务商有效。
- **上游原作者未声明支持这套宿主**：我们复用了 `siri-llm` 1.6.2 的 MIT 源码和
  构建产物，修改均在 shim/宿主层，第三方树本身未改。见
  [THIRD_PARTY_NOTICES.md](</Users/neartop/SiriAIUltra/THIRD_PARTY_NOTICES.md>)。

## 目录

```text
bin/siriaiultra.mjs       CLI 入口（安装后由自带 Node 的 shell 启动器拉起）
src/                      host、证书、hosts、runtime、launchd、安装/还原
scripts/dev-mock-model.mjs  本地假模型（联调用，不花钱）
test/                     自动化测试（假模型上游 + 临时 CA + 随机端口）
docs/DESIGN.md            更详细的实现说明
一键安装.command          双击安装
一键还原.command          双击还原
第三方源码/siri-llm/      vendored 的 siri-llm 1.6.2 源码（未改）
```

## 开发

```bash
npm test
```

不需要 `npm install`：运行时和测试只用 Node 内置模块，以及已经随
`第三方源码/siri-llm/dist` 提交的上游单文件构建产物。

开发时可以用非 root 的临时桥来调路由/协议：

```js
import { startBridge } from "./src/runtime.mjs";
// port: 0、证书用 ensureCertificates() 生成到临时目录
```

本项目的许可证是 MIT，见 [LICENSE](</Users/neartop/SiriAIUltra/LICENSE>)。
