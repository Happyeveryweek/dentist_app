# Android 模块主题与离线 UI 验证

日期：2026-10-26。

## 已实施范围

- 患者：列表入口、添加／编辑、详情、日期与牙位编辑的交互控件统一青绿色 `AppTheme.pagePatient`。底部患者菜单原本已引用该 token，本次将添加按钮、筛选及其它患者控件归到同一入口；保留性别头像和蓝色十字牙位线的表达。
- 财务：业务中的财务标签、列表筛选／统计／添加、详情、表单、选人及统计图表主色统一引用 `AppTheme.financeAccent`。取消按钮使用中性色；保留应收、已收、欠费与支付渠道的状态／分类色。采购和材料主题不随财务改变。
- 柔和紫色：新增 A 雾紫、B 藕紫、C 灰蓝紫的 HTML 对比后，主人已选定 B。后续已将实际财务主色与业务菜单统一为 `#876C7F`，详见 [排序与配色实施验证](android_sort_sheet_plum_2026_10_27.md) 。
- 离线横幅：去掉离线状态的黄色背景，包括系统状态栏下的安全区；保留原图标与提示文字。冲突、协议错误等真正受阻状态的提示色保持原有语义。
- 同步页：确认离线时“立即同步”禁用，使用按钮原有灰色禁用态；“刷新状态”仍可读取本机状态。刷新期间立即更新控件禁用态，防止重复操作；刷新按钮使用中性背景。

“刷新状态”保持现有读取语义，不主动上传、不新增重连探测。MySQL 恢复连接仍由现有断线重连机制处理；在线状态恢复后同步按钮重新可用。

## 设计稿边界

[采购选材与三模块排序](../prototypes/android_selection_sort_redesign/index.html) 及 [财务柔和紫色对比](../prototypes/android_selection_sort_redesign/finance-palette.html) 保留为本地 HTML。后续按主人确认已将三模块统一排序和 B 藕紫落到 Flutter，采用“点击应用，再次点击同一项反向”，没有额外方向开关；采购选择材料仍为设计稿。

## 验证结果

- 患者表单、牙位、加载、详情收费、图片及日期选择：49 项永久回归与 1 项临时渲染验证通过。
- 财务相关：26 项永久回归通过，覆盖业务标签、默认日期选择、预约／财务患者选择、患者详情收费及支付方式；财务四页实际渲染验证通过，核对列表 FAB、财务标签和搜索继承的主题一致。截图测试已恢复调试状态并清理。
- 同步维护：7 项永久回归通过，包含离线禁用同步、刷新只读、恢复在线启用，以及既有下载确认、冲突、恢复中保护。
- HTML 选材／排序：43 项浏览器交互、字体及窄屏布局检查通过。
- HTML 紫色方案：18 项浏览器交互、布局及截图可见性检查通过；主色配白字对比度为 A `5.23:1`、B `4.69:1`、C `4.70:1`。
- 全项目 `flutter analyze` 无 error，保留既有 2 项 warning、20 项 info；最后的财务组件目录 `dart analyze` 为 `No issues found`。
- 交付文件 UTF-8／LF、空白、链接及差异检查通过。

测试使用隔离 Provider、测试数据库替身与内存示例，不访问真实业务数据。未修改后端、数据库结构、环境配置或同步协议，未构建 APK、运行应用或执行 Git 提交。

## 相关文件

主题入口：`android_app/lib/theme/app_theme.dart`、`features/financial/widgets/finance_ui_style.dart`。患者与财务页面使用局部主题，公共日期、选人组件按入口传色，其他模块保持原配色。

离线 UI：`android_app/lib/services/data_sync/sync_status_banner.dart`、`sync_maintenance_page.dart`，回归位于 `android_app/test/services/data_sync/sync_maintenance_page_test.dart`。

[患者／财务实际 Flutter 预览](../prototypes/android_management_redesign/README.md) 。最新版本仍需真机核对系统字体、外层横幅、键盘以及实际数据下的显示。
