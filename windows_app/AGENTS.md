# AGENTS.md

## 项目范围

- 本目录是 Windows 端 Flutter 项目。
- 用户未明确说明目标平台时，默认修改本目录。
- 不同步修改 Android 端，除非用户明确要求跨平台处理。

## 开发约定

- 默认只改 `lib/`、`test/`、`assets/` 和必要文档。
- 修改 `windows/`、`installer/`、安装脚本、系统路径、发布配置前先说明影响并等待确认。
- 新 UI 的主题视觉必须来自 `Theme.of(context)`、`context.tokens` 或统一语义常量；医学识别色等业务颜色集中定义后使用，不在业务页面自行建立主题体系。
- 公共组件在内部读取主题，不要求调用方传入固定品牌色；新主题只扩展 token 和主题构建入口。
- 列表或可滚动行内的自定义悬浮提示复用 `lib/widgets/desktop_tooltip.dart`，为每个浮层保留独立语义遍历锚点，包含禁用按钮；不要把多个提示锚点合并到同一语义节点，也不能用关闭无障碍或屏蔽日志处理 AXTree 错误。
- 涉及此类提示的新增／修改，使用 `test/support/semantics_update_recorder.dart` 检查实际提交给引擎的节点可达性，覆盖悬停切换及相关的搜索、滚动、关闭／重开；定位依据与验证边界见 [Tooltip 语义修复](../docs/verification/windows_tooltip_semantics_2026_11_07.md) 。
- 运行 Windows 应用只在用户明确要求时执行：`cmd.exe /c flutter run -d windows`。
- 构建 Windows 应用只在用户明确要求时执行：`cmd.exe /c flutter build windows`。
