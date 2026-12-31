# Gemini / Antigravity 项目指引

请严格遵守仓库根目录 [AGENTS.md](./AGENTS.md) 中的全部开发规范。

## 最高优先级红线（摘要）

1. **UI 改动先预览审核，再改代码**：任何涉及界面布局、配色、组件、弹窗、图标或交互流程的改动，**必须先更新 [design/ui-preview.html](./design/ui-preview.html) 和 [design/UI_DESIGN.md](./design/UI_DESIGN.md)**，请用户在浏览器打开预览页审核确认后，方可修改 `entry/src/main/ets/` 中的 ArkUI 代码；实现完成后需确保 HTML 预览页与实际 APP 界面 1:1 同步。
2. **零联网隐私原则**：禁止引入任何网络权限或联网请求。
3. **验证**：核心逻辑改动需运行 `npm test`。
