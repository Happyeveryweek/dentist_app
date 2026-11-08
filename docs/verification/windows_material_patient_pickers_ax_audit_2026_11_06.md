# Windows 材料菜单、患者选择弹窗及控制台错误排查

日期：2026-11-06。范围：Windows UI 修改、日志诊断与确认后的材料编码查询修复；未修改 Android、真实业务数据、数据库结构或 Flutter SDK，未运行／构建应用。

2026-11-07 后续：主人已报告预约患者选择的首发入口，实际控件的孤立语义更新已隔离复现并作局部修复，同类入口排查与最新验证见 [Tooltip 语义修复](windows_tooltip_semantics_2026_11_07.md) 。下文保留前轮诊断时的已知范围。

## 界面修改

- 材料列表类型筛选、添加／编辑材料类型、单位菜单共用 `material_option_picker.dart`，复用 `DesktopPicker`，跟随当前主题。
- 以完整输入框或筛选按钮为锚点，下方空间不足时向上展开；两侧都不足时收缩菜单并滚动，保留窗口安全边距。类型两列、单位三列，标出当前值，筛选保留“全部”。
- 单位仍可手写，取消不改变输入，类型选项及回调语义保持原有行为。
- `DesktopPicker.fitToAvailableSide` 默认关闭，本轮仅材料菜单开启，其他日期／时间等调用维持原定位策略。
- 预约、财务复用 `patient_selection_dialog.dart`，目标尺寸由 780×670 缩至 640×520，改用公共主题顶栏，收紧搜索与列表间距，普通宽度仍显示电话。小窗口自适应，放大字体时按实际行高显示。
- 保留姓名／拼音／首字母／病历号／电话搜索、键盘选择、取消语义、懒加载以及返回患者原对象的行为。

效果图为隔离 widget 使用真实字体及阴影生成，均已查看；不是完整 Windows 应用的现场截图。

| 场景 | 单位 | 类型 |
| --- | --- | --- |
| 添加材料 | [单位菜单](windows_material_add_unit_2026_11_06.png) | [类型菜单](windows_material_add_type_2026_11_06.png) |
| 编辑材料 | [单位菜单](windows_material_edit_unit_2026_11_06.png) | [类型菜单](windows_material_edit_type_2026_11_06.png) |

患者弹窗：[预约](windows_appointment_patient_picker_2026_11_06.png) 、[财务](windows_finance_patient_picker_2026_11_06.png) 。

## 材料编码查询失败：已确认并修复

`windows_app/lib/data_sources/sqlite_material_data_source.dart:209` 的 `getNextMaterialCode()` 原先使用 `LIKE "M%"`。本机 SQLite 将双引号内容当作标识符，实际错误为 `no such column: "M%" - should this be a string literal in single-quotes?`。

本地既有 `error_logs.txt` 的 2026-10-26、2026-11-06 21:35:31 和 21:47:23 均有相同异常，早于本轮菜单修改。原查询异常后函数返回 `M301`，这不是成功取得下一个编码，存在重复候选编码风险；不据此认定已产生重复数据。

调用代码只有材料表单的两处业务入口：新增表单初始化，以及保存时编码为空。因而该条日志可定位到材料表单自动取号过程；仅凭日志不能区分这两个入口，更不能用它证明随后 AXTree 的首次触发按钮。

初次隔离内存数据库放入 `M301`、`M318`：原查询复现异常；改成 `LIKE ?` 并绑定 `['M%']` 后得到最大编码 `M318`。后续主人确认修复，生产代码现已采用该参数化查询，保留数字排序及原有编号规则，未改异常兜底策略。

新增永久测试 `windows_app/test/data_sources/sqlite_material_code_test.dart`，使用项目材料表结构和真实内存 SQLite 调用数据源。修复前 3 项失败，分别应取 `M319`、`M1001`、无 M 编码时的 `M308`，实际均为 `M301`；修复后 4 项全部通过，另覆盖空表首号与取号前后材料内容不变。与材料表单历史字段保留、添加／编辑／查看布局组合共 8 项通过，最终静态检查无问题。未访问业务库或修复历史数据。

## AXTree：Windows 原生语义更新错误，具体首次触发控件待确认

当前 SDK 为 Flutter 3.44.6 stable、framework `ee80f08bbf97172ec030b8751ceab557177a34a6`、engine `83675ed27633283e7fc296c8bca22e841224c096`。

### 已核对的本机 SDK 源码

路径相对于 Flutter SDK 根目录：

