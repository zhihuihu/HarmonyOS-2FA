# 知护2FA — AI 协作与开发规范

本文件为所有在本仓库中工作的 AI 编程助手（Antigravity / Claude Code / Codex / Cursor / Copilot 等）的**最高优先级项目规范**。每次修改代码前必须先阅读并遵守本规范。

---

## 1. 强制门禁：UI 改动必须先预览审核，再写代码

> **铁律（不可跳过）**：凡是涉及 **UI / 视觉 / 交互** 的任何修改，AI **严禁**直接改动 `entry/src/main/ets/` 中的页面、组件或主题代码；**必须先更新静态预览页并提交用户审核通过后，才能实施鸿蒙 ArkUI 代码修改。**

### 1.1 触发范围
以下任意改动均受本门禁约束：
- 页面布局、信息层级、间距、圆角、阴影、毛玻璃、动效或转场调整；
- 颜色 Token（`AppTheme.ets`）、字体大小/字重、图标或深浅色适配变更；
- 新增页面、新增/改动半模态面板（Sheet）、上下文菜单、左滑操作、空状态/错误态/锁屏态；
- 关键按钮位置、表单结构或可见文案的显著调整。

> **例外**：纯核心引擎逻辑（`core/`）、非 UI 服务层（`entry/src/main/ets/services/`）、单元测试（`tests/`）以及不产生任何视觉或交互变化的纯内部 Bug 修复，可直接实施代码修改，无需触发 UI 审核门禁。

### 1.2 UI 唯一真源（Source of Truth）
| 文件 / 目录 | 用途 |
| :--- | :--- |
| [design/ui-preview.html](design/ui-preview.html) | **离线 UI 预览总入口（首页）**。双击即可在浏览器无滚动条全屏打开，顶部导航栏可直接切换全部 10 个子页面、深浅色与真机交互原型，**无需安装鸿蒙 APP**。 |
| `design/pages/*.html` | **按模块拆分的独立页面预览**：`add-groups.html`（添加与分组）、`account-edit.html`（添加/编辑/图标）、`import.html`（导入与冲突）、`settings.html`（设置与隐私）、`cloud-sync.html`（华为云同步）、`backup.html`（备份与迁移）、`recycle-lock.html`（回收站与锁屏）、`design-system.html`（Token 与 44 图标）、`prototype.html`（真机交互原型）。 |
| `design/assets/` | 公共预览资源（`preview-base.css`、`preview-icons.js`、`preview-common.js`），零外部网络依赖。 |
| [design/UI_DESIGN.md](design/UI_DESIGN.md) | **当前版本 UI 设计规范文档**。记录色板 Token、字体与圆角规范、全部页面结构、交互状态与 ArkTS 文件映射。 |

### 1.3 必须遵守的四步执行流程
1. **先改对应预览页面与设计文档**：根据用户需求，先修改 `design/ui-preview.html` 或对应模块页 `design/pages/<module>.html`（涉及通用组件/配色时同步改 `design/assets/`；涉及可点击流程时同步改 `design/pages/prototype.html`），并同步更新 `design/UI_DESIGN.md`。保持预览页**一屏无滚动条**与顶部统一导航切换。
2. **暂停并提请用户审核**：向用户展示改动摘要，提供改动到的 HTML 预览页可点击链接，明确指出需要重点查看的页面与状态，并**停止等待用户明确确认**。
3. **审核通过后再改 ArkUI 代码**：仅在用户明确回复确认（如“可以”、“通过”、“按这个改”）后，才开始修改 `entry/src/main/ets/` 下的 ArkTS/ArkUI 代码与资源文件。若用户提出调整意见，先回到步骤 1 更新对应 HTML 并再次确认。
4. **实现完毕后保持 1:1 同步**：ArkUI 代码落地过程中如有细节微调，提交前必须回写对应 HTML 预览页与 `design/UI_DESIGN.md`，保证浏览器打开的页面永远与当前真实 APP 界面一致。

