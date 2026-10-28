# Android 患者详情与用户管理 UI 设计稿

直接用浏览器打开 [总入口](index.html) ，或单独打开 [患者详情](patient.html) 、[用户管理](users.html) 。页面不需要安装依赖或启动服务；已验证普通本地文件访问可以加载图标和中文字体。

本目录保留已确认的 HTML、CSS、JavaScript 设计示例。示例中的账号、患者、金额和附件均为虚构数据，交互状态只保存在当前页面内存，刷新或“重置示例”恢复。设计已落地 Android Flutter，实际页面预览和验证见下方“Flutter 实施”。

## 患者详情

- 沿用患者模块青绿色，白色标题栏与描边编辑按钮；患者身份、病历号、主治医生、初诊日期和联系方式分层展示。
- “已收费”仍在基本信息卡内。合计为 `0` 时，点击进入“添加收费”，自动带入当前患者；示例保存后返回详情并更新合计。非零合计展示“查看收费”。判断依据是成功获得的收费合计，不以是否存在财务记录代替。
- 牙齿状况保留四象限蓝色十字、数字排列方向及十字下方带横线的治疗文字。只改变外围卡片、日期、医生标记与提示信息的排版，不换成牙齿示意图。
- 保留患者图片和病历记录区域。初始图片以附件条目表达；可以选择本机图片，仅在浏览器内存中演示导入和查看。
- Flutter 已在成功读取合计为 `0` 时携带当前患者进入实际收费表单；读取失败显示重试，不能将失败当作零收费。

### 患者预览

- [两页对照](preview-patient-overview.png)
- [详情首屏](preview-patient-detail.png)
- [牙齿状况与后续内容](preview-patient-dental.png)
- [添加收费](preview-patient-charge.png)

## 用户管理

- 列表、查看、添加、编辑四个完整页面，统一白色标题区、浅色背景、圆角卡片和固定底部表单操作。
- 列表借鉴 Windows 的紧凑层级：优先展示医生姓名，同时保留用户名和邮箱；角色、医生和创建日期集中在卡片底部。提供搜索、三种角色筛选、查看、编辑与删除确认的内存演示。
- 查看页包含用户身份、账号信息、医生姓名、创建日期与角色说明。没有新增启停账号、登录日志或其他后台能力。
- 添加／编辑按头像、账号信息、角色与身份分组；角色保留 Android 已有的管理员、医生、普通用户，医生姓名仍按现有表单展示。没有权限分配入口、模块权限面板或权限勾选项。
- 编辑密码留空表示不修改；示例密码仅用于表单一致性检查，不保存在账号示例、浏览器存储或日志中。
- 头像使用姓名缩写或现有 Material 图标；可以选择本机 JPG／PNG 图片并移除，仅用于当前页面预览。

### 用户预览

- [四页对照](preview-users-overview.png)
- [列表](preview-users-list.png)
- [查看](preview-users-detail.png)
- [添加](preview-users-add.png)
- [编辑](preview-users-edit.png)

## 设计依据

- Android：`patient_detail_screen.dart`、`patient_basic_info_card.dart`、`patient_dental_condition_display.dart`、`dental_cross_view.dart`；以及 `users_screen.dart`、`user_detail_screen.dart`、`user_dialog.dart` 和现有财务／患者选择样式。
- Windows：`features/users/widgets/user_card.dart`、`user_form_dialog.dart`、`role_selector.dart` 和 `models/user_role.dart`。借鉴紧凑资料层级与分组表单；Android 的角色类型和功能范围以 Android 现状及本次用户要求为准。
- 中文字体沿用仓库 `android_app/assets/fonts/NotoSansSC-Regular.ttf`。图标复用已有 Google Material Icons Outlined 字体，许可见 [字体许可](assets/LICENSE-material-icons.txt) 。

## 验证结果

隔离 Chromium 实际渲染并完成 47 项检查：

- 两组十字图均保留四象限与治疗下划线。
- 零收费进入已绑定患者的添加页、取消不改金额、必填验证、保存返回更新、非零查看和输入转义。
- 用户列表、角色筛选、邮箱搜索、无结果、查看、编辑带入、取消不保存、必填与密码一致性、添加后统计更新、密码留空编辑、删除取消／确认。
- 头像选择／移除、患者图片导入及重置、四页离线提示。
- 六个页面在 400px 预览与 320px 窄屏均无横向溢出。
- 无页面 JavaScript 异常，无外部网络请求；另外确认不使用特殊文件访问参数时，普通本地 HTML 的中文与图标字体加载成功。

以上为 HTML 评审阶段的验证结果；HTML 截图已实际查看并核对。

## Flutter 实施

患者详情和用户管理四页已接入原有业务入口。用户添加／编辑为完整页面，保留 Android 的三种角色，不提供权限分配；患者收费使用现有财务表单，自动绑定患者实际 ID，不能把病历号当作 ID。保留图片导入、查看和病历入口。

- [患者详情](flutter-patient-detail.png)
- [绑定患者的添加收费页](flutter-patient-charge.png)
- [用户列表](flutter-users-list.png)
- [用户详情](flutter-users-detail.png)
- [添加用户](flutter-users-add.png)
- [编辑用户](flutter-users-edit.png)

这些图片来自加载中文与 Material 图标字体的 Flutter Widget 隔离渲染，使用虚构数据，不包含系统状态栏及应用外层离线横幅。患者图片保留实际分组缩略图，未将真实附件改成 HTML 的虚构条目。

已修正主人截图指出的患者详情对齐：收费操作靠右，电话紧跟标签并带拨号图标，收费框和编辑按钮使用设计中的描边。验证范围与实机待验收项见 [实施与验证记录](../../verification/android_management_ui_2026_10_26.md) 。未运行／构建应用，未修改后端、数据库结构或真实业务数据。


## 主题色统一补充

患者页面、表单、日期与牙位操作统一引用青绿色 `AppTheme.pagePatient`；底部患者菜单与添加按钮使用同一入口。财务已将原先散落的蓝色／紫色交互色收敛到统一主题入口，覆盖标签、搜索筛选、添加、详情、表单、选人及统计。主人已从 [三套紫色对比](../android_selection_sort_redesign/finance-palette.html) 中选定 B 藕紫 `#876C7F`，财务与底部业务菜单已统一应用。

补充的实际 Flutter 预览：

- [患者添加](flutter-patient-add.png) 、[编辑](flutter-patient-edit.png) 、[牙齿编辑](flutter-patient-dental-edit.png) 、[日期选择](flutter-patient-date.png)
- [财务列表](flutter-finance-list.png) 、[财务详情](flutter-finance-detail.png) 、[财务选择患者](flutter-finance-patient-picker.png) 、[财务统计](flutter-finance-statistics.png)

验证及离线提示／同步按钮改动见 [模块主题与离线 UI 记录](../../verification/android_module_theme_offline_ui_2026_10_26.md) 。
统一排序与 B 藕紫后续实施见 [排序与配色验证](../../verification/android_sort_sheet_plum_2026_10_27.md) 。
