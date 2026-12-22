# 萝莉AI · GitHub 云端编译 + 自签装机指南

本工程是 SwiftUI **源代码**，IPA 必须用 Apple 的工具链编译（只能在 macOS 上跑）。
你的选择：**GitHub Actions 免费编译出未签名 ipa → 自己用工具签名装机**。全程 0 成本，不需要 Apple 开发者账号（99 美元那个不用买）。

流水线共 4 个任务，其中前 3 个免账号自动跑：
1. `编译验证`：模拟器编译，验证代码没问题
2. `打包真机未签名ipa`：⭐ 你要用的就是这个，产物 `LoliwAI-unsigned-ipa`
3. `打包真机ipa`（付费签名，默认关闭，以后想全自动再说）

---

## 第一步：把工程推到 GitHub

电脑上执行（推荐）：

```bash
cd LoliwAI
git init && git add . && git commit -m "init"
git remote add origin https://github.com/<你的用户名>/loliw-ios.git
git push -u origin main
```

推上去后 Actions 自动开跑，10 分钟左右完成。
产物位置：仓库 → Actions → 点进本次运行 → 底部 **Artifacts** → 下载 `LoliwAI-unsigned-ipa`。

## 第二步：自签并装机

未签名 ipa 本质是 `Payload/xxx.app` 的压缩包，签上你自己的 Apple ID 就能装。
任选一款工具（都需要一台电脑，Windows 就行）：

| 工具 | 说明 |
|---|---|
| **爱思助手** | 国内最简单：工具箱 → 自签/正签 → 选 ipa → 登录你的 Apple ID → 签名并安装 |
| **Sideloadly** | 免费，插上 iPhone → 拖入 ipa → 输入 Apple ID → 自动签名安装 |
| **AltStore** | 需要 AltServer 常驻电脑，以后可在手机上自助续签 |

**免费 Apple ID 的限制（没付费账号都这样）**：
- 签名有效期 **7 天**，过期重复一次签名即可（数据不丢）
- 同一设备最多 3 个自签 App
- 手机设置 → 通用 → VPN与设备管理 → 信任你的 Apple ID 证书

## 第三步（可选）：想省掉 7 天续签的话

再考虑 99 美元/年开发者账号。到时仓库 Secrets 里配好证书（指南下方"全自动签名打包"一节），把 `EXPORT_METHOD` 打开即可，或者继续自签，只是签名变成 1 年有效。

---

## 启动图 / 图标说明

- 启动图已嵌入：`Sources/Assets.xcassets/LaunchImage.imageset/LaunchImage.png`（1290×2796）
- App 图标是占位图：`AppIcon.appiconset/AppIcon.png`（1024×1024），换图后 push 即自动重新打包

## 全自动签名打包（付费路线，备用）

需要在仓库 **Settings → Secrets and variables → Actions** 配置：

| 类型 | 名称 | 内容 |
|---|---|---|
| Secret | `APPLE_CERT_P12` | p12 证书的 base64（`base64 -w0 distribution.p12`） |
| Secret | `APPLE_CERT_PASSWORD` | 导出 p12 时设的密码 |
| Secret | `APPLE_MOBILE_PROVISION` | mobileprovision 的 base64 |
| Variable | `ENABLE_ARCHIVE` | `true` |
| Variable | `EXPORT_METHOD` | `ad-hoc`（TestFlight 用 `app-store`） |

证书制作（openssl 免 Mac）：生成私钥+CSR → developer.apple.com 签发 Apple Distribution 证书 → 合成 p12。描述文件选 Ad Hoc 并登记设备 UDID。

## 流水线修复与新任务说明（相对原工程）

原 `ios-build.yml` 的 archive 段跑不通，已修复：
1. `xcodebuild -exportArchive` 误用了不存在的 `-export_options_cloud_signing` 参数，且缺少必需的 `exportOptionsPlist` → 已改为在流水线里生成规范的 exportOptions.plist
2. Archive 缺少 `PROVISIONING_PROFILE_SPECIFIER` → 已改为从描述文件自动提取 UUID 注入
3. Secret 引用笔误（`${{` 缺失）→ 已修正
4. 新增 `unsigned` 任务：免账号编译真机 Release 包并打包成未签名 ipa（自签路线的产物来源）
5. `project.yml` 增加启动图与 App 图标配置