---

## 2. 项目概览与工程红线

- **应用名称**：`知护2FA`（`io.github.zhihuihu.zerokey`，当前版本 `1.1.0`）
- **平台目标**：纯血鸿蒙 HarmonyOS 5 / 6 / 7（Stage 模型，最低 API 12+）
- **隐私与零第三方服务器红线**：严禁接入任何自建服务器或第三方网络请求；`ohos.permission.INTERNET` 仅用于华为官方 `@kit.AccountKit` 账号授权与展示当前登录人头像/昵称，所有验证码同步均通过鸿蒙原生「华为云空间 · 云同步服务」完成。
- **数据与加密兼容红线**：
  - 沿用现有 HUKS 硬件信封加密（KEK 包裹 DEK）+ ArkData RDB `S4` 加密库（`zerokey_vault.db`）+ AssetStoreKit 重装自动恢复机制；
  - 华为云同步使用独立加密库 `zhihu_cloud_sync.db`（`SecurityLevel.S2` + `encrypt: true` → `EncryptedVault` 表），兼容「免口令自动同步（`cloud_auto`）」与「独立同步口令端到端加密（`passphrase_e2ee`）」双模式；
  - 不破坏已发布 `.zkbak` 加密备份、明文 `.json`、Aegis、2FAS、Bitwarden、1Password 与 Google Migration 兼容格式。
- **安全与隐私交互红线**：
  - 全局应用锁（`LockOverlay`）必须覆盖所有页面与弹层；
  - 单账号二维码/链接与批量明文迁出均须遵循「风险提示 → 用户确认」并在离开/锁屏/切后台时清理内存与二维码；
  - 屏幕保护（`PRIVACY_WINDOW`）默认关闭，由用户在设置中按需开启；
  - 读取剪贴板使用鸿蒙原生安全控件 `PasteButton`（保持高对比度不透明样式以通过系统安全校验）。

---

## 3. 代码结构速查

```text
├── AGENTS.md                        # AI 协作规范与 UI 审核门禁（唯一规则真源）
├── CLAUDE.md / GEMINI.md            # 各 AI 客户端自动加载入口（指向 AGENTS.md）
├── design/
│   ├── UI_DESIGN.md                 # 当前 APP（知护2FA）最新 UI 设计文档
│   ├── ui-preview.html              # 离线 UI 预览入口（1. 首页与状态）
│   ├── pages/                       # 按模块拆分的 8 个独立 HTML 预览页与交互原型
│   └── assets/                      # 预览页公共样式、45 枚内嵌矢量图标与自适应缩放外壳
├── core/                            # @zerokey/core 纯 ArkTS 核心库（零平台依赖）
├── entry/src/main/ets/
│   ├── theme/AppTheme.ets           # 浅色 / OLED 深色视觉 Token
│   ├── components/                  # OtpCard / GroupManagerView / LockOverlay / SheetHeader / BrandIconResolver
│   ├── pages/                       # Index / AccountEditPage / ImportPage / SettingsPage / CloudSyncPage / BackupHubPage / RecycleBinPage
│   └── services/                    # VaultStore / VaultRepository / HuksKeyService / AuthService / ScanService / TransferService / PersistentAssetStore / HuaweiAccountService / CloudSyncService
└── tests/                           # Node.js 核心单元测试
```

---

## 4. 验证命令

- 核心单元测试（每次改动 `core/` 或迁移/加解密逻辑后必跑）：
  ```bash
  npm test
  ```
- UI 预览检查：在浏览器打开 `design/ui-preview.html`，分别核对 **浅色 / 深色** 与 **全量画板 / 交互原型** 两种模式，确保无布局溢出、文字截断或对比度问题。
- 鸿蒙包构建：使用 DevEco Studio 5+ 构建 `entry` HAP / APP，并在真机或模拟器验证最低 API 12+ 兼容性。
