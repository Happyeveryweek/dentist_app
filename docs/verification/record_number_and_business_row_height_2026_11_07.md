# Windows 病历编号只读与 Android 业务搜索栏等高

日期：2026-11-07。Android 等高方案经主人明确确认后实施。

## Windows 病历编号

现象：患者详情中新建病历的系统编号仍可删改。代码核对及新建／编辑两项失败测试均确认，编号输入框原来仅跟随编辑权限启用，没有只读约束。

修改 `windows_app/lib/features/medical_records/widgets/medical_record_form_dialog.dart`：私有输入构建方法增加默认关闭的 `readOnly` 参数，仅编号启用；标签显示“病历编号（自动生成）”。其他主诉、现病史、医嘱及日期等字段维持原权限和行为。

新建仍使用原来的编号生成规则；编辑沿用已有编号，包括不符合新编号格式的历史编号。没有修改编号算法、保存入口、数据库结构或历史数据。使用只读而非禁用输入框，保留文本选择与复制。

验证文件：`windows_app/test/features/medical_records/medical_record_form_preservation_test.dart`。

- 修复前新增两项只读检查均失败，修复后新建、编辑的编号均不可通过全选／Backspace 删除，剪切和粘贴动作禁用，主诉仍可输入。
- 既有两项医嘱保存回归增加原编号保留断言，同时保留日期、创建医生、主治医生、创建时间等历史字段检查。
- 最终 4 项全部通过。编辑表单有既有 500 ms 模板初始化任务，测试等待初始化并滚动编号到可点击位置后执行操作，不修改该初始化逻辑。隔离空模板场景仍输出既有模板加载日志，不计为真实模板数据验收。

## Android 搜索、统计与排序控件

现象：财务、采购、材料的统计按钮高度由图标／字号／内边距单独决定，与同行搜索框不一致。三个实际模块、两种屏宽、三种字体缩放的 18 组几何测试在修复前全部失败，确认是控件边缘不齐。

新增 `android_app/lib/widgets/equal_height_search_row.dart`，通过 `IntrinsicHeight` 与横轴拉伸，让同行控件使用最高内容的高度；不增加固定高度常量，字体放大时整行同步调整。用于：

- `features/financial/widgets/financial_search_bar.dart`：搜索框、统计按钮、右侧排序按钮。
- `features/purchases/widgets/purchase_search_bar.dart`：搜索框与统计按钮。
- `features/materials/screens/materials_screen.dart`：搜索框与统计按钮。

各模块现有颜色、8 px 小圆角、回调及搜索／统计业务保持不变。该布局仅用于三个有限子控件的搜索栏，没有用于列表每一行。

## 后续：Windows 日期与编号对齐

主人反馈两个标签和外框不齐。原日期字段自行绘制标签与固定 40 px 容器，编号使用公共标签外壳和紧凑文本输入，两者字号行高、间距及高度规则不同。

`medical_record_form_date_field.dart` 已复用 `ThemedDialogLabeledField`，内部使用同字号／行高／内边距的只读文本字段，点击仍打开原公共日期选择器。尾部日历图标不再强制撑高输入框；标签、边框与编号共用同一套尺寸规则，保留日期范围、禁用状态、编号只读及自动生成标签。

新增实际病历表单的 1／1.5／2 倍中文字体标签和上下边框坐标断言，修复前三项均失败，修复后通过；与只读／历史保存及桌面日期选择器组合共 26 项全部通过，静态检查无问题。未运行／构建业务应用或修改真实病历数据。

新增 `android_app/test/widgets/business_search_row_height_test.dart`，使用真实中文字体，在 320／412 逻辑像素屏宽、1／1.5／2 倍字体下，断言统计按钮与搜索框上下边缘一致，财务排序外框也一致；校验财务／采购统计点击回调仍执行。最终 18 项全部通过，业务标签点击／滑动两项回归也通过，共 20 项。

## 验证及边界

- 本轮修改的 Dart 文件已格式化，两端最终静态检查无问题；差异、UTF-8／LF 检查完成。
- Windows 4 项、Android 20 项通过，均为隔离测试，未运行／构建业务应用，未修改真实数据或数据库结构。
- Windows 实际输入法／复制交互与 Android 真机显示待使用确认；Android 几何检查覆盖默认及大字体，未将它等同于完整页面原生截图验收。

对应子项目内运行：

```text
flutter test --no-pub test/features/medical_records/medical_record_form_preservation_test.dart
flutter test --no-pub test/widgets/business_search_row_height_test.dart test/widgets/business_management_tabs_test.dart
```
