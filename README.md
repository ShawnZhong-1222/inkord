# 墨序 Inkord

**墨序（Inkord）** 是一款本地优先、以 AI Agent 为核心的跨平台个人与家庭生产力 App，包含 **iOS（SwiftUI + WidgetKit）** 与 **Android（Kotlin + Jetpack Compose + AppWidget）** 双端原生客户端。应用支持完全离线运行，也可连接自建私有同步中心实现跨设备云备份、家庭共享与应用直连更新。

> 本仓库为已脱敏的公开单仓（Monorepo），不包含任何个人服务器域名、密钥或私密数据。

---

## 目录结构

```text
inkord/
├── ios/                               # iOS 17+ 原生工程（SwiftUI + WidgetKit + XCTest）
├── android/                           # Android 9+（arm64） 原生工程（Kotlin + Jetpack Compose）
└── .github/workflows/
    ├── build-ios-ipa.yml              # iOS 单元测试 + 未签名 IPA 自动构建（仅 ios/ 变更触发）
    └── build-android-apk.yml          # Android Release APK 自动构建与签名校验（仅 android/ 变更触发）
```

---

## 核心功能

### 0. 单一像素工作室（v6.1.0）
- 工作室是唯一首页；日历墙、财务桌、小墨工位、书架和小厨房展开原生功能房间，关闭房间返回原场景。
- 取消独立经典五栏和启动模式开关；本次仅重构客户端导航，保留原生编辑、离线数据、家庭共享与桌面小组件入口。
- 常驻场景在功能房间打开时暂停绘制，已访问房间保留当前会话的筛选、滚动和草稿状态。快捷操作仅打开功能或编辑表单，不直接修改业务数据。

### 1. 墨序 AI（核心智能中枢）
- **多模型与流式对话**：支持 DeepSeek、OpenRouter、Gemini、OpenAI 兼容接口及自定义 HTTPS 端点，支持多会话管理、多配置档案切换与自动上下文长度压缩。
- **深度思考模式**：支持关闭 / 低 / 中 / 高多档思考强度，折叠展示完整推理过程。
- **实时额度 / 余额监控**：上下文胶囊旁实时显示 DeepSeek / OpenRouter / OneAPI 账户余额（或每日 Token 消耗），低余额自动高亮提醒。
- **全模块原生联动（39+ 工具）**：直接联动记账、本地知识库、提醒事项、系统日历与公司行事历导入、小厨房菜谱与封面图、联网检索与动态网页渲染、快捷指令及双向 MCP 协议。
- **图片理解与操作**：支持多模态识图 + iOS Apple Vision 离线版面 OCR，纯文本模型同样可操作用户发送的图片（设为菜谱封面或存入知识库）。

### 2. 多账本智能记账
- 支持支出 / 收入 / 转账、多账本独立预算、二级分类与自定义图标、资产账户管理及月度/年度报表统计。
- 支持微信账单 CSV、支付宝账单 CSV 及通用 CSV/JSON 导入（自动去重）与导出。
- iOS 内置 `AppIntents`，支持通过快捷指令截取支付截图自动识别金额，逐项确认账本、分类与付款账户。

### 3. 全格式本地知识库
- 支持 `Markdown`、`TXT`、`PDF`、`Word (.docx)`、`Excel (.xlsx)`、`PPT (.pptx)`、图片与压缩包目录。
- 支持文件夹分类、常驻搜索、全文关键词深度检索、PDF 目录大纲提取与按页阅读、扫描件 OCR 及文档批注整理。

### 4. 提醒事项与公司行事历
- 统一管理「今日事项」与「提醒事项」，支持自定义每 N 天循环提醒（如每 3 天 / 每 7 天）及 iOS 系统提醒单次同步。
- **通用行事历导入**：支持文件导入、文本粘贴或直接交由 AI 批量导入 `JSON` / `CSV` / `ICS` 公司放假与调班表，自动在月历与桌面月历小组件渲染 `休 / 班 / 工 / 行` 角标。

### 5. 小厨房（本地 + 家庭共享）
- 菜品与实拍封面图管理、标准化食谱模板与完整食材展示、每日点菜、家庭成员心愿单与一键去重汇总采购清单。

### 6. 桌面小组件与个性化主题
- 双端均提供多款原生桌面小组件（今日事项、月历角标、账本摘要与快捷入口），自动同步浅色 / 深色模式与多套主题配色。

### 7. 私有同步中心与直连更新
- 在左上角「登录中心 → 连接中心地址」填入你的私有服务器 HTTPS 地址，即可开启定时自动云同步、家庭账本/小厨房/AI API Key 共享。
- 支持服务器推送新版检测弹窗：iOS 原生适配 **BariStore / SideStore / AltStore** 源直连更新；Android 支持应用内进度条下载、SHA-256 校验与一键安装。

---

## 云端自动构建（GitHub Actions）

### iOS（免 Mac 编译未签名 `.ipa`）
1. 推送改动至 `ios/` 目录或在 **Actions → Build Unsigned iOS IPA** 手动点击 **Run workflow**。
2. 工作流自动使用 `XcodeGen` 生成工程、在 iOS Simulator 跑完单元测试（`InkordCoreTests`）并打包带 App Group entitlements 的未签名 `.ipa`。
3. 在对应 Run 的 **Artifacts** 下载 `Inkord-iOS-v<版本号>-unsigned.ipa`，通过 **BariStore / SideStore / AltStore** 安装到 iPhone（选择 **Keep App Extensions** 以保留小组件）。

### Android（编译签名 `.apk`）
1. 推送改动至 `android/` 目录或在 **Actions → Build Android APK** 手动点击 **Run workflow**。
2. 工作流使用 JDK 17 + Gradle 8.9 编译 Release APK 并完成 `apksigner` 校验。
3. 在对应 Run 的 **Artifacts** 下载 `Inkord-Android-v<版本号>-OnePlus13.apk` 安装到 Android 手机。
4. （可选）如需长期固定签名以支持覆盖升级，在仓库 **Settings → Secrets and variables → Actions** 配置 `ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS`、`ANDROID_KEY_PASSWORD`。
