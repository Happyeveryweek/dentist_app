# 本轮 UI 交付视觉核对

final result: passed

## Android 采购选材

来源：主人确认的采购选材截图及未标注的 [HTML 预览](docs/prototypes/android_selection_sort_redesign/preview-material.png) 。实现：[Flutter 默认状态](docs/prototypes/android_selection_sort_redesign/flutter-material.png) 、[已选状态](docs/prototypes/android_selection_sort_redesign/flutter-material-selected.png) 。

来源与实现内容视口均为 `393 × 852`、密度 `1`，已在同次图片查看输入中并列打开。核对应用拥有的选择面板；HTML 背后的采购示例与 Flutter 隔离渲染背景不同，不作为面板设计偏差。

- 字体：真实 NotoSansSC 与 Material 图标字体，标题 17、材料名称 13、辅助文字 9～10，保留设计层级。
- 布局：白色圆角底部面板、标题与搜索、卡片列表、固定操作区一致。首轮面板因系统拖动条比 HTML 多占空间而偏高，已改为按实际布局约束计算高度，重新渲染核对；顶部位置约 97，与设计约 102 接近。保留 Flutter 原生拖动条，标题相对面板顶部存在原生控件间距差异。
- 色彩：采购绿 `#16A34A`，未选为白底，已选浅绿及绿色单选；按钮禁用态为中性灰。视觉颜色集中在 `PurchaseUiStyle`。
- 资源：使用真实 Material 库存、搜索、关闭及单选图标，无照片或自定义插画需求。
- 文案：名称、类型、编码、规格、价格／单位、库存与设计一致，示例实际数值由材料数据决定。确认后才带入，取消保持原内容。
- 全视图及卡片、选中态、固定底栏已逐项核对；无阻塞交付的 P0／P1／P2 差异。原生拖动条／单选图标笔画差异为 P3，沿用平台控件。
- 15 项永久交互与布局测试通过，实际渲染验证通过；真机系统安全区和输入法显示仍待验收。

## Windows 患者选择实施

主人已确认 HTML 并完成实际公共组件实施。[HTML 面板](docs/prototypes/windows_patient_picker/reference-dialog.png) 和 [Flutter 预约面板](docs/prototypes/windows_patient_picker/flutter-appointment.png) 均为 `780 × 670`、密度 `1`，已在同次查看输入中对比；另核对 [财务](docs/prototypes/windows_patient_picker/flutter-finance.png) 与 [已选状态](docs/prototypes/windows_patient_picker/flutter-selected.png) 。白色标题、桌面资料分列、性别头像及搜索／选择状态符合确认稿。

41 项 HTML 浏览器检查、24 项患者选择永久测试与实际渲染通过。已修正表头字体继承和底栏按钮高度；字体、间距、颜色、资源、文案及边界核对见 [设计核对](docs/prototypes/windows_patient_picker/design-qa.md) 。原有数据读取和实际对象返回路径保留，最新 UI 待真机验收。

## Windows 公共日期时间实施

依据已确认的 [HTML 设计](docs/prototypes/windows_datetime_picker/README.md) ，在同次查看输入中对比了日期、时分和范围的 HTML 截图与实际 Flutter 截图。HTML 为 `1600 × 1000`、密度 `1`；Flutter 在 `1200 × 1000`、密度 `1` 下截取真实入口及浮层。对比按相同宽度的面板内容区域进行，外层示例表单及设计标注不作为实际组件的一部分。

检查了字体与层级、锚点／间距／固定操作区、Windows 主题 token、真实图标及业务文案。修正错误提示挤出操作按钮、默认分钟选项裁切和范围浮层留白后，重新实际渲染核对；19 项公共组件回归通过。无阻塞交付的 P0／P1／P2 项，平台输入框标签／字体度量及主题描边差异保留，详见 [日期时间核对](docs/prototypes/windows_datetime_picker/design-qa.md) 。

## Windows 启动页补充

[实际启动等待页](docs/verification/windows-startup-preview.png) 为 `1000 × 650`、密度 `1` 的 Flutter Widget 渲染，已打开核对中文与图标。沿用 Windows 标准主题 token；初始化前尚未加载用户主题，完成后切换原应用主题。进度为真实等待阶段的动画，不表示连接时间缩短。6 项启动永久测试及渲染验证通过，原生窗口与真实网络场景待验收。

## Android 公共日期时间底部弹层

主人已明确选择底部方案，Android 公共组件与患者、预约、财务、采购、病历、AI 入口已接入。已在同次图片查看中对比确认 HTML 与实际 Flutter 的日期、时分、范围，并查看手填模式；应用内容均为 393×852、密度 1，真实中文／图标字体。修正遮罩深度、按钮形状与滚轮宽度后重新渲染核对，保留 Flutter 控件的字体度量和触控间距差异。实际弹层之外为隔离示例背景，不代表完整表单。详见 [组件核对](docs/prototypes/android_datetime_picker/design-qa.md) 和 [实施验证](docs/verification/android_datetime_bottom_sheets_2026_10_27.md) 。49 项永久相关回归及渲染通过，最终视觉修正后 29 项复跑通过；真机系统键盘、安全区和横屏待验收。
