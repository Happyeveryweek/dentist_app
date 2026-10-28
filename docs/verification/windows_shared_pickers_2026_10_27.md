# Windows 患者选择与公共日期时间实施验证

日期：2026-10-27。主人先确认患者选择设计，随后确认公共日期、时分和日期范围设计，均已按确认范围实施。

## 患者选择

`widgets/patient_selection_dialog.dart` 仍由预约和财务共用。白色标题、用途说明、搜索、姓名／性别／年龄、病历号、电话及最近就诊分列；男女头像为统一语义色，其他视觉跟随当前 Windows 主题。

两处入口增加用途文案和已选 ID；查询、财务患者数据源归属、预约牙位带入和返回患者对象的路径保留。点击患者行立即带入，取消不覆盖，重开按真实 ID 高亮，支持离线负 ID、同名患者、方向键／Enter／Esc／清空和窄窗口／大字体。使用懒构建列表，2000 位示例患者不一次构建全部行。

## 公共日期与时间

- `widgets/desktop_picker.dart` 共用定位、透明关闭层、焦点恢复、Tab 循环、固定标题／操作区、主题样式和日历。
- 触发控件的 Builder 通过 `DesktopPicker.at` 在当前异步回调作用域传入真实锚点，不保存全局“上次点击位置”，不改变既有业务回调接口。
- 坐标转换到 Navigator overlay，包含外层离线横幅时仍与字段对齐；默认下方、下方不足时上翻，范围入口右对齐，窗口缩放后重新定位。8px 间隔、16px 边界；小窗口收窄并滚动中间内容。
- 日期入口改为 `ModernDatePickerDialog.show`，保留各调用处的初值和日期上下限；手填严格校验真实日期并保留四种日期格式，今天按钮受相同范围限制。点击日期直接返回。
- 时间仍共用 `ModernTimePickerDialog.show`，使用原 24 小时与四个分钟选项，已有非整刻初值可原样保留；确认后通过原状态更新逻辑带入。
- 范围仍共用 `ReusableDateRangePicker.show`，集成起止输入、相邻月份和原有六类预设；暂选不应用，顺序校验、应用返回和取消保持独立，取消无嵌套日历。
- 接入患者首诊／牙位日期／关联预约、预约日期与时分、财务主表单和明细编辑、采购日期、病历日期，以及患者／预约／财务列表和患者／财务／采购统计范围入口。没有修改 SQL、数据库、同步协议或真实业务数据。

## 自动化与截图

- 综合 60 项通过：患者选择 24、公共日期时间 19、预约牙位带入 9、启动 6、临时实际渲染 2。
- 最后收紧范围面板高度后，19 项公共组件及 1 项实际渲染再次通过。
- 日期时间覆盖字段对齐、56px 横幅坐标、向上避让、范围右对齐、窗口缩放、Tab 循环、日期端点与真实日历、手填格式／无效值、时间暂选与刻度、范围暂选与顺序校验、取消／遮罩／Esc、实际首诊／病历入口、400px 小窗口与 1／2 倍字体。
- 实际 Flutter 渲染加载真实中文和图标字体，使用虚构示例，已核对患者选择三态与日期／上翻／时分／范围截图。临时渲染测试在交付前清理。
- HTML 日期稿 53 项浏览器交互、校验及六组窗口下四场景的边界检查通过，无脚本异常。
- 最终全项目 `flutter analyze --no-pub` 无 error／warning，只有设置配置服务两项与原 `main.dart` 一项既有 info；本次无新增诊断。
- 本次 23 个 Dart 交付文件及相关文档为 UTF-8／LF，空白、最新文档链接和指定范围差异检查通过；既有无关改动保留。

验证命令在 `windows_app/` 执行：

```text
cmd.exe /c flutter test --no-pub test/widgets/desktop_picker_test.dart test/widgets/patient_selection_dialog_test.dart test/features/appointments/services/latest_patient_teeth_test.dart test/widgets/app_startup_test.dart
cmd.exe /c flutter analyze --no-pub
```

图稿与实施： [患者选择](../prototypes/windows_patient_picker/README.md) 、[公共日期时间](../prototypes/windows_datetime_picker/README.md) 。

未运行 Windows 应用或构建，未调用真实数据库或提交 Git。实际 DPI、系统输入法、窗口边缘、多屏及真实记录下的最终交互待真机验收。
