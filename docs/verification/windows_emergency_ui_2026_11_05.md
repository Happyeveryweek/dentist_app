# Windows 应急弹窗与离线提示

- 应急录入复用桌面端 `ThemedDialogShell`、`ThemedDialogHeader`、`ThemedDialogFooter` 和主题提示组件；宽度限制为 480，正文可滚动，沿用项目主题颜色。
- 点击开启立即弹框，取消／关闭不检查连接、不授权；确认后在弹窗内显示“正在检测 MySQL 连接与权限”，检查期间禁止关闭与重复提交。成功后自动关闭，页面显示已开启提示，顶部持续显示应急状态；失败／已在线则保留弹窗说明原因，可重试或取消。
- 主库离线状态改为透明背景的紧凑提示，保留警告图标、状态说明及主题色同步页入口。根据实机黑条反馈，补充根布局的页面主题背景承接，避免透明条透出原生窗口黑底；错误与冲突提示不在本次样式变更范围。
- `emergency_offline_panel_test.dart`、`offline_status_presentation_test.dart` 与 `strict_online_write_test.dart` 共 26 项通过，覆盖零预检查、确认单次检查、恢复联网拒绝应急、透明背景及状态消失、主库优先写入。
- 全项目 `flutter analyze --no-pub` 无问题，差异及 UTF-8／LF 检查通过。未运行／构建应用，未改真实数据、schema、重连机制或写入协议；实际桌面视觉待用户验收。
- 本次反馈修正：Windows 弹窗／底色专项 5 项、Android 弹窗专项 5 项通过，包含可控异步检查、弹窗持续可见、重复点击不重复检查、结果手动关闭、透明条下不透明主题背景。
- 随后按确认改为成功自动关闭，删除重复的完成／关闭动作。最新 Android 5 项、Windows 4 项弹窗专项通过，两端全项目静态检查无问题；失败保留与检测期间不关闭规则不变。

## 热重启 AXTree 日志核查

- 用户反馈完整退出后启动正常，仅开发热重载／热重启触发；提交的日志明确包含 `Performing hot restart`。本机只读核对为 Flutter 3.44.6、Dart 3.12.2、engine revision 83675ed276。
- [Flutter 引擎源码](https://github.com/flutter/flutter/blob/master/engine/src/flutter/shell/platform/common/accessibility_bridge.cc) 在 AXTree 更新失败时输出该日志；[官方仓库同类报告](https://github.com/flutter/flutter/issues/190357) 说明组件语义节点问题可能导致相同错误持续出现，但未证明本项目触发机制与该报告一致。
- 完整退出进程再启动可作为当前开发规避方式；不据此认定根因已修复或正式版本绝不会触发。未关闭无障碍、屏蔽日志、升级 SDK 或修改业务数据逻辑。
