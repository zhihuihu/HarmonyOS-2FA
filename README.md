# 知护2FA

专为纯血鸿蒙（HarmonyOS 5 / 6 / 7，API 12+）打造的**本地优先、零第三方服务器**两步验证器（Two-Factor Authentication），支持通过华为云空间跨设备加密同步。

- **应用名称**：`知护2FA`
- **包名（BundleName）**：`io.github.zhihuihu.zerokey`
- **最低兼容版本**：`HarmonyOS 5.0.0 (API 12)`，支持鸿蒙 5 / 6 / 7（华为云同步需 HarmonyOS 6.1.0+ 及云空间 6.3.0+，低版本平滑降级纯本地运行）
- **隐私原则**：不连接任何第三方服务器；核心密钥采用 HUKS 硬件信封 + `S4` 本地加密库保护，云同步直接存入用户本人的华为云空间（支持端到端独立同步口令）。

---

## 核心特性

### 1. 标准协议与动态口令
- **TOTP (RFC 6238)** & **HOTP (RFC 4226)**：支持 `SHA1` / `SHA256` / `SHA512`，`6` / `8` 位，自定义刷新周期（30s / 60s 等）。
- **Steam Guard**：原生支持 5 位字母数字令牌。
- 倒计时最后 5 秒提醒并显示**下一码预览**，轻触卡片一键复制当前验证码。
- 原生鸿蒙动效体验：数字翻转过渡、弹性回弹列表、长按悬浮上下文菜单与平滑环形倒计时进度。

### 2. 本地安全架构与华为云同步
- **HUKS 硬件信封加密**：在系统安全环境（TEE）内生成不可导出的 AES-256-GCM 主密钥（KEK）包裹数据密钥（DEK）。
- **双重本地加密**：ArkData RDB 开启 `S4` 级加密存储，每条令牌的 `secret` 使用独立随机 IV 进行 AES-256-GCM 加密。
- **华为云同步（双加密模式可选）**：通过鸿蒙原生 ArkData 端云协同对接用户本人的华为云空间（`zhihu_cloud_sync` → `EncryptedVault`），兼容 **免口令自动同步**（云空间 `Encrypted String` 自动加密）与 **独立同步口令**（端侧 PBKDF2-HMAC-SHA256 + AES-256-GCM 零知识加密），支持跨设备确定性合并去重、HOTP 计数器防回退与 90 天永久删除墓碑同步。
- **本机防护选项**：支持应用锁（人脸/指纹/设备锁屏密码）及可配置自动锁定超时、屏幕防截屏保护（`PRIVACY_WINDOW`，默认关闭可按需开启）、回收站 30 天误删恢复与一键清空本地数据。

### 3. 账号管理与品牌图标
- 内置 **44 个**常见国内外服务全铺满矢量品牌图标，支持自动识别匹配及编辑页快捷切换。
- 支持自定义分组（支持就地重命名与快速建组）、置顶排序、左滑快捷操作与关键词搜索。

### 4. 主流 2FA 导入与导出兼容

| 格式 / 来源 App | 导入 | 导出 | 说明 |
| :--- | :---: | :---: | :--- |
| **本应用加密文本备份** (`.zkbak` / 文本) | ✅ | ✅ | PBKDF2-HMAC-SHA256 + AES-256-GCM，可安全复制存档或导出文件 |
| **本应用明文备份** (`.json`) | ✅ | ✅ | 完整保留账号元数据，恢复时无需口令 |
| **Google Authenticator** (`otpauth-migration://`) | ✅ | ✅ | 轻量 Protobuf 编解码，支持多张迁移二维码连扫合并及分批二维码/文本导出 |
| **通用明文 URI 列表** (`otpauth://`) | ✅ | ✅ | 一键复制多行文本或文件，兼容主流标准验证器 |
| **Aegis Authenticator** (明文 & 加密 JSON) | ✅ | ✅ | 内置纯 ArkTS RFC 7914 Scrypt，支持直接解密导入 Aegis 加密库 |
| **2FAS Auth** (明文 & 加密 `.2fas`) | ✅ | — | 支持直接解密 PBKDF2 + AES-256-GCM 加密 `.2fas` 备份 |
| **Bitwarden / Vaultwarden** (JSON & CSV) | ✅ | — | 自动解析 `otpauth://`、裸密钥与 `steam://` |
| **1Password** (CSV) | ✅ | — | 自动识别 OTP 列与 `otpauth://` 字段 |
| **通用第三方 JSON**（Authen / andOTP / Raivo / Stratum / FreeOTP+ 等） | ✅ | — | 自动探测常见字段与顶层数组/嵌套结构，兼容字节数组密钥与 UTF-8 BOM |
| **相册图片二维码** | ✅ | — | 调用系统 PhotoViewPicker + ScanKit 离线识别 |

