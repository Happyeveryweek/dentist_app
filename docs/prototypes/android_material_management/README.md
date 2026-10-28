# Android 材料管理 · HTML 设计稿

直接用浏览器打开 `index.html`，默认并排展示添加、编辑、详情三页。顶部可单独切换页面、显示现有离线提示。无需安装依赖、启动 Flutter 或连接网络；中文字体复用仓库内 Android 字体，图标字体保存在本目录。

## 设计范围

主色沿用 Android 材料入口的 `#D97706`，用于主按钮、详情顶栏、图标、单位与类型选中态及参考价值；浅橙底和橙色边框呼应材料页签。保留采购页面的布局、卡片与控件风格，数量继续使用蓝色语义。

- 添加／编辑：白色标题栏、浅灰底、白色圆角卡片，按基本信息、数量与价格、补充说明分组；底部固定取消和主操作。
- 数量蓝色、默认价格橙色，常用单位用选中胶囊呈现，“更多”打开完整单位列表；参考价值为数量 × 默认价格的演示计算。
- 详情：材料橙色标题栏、材料摘要、关键数值、基本信息、描述与记录时间；右上角编辑、删除。
- 保留现有名称、编码、类型、数量、单位、默认价格、供应商和描述八个表单字段；名称必填。不增加规格、最低库存、采购明细或关联患者功能。
- 编辑使用完整页面容纳材料字段；借鉴采购项目底部表单的控件风格，不复制它的采购归属提示或写入行为。

视觉依据：用户提供的三张 Android 采购管理截图，以及 `android_app/lib/features/purchases/widgets/purchase_ui_style.dart`、`purchase_record_dialog.dart`、`purchase_item_dialog.dart`、`android_app/lib/screens/purchase_detail_screen.dart`。材料字段依据 `material_form_sheet.dart`、`material_detail_sheet.dart` 与 `material_catalog.dart`。

## 可体验的交互

名称必填、类型选择、常用／完整单位选择、数量价格联动、添加后查看详情、详情进入编辑、保存修改、取消编辑、删除确认及刷新重置。所有状态仅存在当前网页内存，不读写真实材料、数据库、设备配置或浏览器存储。

## 预览图与验证

- `preview-overview.png`：三页并排总览。
- `preview-add.png`、`preview-edit.png`、`preview-detail.png`：400 × 880 的单页截图。
- `preview-style-comparison.png`：采购参考与材料设计的风格并排对照。
- `design-qa.md`：视觉核对与交互验证记录。

已用隔离 Chromium 实际渲染，检查添加／编辑／详情、类型与单位选择、数值联动、必填校验、保存／取消／删除、输入转义、刷新重置和离线提示。检查 400px、320px 宽度，无横向溢出，浏览器无脚本异常。未修改 Flutter 业务代码，未进行 Android 真机验收。

图标来自 Google Material Icons Outlined，字体来源为 Google Fonts；许可见 `assets/LICENSE-material-icons.txt`。中文字体沿用项目内 `android_app/assets/fonts/NotoSansSC-Regular.ttf`。
