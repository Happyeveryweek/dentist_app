# Android 公共日期时间底部弹层实施验证

日期：2026-10-27。主人比较底部与居中两版后，明确选择底部方案实施。

## 实施

- `picker_sheet.dart` 提供统一的 `showPickerSheet` 打开方式和白色圆角面板。标题与确认区固定，中部可滚动；处理根导航器、键盘 inset、安全区、遮罩／下滑关闭和关闭期间的重复回调。
- `ModernDatePickerDialog` 改为紧凑日历，按需切换年月日输入；日历保留左右滑动，增加年月快捷选择和年份列表，日历与手填均遵守入口上下限，越界初值仅在选择器中定位到最近可选日。
- `ModernDateRangePicker` 与 `ReusableDateRangePicker` 共用单日历，起止日期、快捷预设和手填均为暂选；未选齐禁用确认，取消不调用业务回调，确认返回合法 `DateTimeRange`。保留列表 2000–2100 年和统计各自的日期边界。
- 预约时分使用双列滚动，保留 24 小时制、5 分钟快捷项及任意分钟手填。已有 09:37 等非整 5 分钟值不丢失。
- 迁移患者首诊／牙位／筛选、病历日期、预约表单／筛选、财务新增／编辑／明细／统计、采购日期／统计和 AI 草稿日期／时间入口。财务 B 藕紫、患者青绿、预约蓝及采购绿继续复用现有主题入口。
- 收费和采购重开选择器时读取当前字段，而非重新跳回今天；取消保留原字段。涉及的异步调用补齐生命周期检查。

未修改 Provider、数据库、同步协议、权限或保存逻辑，未运行应用、构建 APK 或提交 Git。

## 验证

在 `android_app/` 下执行：

```text
cmd.exe /c flutter analyze --no-pub
cmd.exe /c flutter test --no-pub test/widgets/modern_date_picker_test.dart test/widgets/mobile_datetime_picker_test.dart test/features/patients/patient_form_redesign_test.dart test/features/ai_assistant/ai_appointment_date_test.dart
```

- 49 项永久专项及相关回归通过，另 1 项临时真实组件渲染通过，共 50 项。视觉修正后复跑 28 项公共选择器／真实入口永久测试与 1 项临时渲染，共 29 项通过。
- 覆盖暂选、确认、取消／关闭／遮罩／系统返回／下滑、重复回调保护、上下限、无效日期、闰日、历史年月、左右滑动、范围未选齐／倒序／同日、时分滚动／任意分钟／模式切换、财务范围返回契约。
- 覆盖 320×640／400×852、1／2 倍字体、240 像素模拟键盘 inset，确认按钮可见，无布局异常；真实收费入口确认后重开和患者牙位改日期均通过。
- 静态检查与修改前基线一致：无 error，既有 2 warning、20 info，无本轮新增诊断。临时截图测试已清理。
- UTF-8／LF、差异空白及本轮文档链接检查通过。

## 扩展回归的限制

另执行 `test/features/ai_assistant/patient_edit_test.dart`：14 项通过、2 项失败。失败分别是「部分成功后移除最后未录入患者仍可撤销，已保存患者不重复，未保存收费可编辑」和「新患者病历号按 max+1 预分配，同草稿依次递增，录入沿用」；两者在控制器保存后的患者条数断言中失败，期望两位、实际一位，未进入本轮日期时间 UI。此轮未修改对应控制器与业务保存逻辑，也未为消除失败改动数据规则；不宣称全套 AI 回归通过。

## 视觉与真机边界

已在相同 `393×852`、密度 `1` 下实际渲染并查看 [日期](../prototypes/android_datetime_picker/flutter-date.png) 、[时分](../prototypes/android_datetime_picker/flutter-time.png) 、[范围](../prototypes/android_datetime_picker/flutter-range.png) 和 [手填](../prototypes/android_datetime_picker/flutter-date-input.png) 。加载真实中文及 Material 字体，对照确认的 HTML 修正遮罩、按钮形状与滚轮间距。截图中弹层是真实公共组件，背后为虚构资料的隔离示例，不能作为完整业务页面截图。

真机系统键盘动画、导航安全区、返回手势、横屏及实际业务数据仍待设备验收；当前测试中的键盘是 inset 模拟，没有启动 Android 应用。