所有批量导入均经过**预览与指纹去重**流程，自动识别新增项、完全重复项与密钥冲突项。

---

## UI 设计与离线预览

无需安装鸿蒙 APP，直接在浏览器打开本地 HTML 即可查看当前版本的全部界面、深浅色模式与交互原型：

- **UI 设计规范文档**：[design/UI_DESIGN.md](./design/UI_DESIGN.md)
- **全量离线 UI 预览页**：[design/ui-preview.html](./design/ui-preview.html)（按模块拆分为 10 个无滚动条一屏页面，支持顶部快捷切换、浅色 / OLED 深色与真机交互原型）
- **AI 协作与 UI 审核规范**：[AGENTS.md](./AGENTS.md)（任何 UI 改动须先更新 HTML 预览页并经审核确认后再修改 ArkUI 代码）

---

## 工程结构

```text
├── AGENTS.md / CLAUDE.md / GEMINI.md  # AI 协作规范与 UI 先审后改门禁
├── design/                  # 当前版本 UI 设计文档（UI_DESIGN.md）与离线预览页（ui-preview.html）
├── AppScope/                # 应用级全局配置（包名、图标与多语言资源）
├── core/                    # @zerokey/core 纯 ArkTS 核心引擎 HAR（零平台依赖，可独立单测）
│   ├── Index.ets            # HAR 公共导出入口
│   └── src/main/ets/
│       ├── models/          # 领域模型 & 内置 44+ 品牌视觉匹配规则
│       ├── crypto/          # Base32/Base64/UTF-8 · SHA1/256/512 · HMAC · Scrypt · TOTP/HOTP/Steam
│       ├── protocol/        # otpauth:// 与 Google Migration Protobuf 编解码
│       ├── migration/       # 加密/明文备份 · Aegis · 2FAS · Bitwarden · 1Password · 通用 JSON · 去重
│       └── sync/            # 华为云同步双加密载荷编解码与确定性合并引擎
├── entry/                   # 纯血鸿蒙主应用 HAP（Stage 模型，API 12+）
│   └── src/main/ets/
│       ├── entryability/    # 应用生命周期、沉浸式窗口与隐私保护模式
│       ├── services/        # HUKS / CryptoArchitectureKit / RDB / CloudSync / AccountKit / UserAuth / ScanKit / FileKit
│       ├── components/      # OtpCard / BrandIconResolver / GroupManagerView / LockOverlay / SheetHeader
│       ├── pages/           # 首页 / 添加与编辑 / 备份与迁移 / 导入预览 / 回收站 / 设置 / 华为云同步
│       └── theme/           # 浅色与深色模式主题系统
├── scripts/                 # 品牌图标生成与本地测试加载脚本
└── tests/                   # Node.js 单元测试（不依赖 DevEco Studio）
```

---

## 本地测试与构建

### 1. 运行核心单元测试
安装 Node.js 20+（推荐 Node.js 24），在项目根目录执行：

```bash
npm test
```

涵盖 RFC 4226 / RFC 6238 官方测试向量、RFC 7914 Scrypt、Steam Guard、Google Authenticator 多码 Protobuf 编解码，以及全部主流导入导出与去重逻辑。

### 2. 使用 DevEco Studio 构建与调试
1. 安装 **DevEco Studio 5+**（包含 HarmonyOS API 12+ SDK）。
2. 选择 **File → Open** 打开本项目根目录。
3. 在 **File → Project Structure → Signing Configs** 配置自动签名（真机调试）或华为应用市场发布证书。
4. 运行 `entry` 模块到纯血鸿蒙真机/模拟器，或执行 **Build → Build Hap(s)/APP(s)** 生成上架用的 `.app` 发布包。

---

## 开源协议

本项目基于 [MIT License](./LICENSE) 开源。