| 文件／位置 | 证据 |
| --- | --- |
| `engine/src/flutter/shell/platform/common/accessibility_bridge.cc:108` | 调用 `tree_->Unserialize(update)`，随后读取 `tree_->error()`；错误字符串非空便输出用户看到的日志，没有根据此次返回值区分新旧失败。 |
| `engine/src/flutter/third_party/accessibility/ax/ax_tree.cc:969`、`:1346` | 更新中的节点既不属于待形成的树、又不是新根时拒绝更新；已核对的更新函数未清空此前的 `error_`。因此后续相同编号日志可能沿用上一次失败信息，不能视作同一控件每次重新触发的证据。 |
| `engine/src/flutter/shell/platform/windows/flutter_windows_engine.cc:1002` | `OnPreEngineRestart()` 重置键盘状态，没有重建无障碍桥。 |
| `engine/src/flutter/shell/platform/windows/flutter_windows_view.cc:902` | 无障碍启用状态改变时才销毁／创建 bridge；热重启保持原生窗口时可保留旧 bridge 及错误状态。 |
| `engine/src/flutter/shell/platform/windows/flutter_window.cc:795` | UIA／MSAA 对象查询会启用语义，不等同于用户一定打开了 Narrator；未确认是哪一个客户端启用。 |
| `packages/flutter/lib/src/semantics/semantics.dart:6684`、`:6779` | 配置兼容性未拒绝不同 traversal parent 标识，吸收配置时 `??=` 可只保留第一个标识。 |

用户日志中同一 PID 22072、同一旧编号 1156 在新一轮 `main()` 前仍报错，与原生 bridge 和错误信息跨热重启保留的机制一致。日志实际显示的是 hot restart；hot reload 同样不会重建整个 Windows 进程。完整退出当前进程再启动可重建这部分状态，但不是首次触发缺陷的永久修复，也尚未在本次会话中现场验证恢复结果。

Android 使用 `shell/platform/android/io/flutter/view/AccessibilityBridge.java`，不走这条 Windows Chromium AXTree 校验和日志路径；不能据此推定 Android 所有语义行为都没有问题。

### 官方仓库记录及隔离复现边界

- [Flutter issue #182444](https://github.com/flutter/flutter/issues/182444) 记录 Windows `ListView` 与悬浮提示触发相同错误，包含热重启后持续的反馈；查询时仍开放。
- [PR #190344](https://github.com/flutter/flutter/pull/190344) 提出不同 traversal parent 被合并的原因与测试；查询时已关闭但未合并，不能作为已发布修复或“升级必好”的依据。
- 本机当前 SDK 的两项隔离测试通过：两个不同 traversal parent 配置被判兼容、合并后丢失第二个；实际 `ListView → Row → Semantics(A/B)` 也只保留一个标识。此处“通过”指成功复现缺陷，不是缺陷已经修复。
- 项目存在列表、悬浮提示及弹层等相关控件，但没有用户首次失败时的语义树快照与输入事件记录，尚未现场复现完整原生 AXTree 错误，不能断定某一个按钮、菜单或本轮 UI 改动就是首发原因。
- 两类日志分别来自 SQLite 查询与无障碍树更新，当前证据不支持 SQL 异常造成 AXTree 错误的因果关系。

未关闭无障碍功能、屏蔽引擎日志或修改 SDK。后续应从完整重启的干净进程复现首次错误，核对当帧语义节点与列表／Tooltip 的对应关系，再决定局部语义边界修复或经验证的 SDK 修复；不以单纯隐藏日志代替修复。

## 验证

- `dart format`：本轮 8 个 Dart 文件格式正确。
- `flutter analyze --no-pub`：最终检查无问题。
- 最终相关组合测试 55 项全部通过：材料菜单上下定位／安全边距／不足时收缩、选择与取消、表单历史字段保留、患者搜索与键盘／2000 人懒加载／五主题／小窗口／双倍字体、既有日期时间选择器行为。既有日期测试输出未命中点击位置的警告，断言及最终结果通过，未扩大修改该测试。
- 临时渲染与 SQLite／SDK 诊断测试完成后已清理，仅删除本轮创建的临时测试文件；截图和本报告保留。
- Windows 原生首次触发、完整退出后的恢复及真实窗口效果待现场验收。

本次编码修复专项在 `windows_app/` 执行：

```text
flutter test --no-pub test/data_sources/sqlite_material_code_test.dart test/features/materials/widgets/material_form_preservation_test.dart test/features/materials/widgets/material_dialog_layout_test.dart
```

在 `windows_app/` 执行相关组合测试：

```text
flutter test --no-pub test/features/materials/widgets/material_selector_position_test.dart test/features/materials/widgets/material_type_filter_dropdown_test.dart test/features/materials/widgets/material_dialog_layout_test.dart test/features/materials/widgets/material_form_preservation_test.dart test/widgets/patient_selection_dialog_test.dart test/widgets/desktop_picker_test.dart
```
