# 萝莉 AI · iOS 原生客户端（测试版）

把 `ai.loliw.cn` 用 **SwiftUI 原生界面 + 直连后端 API** 实现，不套 WebView。

- 最低系统：iOS 16.0
- 工程生成：XcodeGen（`project.yml`），仓库里不含 `.xcodeproj`
- 后端契约：直接从你给的源码包 `sensenova-web v1.7` 里核对，不是猜的

---

## 一、这个包怎么变成能装的 App

你选的是**没有 Mac**，所以按下面的路线走。

### 路线 A：GitHub Actions 编译验证（现在就能做，0 成本）

只能证明「代码编得过」，产物是模拟器包，**装不进手机**。适合先确认工程没写坏。

```bash
git init && git add . && git commit -m "init"
git remote add origin https://github.com/<你的账号>/loliw-ios.git
git push -u origin main
```

推上去后 Actions 会自动跑 `verify` job。

### 路线 B：付费开发者账号 + Actions 出 ipa + TestFlight（**推荐**）

这是没有 Mac 还能长期在真机上测自己 App 的唯一省心路线。需要 **Apple Developer Program，99 美元/年**。

准备物料（都来自 developer.apple.com）：
1. 一个 App ID（Bundle ID 用 `cn.loliw.LoliwAI`，可改成你自己的）
2. Apple Distribution 证书 → 导出 `.p12`（记住导出时设的密码）
3. App Store 描述文件 `.mobileprovision`

在 GitHub 仓库 **Settings → Secrets and variables → Actions** 里加 4 个 Secret：

| Secret 名 | 内容 |
|---|---|
| `APPLE_CERT_P12` | `base64 -i cert.p12 \| pbcopy` 的结果 |
| `APPLE_CERT_PASSWORD` | 导出 p12 时设的密码 |
| `APPLE_MOBILE_PROVISION` | `base64 -i xxx.mobileprovision` 的结果 |

再在 **Variables** 加一个 `ENABLE_ARCHIVE = true`，push 后 `archive` job 会跑，产物 ipa 在 Actions 页面下载。

上机两种分发：
- **TestFlight**：把 ipa 用 Transporter 上传 App Store Connect → 内部测试（最多 100 台设备，不用审核）。注意 Transporter 是 Mac 软件；没 Mac 时可在 App Store Connect 网页用「第三方内容提供者」+ Actions 直传（`xcrun altool`/` iTMSTransporter` 也可在 Actions 里跑，我可以给你加一步）。
- **Ad Hoc**：描述文件里登记设备 UDID，装机需要在同一账号下配合描述文件使用。

### 路线 C：免费 Apple ID / AltStore 类方案（不推荐长期用）

免费账号签名的 App **7 天过期**，而且 AltStore / SideStore 首次安装仍需要一台电脑跑 AltServer 做签名中继，不是纯免电脑。只适合临时看一眼效果。

> 结论：真要认真测试，路线 B；只想先跑通看效果，路线 A。

---

## 二、有 Mac 的话（30 秒出工程）

```bash
brew install xcodegen
cd LoliwAI && xcodegen generate
open LoliwAI.xcodeproj
```

打开后在 Signing & Capabilities 里把 Team 选成你自己的 Apple ID，Bundle ID 改成唯一值，插上 iPhone 点 ▶ 就能装（免费账号同样 7 天有效）。

---

## 三、已经实现的功能

| 模块 | 覆盖接口 | 说明 |
|---|---|---|
| 登录 / 注册 | `login` `register` | 注册需邀请码，按 `register_enabled` 决定是否显示注册页 |
| 站点配置 | `site` | 站点名、Logo、页脚、模型列表、单价、会员等级 |
| 流式对话 | `chat` (SSE) | 正文增量 + 思考过程（reasoning）分开展示 |
| 断连续传 | `messages` 的 `task` + `task_status` | 服务端转后台生成时自动改轮询，不丢回复 |
| 会话管理 | `conversations` `conversation_create/delete/rename` | 左滑删除 |
| 生图 | `image_task_create` `image_task_run`(SSE) `image_task_status` `image_tasks` | 多张排队、进度实时、断连转轮询、一键存相册 |
| 画廊 | `gallery` | 双列网格，点卡片展开全文 |
| 我的 | `me` `nickname_save` `change_password` `redeem_card` | 余额、改昵称、改密、兑换卡密 |
| 服务器切换 | — | 右上角地球图标，可指向你自己的部署 |

### 还没做（第二阶段）

