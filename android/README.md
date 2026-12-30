# 墨序 Inkord — Android 原生客户端与桌面小组件

**墨序（Inkord）** 是一款本地优先、以 AI Agent 为核心的个人与家庭原生生产力 App（Android 8.0+ / API 26+ / Kotlin + Jetpack Compose），界面与核心能力对齐 iOS 端，支持完全离线使用，也可连接自建私有同步中心实现跨设备备份、家庭共享与应用内直连更新。

> 本仓库为已脱敏的公开构建仓库，不含任何个人服务器域名、密钥或私密数据。

---

## 核心特性

### 1. 墨序 AI（核心智能中枢）
- **多模型配置与流式对话**：支持 DeepSeek、OpenRouter、Gemini、OpenAI 兼容接口及自定义端点，支持多会话管理与上下文长度可视化压缩。
- **深度思考模式**：支持可调思考强度与折叠式思考过程展示。
- **实时额度 / 余额胶囊**：上下文指示条旁实时拉取并展示 DeepSeek / OpenRouter / OneAPI 余额或当日 Token 用量，低余额自动高亮提醒。
- **全模块工具联动**：支持 AI 直接记账、检索与写入知识库、新增循环提醒、批量导入公司行事历（`calendar_import_batch`）、管理小厨房菜谱及双向 MCP 接入。

### 2. 多账本记账
- 支持支出 / 收入 / 转账、多账本与二级分类、资产账户统计、月度趋势报表，以及 CSV / JSON 导入导出与重复项过滤。

### 3. 全格式本地知识库
- 支持常见文档导入、文件夹分类、常驻搜索框快速检索与正文预览，直接供 AI Agent 检索引用。

### 4. 提醒事项与公司行事历
- 分为「今日事项」与「提醒事项」，支持每 N 天自定义循环提醒与月历视图。
- **通用行事历导入**：支持文件选择或粘贴 `JSON` / `CSV` / `ICS` 放假调班表，自动在月历与桌面月历小组件渲染 `休 / 班 / 工 / 行` 角标。

### 5. 小厨房（本地 + 家庭共享）
- 菜品与实拍封面图管理、完整食材与食谱步骤展示、每日点菜、家庭成员协同与采购清单汇总。

### 6. 原生桌面小组件与主题
- 提供多款 Jetpack / RemoteViews 桌面小组件（今日事项、月历角标、账本摘要与快捷入口），支持浅色 / 深色模式与多套主题配色同步变色。

### 7. 私有同步中心与应用内直连更新
- 在「登录中心」配置你的私有服务器 HTTPS 地址即可启用定时自动云同步、家庭账本/小厨房/AI Key 共享，以及新版检测弹窗、应用内进度下载、SHA-256 校验与一键安装更新。

---

## 云端编译签名 `.apk`

本仓库已配置 GitHub Actions 工作流 [.github/workflows/build-android-apk.yml](.github/workflows/build-android-apk.yml)：
1. Fork 本仓库或推送至 `main` 分支（也可在 Actions 页面手动触发 **Run workflow**）。
2. 工作流自动使用 JDK 17 + Gradle 8.9 编译 Release APK 并完成 `apksigner` 证书校验。
3. 构建完成后，在对应 Run 的 **Artifacts** 下载 `Inkord-Android-v<版本号>-OnePlus13.apk`。

### 可选：配置固定签名密钥（推荐）
如需每次新版本直接覆盖安装而不提示签名不一致，可在仓库 **Settings → Secrets and variables → Actions** 中添加以下 4 个 Secrets：
- `ANDROID_KEYSTORE_BASE64`（Keystore 文件的 Base64 编码）
- `ANDROID_KEYSTORE_PASSWORD`
- `ANDROID_KEY_ALIAS`
- `ANDROID_KEY_PASSWORD`

未配置时，CI 会自动生成临时自签名证书完成打包。
