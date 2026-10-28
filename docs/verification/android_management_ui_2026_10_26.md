# Android 患者详情与用户管理 UI 实施

日期：2026-10-26。

## 范围

按已确认的 [HTML 设计](../prototypes/android_management_redesign/README.md) 落地 Android；Windows 仅作设计参考。本次修改页面与现有入口，不修改后端、数据库结构、角色协议或真实业务数据。未执行 Git 提交、运行应用或构建 APK。

## 实施内容

- 患者详情：白色标题栏、青绿色身份摘要、医生／初诊日期、联系方式与收费卡片；保留四象限蓝色十字及治疗下划线。图片、病历外围卡片统一外观，保留原有导入、查看及编辑行为。
- 收费入口：仅成功查询的收费明细合计为 `0` 时打开实际添加表单；即使已有零金额主单也可添加。传递患者实际 ID，并锁定患者选择；已有财务入口仍允许选择患者。非零继续打开最新收费主单详情。返回后重新读取合计。
- 收费异常：加载中禁用入口并显示状态，失败显示重试，不伪造 `0`；点击入口重新读取，拦截重复导航，保留现有财务创建权限检查。
- 用户管理：列表支持姓名／用户名／邮箱搜索及角色组合筛选；查看页展示身份与账号资料；添加和编辑改为整页表单，底部固定取消／保存。保留头像压缩、唯一性校验、医生姓名必填及原有 CRUD 接口。
- 角色：仅保留 Android 原有管理员、医生、普通用户，不添加权限分配。编辑时保留创建日期与原模块配置字段，密码留空继续沿用原密码。
- 截图反馈修正：收费操作靠右，电话紧跟标签并带拨号图标；编辑按钮为圆角方形描边，收费框补齐浅青色边框。日期和医生标签适配大字体换行，不更换十字牙位图。

## 主要文件

- `android_app/lib/screens/patient_detail_screen.dart`
- `android_app/lib/features/patients/widgets/patient_detail_info_card.dart`
- `android_app/lib/features/patients/widgets/patient_dental_condition_display.dart`
- `android_app/lib/features/patients/widgets/patient_images_card.dart`
- `android_app/lib/features/patients/widgets/patient_medical_records_section.dart`
- `android_app/lib/features/financial/widgets/financial_record_dialog.dart`
- `android_app/lib/screens/users_screen.dart`
- `android_app/lib/screens/user_detail_screen.dart`
- `android_app/lib/features/users/widgets/user_dialog.dart`
- `android_app/lib/features/users/widgets/user_ui.dart`
- `android_app/lib/widgets/management_ui.dart`
- `android_app/lib/theme/app_theme.dart`

`PatientBasicInfoCard` 仍保留给 AI 查询卡片使用，本次未将详情页的收费导航与加载状态带入 AI 查询结果。

## 验证

- 45 项永久回归通过：新增用户管理、患者收费及对齐验证，并回归患者图片、患者加载和两处患者选择弹窗。
- 收费回归使用真实页面和表单、隔离 Provider，验证负数离线患者 ID 与病历号的区分、已有零金额主单、读失败、重试、非零详情、创建权限、等待期间重复点击及保存后金额更新。
- 用户回归覆盖组合筛选、普通用户角色展示、完整页面打开、取消不提交、密码留空编辑、原日期／模块配置保留、防重复保存、必填与密码确认校验及三种角色提交。
- 用户四页与患者详情在 320／400 宽、1／2 倍字体下通过布局检查；用户表单另覆盖键盘遮挡状态。
- 2 项临时渲染测试通过，生成六张 Flutter 截图并实际打开核对；临时测试文件已清理，仅保留页面预览。
- 全项目 `flutter analyze` 无 error；保留既有 2 项 warning、20 项 info，本次交付文件没有新增诊断。
- 交付文本 UTF-8／LF／尾部空白及 Git 差异检查通过。

相关永久测试：

- `android_app/test/features/users/user_management_ui_test.dart`
- `android_app/test/features/patients/patient_detail_charge_test.dart`
- `android_app/test/features/patients/patient_images_ui_test.dart`
- `android_app/test/features/patients/patient_loading_test.dart`
- `android_app/test/features/patients/patient_picker_dialog_test.dart`

## 实机待验收

已收到主人实施后的患者详情截图并修正对齐。最新修正仍需实机重新进入页面核对，尤其是外层离线横幅、系统字体、软键盘及实际数据。

1. 返回患者列表后重新打开详情，核对电话、收费操作和编辑按钮的位置。
2. 对成功读取为零的患者打开收费，确认患者已绑定；取消金额不变，保存后合计更新。
3. 用户管理核对列表筛选、查看、添加／编辑、头像选择和保存返回，确认没有权限分配入口。

自动测试和截图不代替完整真机验收；本轮未访问真实业务库。
