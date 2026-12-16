# 零钥 2FA (ZeroKey)

纯血鸿蒙（HarmonyOS 5 / 6 / 7，API 12+）**零联网、纯本地离线**两步验证器。

- **包名（BundleName）**：`io.github.zhihuihu.zerokey`
- **最低兼容版本**：`HarmonyOS 5.0.0 (API 12)`，向下兼容鸿蒙 5 / 6 / 7 全系列
- **核心理念**：不申请任何网络权限（无 `ohos.permission.INTERNET`），应用在设备的本地加密库中保存密钥。

---

## 核心特性

### 1. 标准与主流算法全支持
- **TOTP (RFC 6238)** & **HOTP (RFC 4226)**：完整支持 `SHA1` / `SHA256` / `SHA512`，`6` / `8` 位，自定义周期（30s / 60s 等）。
- **Steam Guard**：原生支持 5 位字母数字令牌。
- 倒计时最后 5 秒自动预警并展示**「下一码预览」**，支持**点击隐藏/显示防窥屏**与**复制后自动清除剪贴板**。

### 2. 纵深本地安全架构
- **HUKS 硬件信封加密**：在 TEE 安全环境中生成不可导出的 AES-256-GCM 主密钥（KEK）包裹数据密钥（DEK）。
- **双重加密数据库**：RDB 开启 `S4` 级库加密 + 每条令牌 `secret` 独立随机 IV 的 AES-256-GCM 字段加密。
- **全局锁屏与敏感操作验证**：屏幕保护默认开启，应用锁默认关闭。查看已存密钥和明文导出（二维码、链接、备份文件）默认使用设备身份验证，可在「设置 → 隐私与安全 → 敏感操作验证」统一调整。回收站保留 30 天并支持删除撤销。

### 3. 全主流 2FA 扫码与文本/文件导入导出兼容

| 格式 / 来源 App | 导入 | 导出 | 说明 |
| :--- | :---: | :---: | :--- |
| **零钥加密文本块** (`.zkbak` / 复制文本) | ✅ | ✅ | PBKDF2-HMAC-SHA256 + AES-256-GCM，可安全复制到备忘录/邮件/微信收藏 |
| **零钥明文备份** (`.json`) | ✅ | ✅ | 在「创建备份」选择「明文备份」。文件包含账号密钥，恢复时无需备份口令 |
| **Google Authenticator** (`otpauth-migration://`) | ✅ | ✅ | 轻量 Protobuf 编解码，支持**多张迁移二维码连扫合并**及**分批二维码/文本导出** |
| **通用明文 URI 列表** (`otpauth://`) | ✅ | ✅ | 支持一键复制为多行文本或文件，兼容 Ente Auth / FreeOTP+ / Stratum 等 |
| **Aegis Authenticator** (明文 & 加密 JSON) | ✅ | ✅ | 内置纯 ArkTS RFC 7914 Scrypt，支持直接解密导入 Aegis 加密库 |
| **2FAS Auth** (明文 & 加密 `.2fas`) | ✅ | — | 支持直接解密 PBKDF2 + AES-256-GCM 加密 `.2fas` 备份 |
| **Bitwarden / Vaultwarden** (JSON & CSV) | ✅ | — | 自动解析 `otpauth://`、裸密钥与 `steam://` |
| **1Password** (CSV) | ✅ | — | 自动识别 OTP 列与 `otpauth://` 字段 |
| **相册图片二维码** | ✅ | — | 调用系统 PhotoViewPicker + ScanKit 离线识图 |

所有导入方式均汇总至**「导入预览与指纹去重」**确认列表，自动区分新增、完全重复与密钥冲突。

---

## 工程结构

```text
├── AppScope/                # 全局应用配置（包名 io.github.zhihuihu.zerokey，图标与多语言）
├── core/                    # @zerokey/core 纯 ArkTS 核心引擎 HAR（零平台依赖，可独立单测）
│   ├── Index.ets            # HAR 公共导出入口
│   └── src/main/ets/
│       ├── models/          # 领域模型 & 内置 40+ 国内外主流品牌视觉匹配
│       ├── crypto/          # Base32/Base64/UTF-8 · SHA1/256/512 · HMAC · Scrypt · TOTP/HOTP/Steam
│       ├── protocol/        # otpauth:// 与 Google Migration Protobuf 编解码
│       └── migration/       # 加密文本备份 · Aegis · 2FAS · Bitwarden · 1Password · 自动探测 · 去重
├── entry/                   # 纯血鸿蒙主应用 HAP（API 12+）
│   └── src/main/ets/
│       ├── entryability/    # 窗口隐私模式 & 后台自动锁定
│       ├── services/        # CryptoArchitectureKit / HUKS / RDB / UserAuth / ScanKit / FileKit
│       ├── components/      # OtpCard / LockOverlay
│       └── pages/           # 首页 / 手动编辑 / 导入与文本导出 / 回收站 / 设置
└── tests/                   # Node.js 24 本地单元测试（无需 DevEco Studio 即可验证核心引擎）
```

---

## 本地测试与构建指南

### 1. 无需 DevEco Studio 运行核心单元测试
确保本地已安装 Node.js 24+，在根目录直接执行：

```bash
npm test
```

测试涵盖 RFC 4226 / RFC 6238 官方测试向量（SHA1/SHA256/SHA512）、RFC 7914 Scrypt、Steam Guard、Google Authenticator 多码 Protobuf 编解码、以及全部主流 2FA 加密/明文导入导出格式。

### 2. 使用 DevEco Studio 构建纯血鸿蒙真机包
1. 安装最新版 **DevEco Studio**（含 HarmonyOS SDK API 12+ / 鸿蒙 5~7 SDK）。
2. 选择 **File -> Open** 打开本工程目录 `d:\my\ai\2FA`。
3. 点击 **File -> Project Structure -> Signing Configs** 勾选自动签名（真机调试）或配置华为 AGC 正式发布证书。
4. 运行 `entry` 模块到纯血鸿蒙真机或模拟器，或执行 **Build -> Build Hap(s)/APP(s)** 生成上架华为应用市场的 `.app` 包。
