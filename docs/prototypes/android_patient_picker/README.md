# Android 患者选择弹窗

预约与财务两个入口共用 `PatientPickerDialog`。截图由真实 Flutter 组件和虚构示例患者通过 Widget 测试生成，背景为演示容器，不代表运行了完整应用。

- [预约选择患者](flutter-appointment.png)
- [财务选择患者](flutter-financial.png)

## 已实现

- 白色圆角弹窗、浅色搜索框、紧凑的患者行；展示姓名、病历号、性别／年龄和最近就诊日期。
- 女性姓名缩写及头像底色为红色系，男性保持蓝色；当前已选患者使用浅蓝底与勾选标记。
- 搜索可一键清空，点击患者立即返回选择；保留预约分页／搜索与财务姓名／ID／拼音筛选。
- 初次打开不自动弹键盘；键盘或大字体下精简说明和底部提示，为可滚动列表保留空间。
- 加载、搜索无结果、读取失败和重试共用同一套展示；关闭时不继续更新已销毁组件。

## 验证

15 项永久回归测试通过，覆盖 320／400 宽、1／2 倍字体、键盘关闭／打开、拼音搜索、清空、离线负 ID 患者选择、财务数据只加载一次、加载失败重试和加载期间关闭。另有 1 项临时渲染测试通过并生成上述截图，临时测试已清理。

```text
cmd.exe /c flutter test --no-pub test/features/patients/patient_picker_dialog_test.dart test/features/patients/patient_loading_test.dart
```

静态检查本次修改无新增问题；全项目保留既有 warning／info。未运行应用、构建 APK 或修改真实业务数据，真机键盘动画与触摸效果待验收。
