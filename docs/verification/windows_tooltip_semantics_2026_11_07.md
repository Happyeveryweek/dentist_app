# Windows 患者选择触发 AXTree 错误及同类入口排查

日期：2026-11-07。范围：Windows 控件语义修复、隔离复现和同类入口检查。

## 结论与证据

主人反馈：完整启动后，在“添加预约 → 选择患者”弹窗出现 `Failed to update ui::AXTree, error: 167 will not be in the tree and is not the new root`。此反馈将首发入口从未知缩小到患者选择弹窗；编号是本次进程中的语义节点 ID，不是患者 ID 或按钮 ID。

当前 Flutter 3.44.6 的隔离测试已在实际 `PatientSelectionDialog` 复现：打开弹窗后，在同一患者行的姓名、病历号提示之间切换，提交给引擎的语义更新包含无法从根节点访问的节点。新增检查拦截真实 `SemanticsUpdateBuilder.updateNode` 参数并转发给原 builder，按 `childrenInTraversalOrder` 检查整棵提交树；不是只看 Flutter 渲染树是否能找到控件。

本次复现发生在悬浮提示显示／切换时；尚未在原生 Windows 应用中复现主人“刚打开弹窗”的精确鼠标位置及首帧时序。因此已经确认该控件内存在与错误条件相符的缺陷路径，但不将隔离测试等同于原生控制台已验收。

原因与前轮 SDK 源码检查一致：`ListView` 的行语义合并可以把多个 Tooltip 的遍历锚点并入一个节点；当前框架仅保留第一个 traversal parent 标识，另一个提示浮层出现后失去父节点关联。Windows 的 AXTree 校验拒绝这类更新。

相关官方仓库记录（前轮已查询核对）：[issue #182444](https://github.com/flutter/flutter/issues/182444) 、[未合并的修复提案 #190344](https://github.com/flutter/flutter/pull/190344) 。热重启保留原生桥和旧错误字符串的机制见 [前轮诊断](windows_material_patient_pickers_ax_audit_2026_11_06.md) 。

## 最小修复

新增 `windows_app/lib/widgets/desktop_tooltip.dart`，在原生 `Tooltip` 外增加 `Semantics(container: true)`，让每个提示保留独立遍历锚点。继续使用原 Tooltip 的主题、显示时机和内容，保留无障碍文本与操作。

仅在已复现的控件中复用，共替换 6 处构建入口：

| 修改位置 | 对应问题与覆盖范围 |
| --- | --- |
| `widgets/patient_selection_dialog.dart` | 姓名和资料列提示；预约、财务共用患者弹窗同时受益。 |
| `features/appointments/widgets/appointment_list.dart` | 一行同时存在非空牙位和治疗项目提示时，切换到第二个提示复现孤立节点。 |
| `widgets/data_list/data_list.dart` | 公共 `GhostIconButton` 多按钮在列表行中同时禁用时可合并锚点；修复共用入口，不改各模块权限或回调。 |
| `widgets/stats/soft_stats_chrome.dart` | 公共 `SoftStatsIconBtn` 的禁用按钮在列表行组合下同样复现；属于组件边界回归，未认定当前每个统计页都实际采用这一组合。 |

患者弹窗及预约列表修复前的“不得提交孤立节点”断言失败，修复后通过。公共禁用行操作、禁用统计按钮分别独立复现并验证，避免用组合中的第一个失败误判后续按钮。

没有改 Flutter SDK、系统无障碍开关、日志过滤、数据库结构、业务保存逻辑或 Android。未更改视觉样式和弹窗尺寸。

## 其它位置检查

检索限定 `windows_app/lib/**/*.dart`，排除 `.bak_*` 备份文本。修复前有 25 处显式 Tooltip 调用；修改后为 20 处（含公共封装自身），另检索 101 处 `tooltip:` 命名参数调用。已阅读调用结构，并对共用列表、选择面板、操作按钮及分页做重点动态覆盖；未声称所有页面及每个运行状态都完成原生验收。

| 验证对象 | 本轮结果 |
| --- | --- |
| 实际预约表单嵌套患者弹窗 | 打开、提示切换、提示显示中搜索、滚动、关闭、重开两次，更新节点均可从根访问。 |
| 财务共用患者弹窗 | 多列提示切换通过。 |
| 患者管理实际列表行 | 日期和操作提示切换通过。 |
| 预约管理实际列表行 | 使用非空牙位和治疗项目，修复后切换通过。 |
| 材料类型、单位、类型筛选 | 使用真实控件和锚点打开菜单，逐项悬停通过。 |
| 财务详情行 | 收费方式图片和编辑／删除提示切换通过。 |
| 备份日志 | 路径和复制／详情等操作提示切换通过；不执行备份或复制。 |
| 公共行操作、统计按钮 | 启用、禁用两种状态分别通过。 |
| 标准 IconButton | 同一列表行的启用、禁用提示组合均通过，未全局替换标准按钮。 |
| 公共分页 | 页码、跳页等提示切换通过。 |
| 其它显式提示及业务按钮入口 | 已静态检查，含仪表盘、详情入口、患者材料／病历、牙位操作、设置目录／检测对象等；未现场逐一触发，不将“未发现相同结构”写成“绝不会触发”。 |

## 验证结果及边界

- 本轮 7 个 Dart 文件已格式化，`flutter analyze --no-pub` 无问题。
- 新增 `test/widgets/tooltip_semantics_test.dart` 共 17 项语义专项全部通过，配套 `test/support/semantics_update_recorder.dart` 逐帧检查提交树。
- 相关组合共 59 项通过、2 项失败。除上述语义专项，覆盖患者选择搜索／原对象返回／键盘／大字体、统一悬停、分页、预约视图和编辑历史字段保留等。
- 两项失败为 `financial_statistics_summary_card_style_test.dart`、`patient_statistics_summary_card_style_test.dart`，它们读取统计源码并要求出现 `color: cardColor.withValues(alpha: 0.1)` 等固定字符串。两项测试及读取的两个统计源码文件本轮均未修改；不是新语义回归失败，未扩大修改这些样式断言。
- 患者选择既有窄窗口测试有点击未命中警告，断言通过，未为消除警告改动该测试。
- 未启动／构建业务应用，未访问或修改真实业务数据。隔离语义树验证通过不能代替 Windows 原生 UIA／MSAA 与屏幕阅读器验收。

相关组合在 `windows_app/` 执行：

```text
flutter test --no-pub test/widgets/tooltip_semantics_test.dart test/widgets/patient_selection_dialog_test.dart test/widgets/unified_hover_states_test.dart test/widgets/pagination_control_test.dart test/features/appointments/widgets/appointment_views_test.dart test/features/appointments/appointment_untouched_fields_form_test.dart test/features/financial/widgets/financial_statistics_summary_card_style_test.dart test/features/patients/widgets/patient_statistics_summary_card_style_test.dart
```

设备验收先停止当前调试进程，确认完全退出后重新启动；不要沿用已经产生旧错误的热重启会话。重点操作添加预约的患者选择、姓名／病历号／电话悬停切换、搜索／滚动／关闭／重开，以及预约列表中牙位／治疗提示切换。若干净进程仍报错，保留首次报错前的动作继续复现，不用重复旧日志判断修复失效或修改全局无障碍配置。