- **酒馆角色扮演整套**：`rp_characters` / 角色卡导入 / 世界书(Lorebook)节点 / `rp_chat` / `rp_swipe` 多分支 / persona。这块接口量最大，原生 UI 工作量约等于前面全部之和。
- **管理后台**：`admin_*` 全部（服务商、模型分级、卡密、用户管理、用量统计）。
- **头像上传**：`avatar_upload` 接口已封装，缺相册选图裁切 UI。
- 消息重新生成、消息删除（普通对话侧）、APNs 推送。

---

## 四、接口契约要点（移植时别踩）

```
入口      GET/POST  https://ai.loliw.cn/api.php?action=<名字>
成功      { "ok": true, ...字段 }
失败      { "ok": false, "error": "中文提示" } + HTTP 状态码（401/403/404/409/503 等）
字段风格  snake_case（Swift 侧用 convertFromSnakeCase 自动转）
```

**鉴权**：`auth.php` 里 `COOKIE_NAME = 'sns_session'`，`HttpOnly` + `SameSite=Lax`，服务端 `sessions` 表，有效期 **7 天**。

- 没有 `Authorization: Bearer` 模式，只能走 Cookie。
- iOS 端**没有关闭 cookie 的浏览器隔离问题**，但 URLSession 的 `HTTPCookieStorage` **不会自动持久化到磁盘**。
- 所以工程里做法是：登录响应里抓 `Set-Cookie` 的 `sns_session` → 存 **Keychain** → 之后每个请求手动注入 `Cookie:` 头。这样杀 App 重启仍是登录态。见 `APIClient.captureCookie` / `KeychainStore`。

**模型选择值格式**：`"providerId|modelId"`。`site` 返回的 `chat_models` / `image_models` 是字典：

```json
{ "3|gpt-4o": "OpenAI · GPT-4o", "7|deepseek-chat": "深度 · DeepSeek Chat" }
```

**对话 SSE 帧**（`POST ?action=chat`，`Content-Type: text/event-stream`）：

```
data: {"choices":[{"delta":{"content":"你好"}}]}      ← 正文增量
data: {"choices":[{"delta":{"reasoning":"先想想…"}}]}  ← 思考增量
data: {"task":{...}}                                   ← 转后台生成，改轮询 task_status
data: {"billing":{"cost":0.12,"diamonds":88.5,"tokens":512,...}}  ← 计费，刷新余额
data: [DONE]
```

请求体：`{"message":"...","conversation_id":123,"model":"3|gpt-4o"}`，`conversation_id` 传 0 表示新建（标题自动取消息前 20 字）。

**生图**：先 `image_task_create` 拿 `task.id`，再 `POST ?action=image_task_run&id=<id>`（body 传 `{}`）读 SSE：

```
data: {"event":"start|busy|done","task":{...},"diamonds":88.5}
```

收到 `busy` 表示别的连接已在处理该任务，要退回轮询 `image_task_status`。

**易踩的坑**
1. `chat` 的 `Set-Cookie` 不一定每次都下发，只在 `login` 时抓一次即可。
2. 钻石余额为 0 时 `chat` 直接 400，不是流里报错 —— 要按普通错误处理。
3. 同一会话上一条还在生成时再发会返回 **409**，提示「上一条回复仍在后台生成中」。
4. 后端返回的图片是相对路径（`/uploads/xxx.png`），必须拼站点根地址，见 `AppConfig.resolveAsset`。
5. 站点自带 `?action=webclip`，会生成 iOS 配置描述文件把网页装成全屏图标——那是 Web Clip，不是原生 App，别混淆。

---

## 五、目录结构

```
LoliwAI/
├── project.yml                     XcodeGen 工程声明
├── .github/workflows/ios-build.yml 免 Mac 编译流水线
├── Sources/
│   ├── App/LoliwAIApp.swift        入口 + Tab 骨架
│   ├── Support/Config.swift        服务地址 / 资源路径解析
│   ├── Support/KeychainStore.swift Keychain 存会话 token
│   ├── Models/APIModels.swift      全部 Codable 模型
│   ├── Network/APIClient.swift     请求封装 + Cookie + 业务方法
│   ├── Network/SSE.swift           SSE 帧解析 + 流式请求
│   ├── Network/APIError.swift      统一错误（透出后端中文提示）
│   ├── Store/AppState.swift        站点配置 + 登录态
│   └── Views/
│       ├── Auth/AuthView.swift
│       ├── Chat/{ConversationListView,ChatView,ChatModel}.swift
│       ├── Image/ImageStudioView.swift
│       └── Profile/ProfileView.swift   含画廊
```

---

## 六、合法性提醒

这套代码直连 `ai.loliw.cn` 的用户体系，只能用在**你自己有权限的部署**上。拿别人的账号体系做客户端、绕过 Web 端限制或高频调用，属于未授权访问。测试请用测试账号。
