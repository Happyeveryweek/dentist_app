# Android 统一排序与 B 藕紫实施验证

日期：2026-10-27。按主人确认的排序设计与 B 藕紫方案实施。

## 实施范围

- 患者、财务、预约共用 `android_app/lib/widgets/management_sort_sheet.dart`，使用白色圆角底部面板、模块色图标、排序说明和当前方向标签。
- 点击当前字段切换升降序；切换字段默认降序；选择后立即应用并返回。关闭、遮罩及返回键不改变排序。关闭动画期间忽略旧回调，避免重复返回下层页面。
- 保留患者的修改时间／年龄／病历号、财务的更新时间／已收／欠费、预约的时间／状态／姓名字段和现有比较器。仅财务入口改为接收共用组件返回的明确方向。
- 财务与底部业务菜单使用 B 藕紫 `#876C7F`，浅色面 `#F4EDF1`、边框 `#E1D3DC`、渐变末色 `#AC98A5`，集中于 `AppTheme`。金额状态与支付渠道分类色保留。
- HTML 排序稿同步 B 配色；三套紫色对比页保留。采购选择材料尚未实施。

## 验证结果

- 本次续跑 41 项相关回归全部通过，其中排序 24 项。覆盖三个模块同字段往返、重开保留、换字段默认降序、关闭不应用、关闭期间防重复、320／400 宽、1／2 倍字体及键盘状态；同时覆盖业务标签、患者加载与详情收费。
- 命令：在 `android_app/` 执行 `cmd.exe /c flutter test --no-pub test/widgets/management_sort_sheet_test.dart test/widgets/business_management_tabs_test.dart test/features/patients/patient_loading_test.dart test/features/patients/patient_detail_charge_test.dart`。
- 最终全项目 `flutter analyze` 无 error，保留既有 2 warning、20 info，无新增诊断。
- 实际 Flutter 渲染验证通过，核对三个排序面板及 B 色财务列表、详情、表单、选人和统计；截图使用隔离 Provider、虚构数据、真实中文与图标字体。本次续跑财务渲染测试通过，预加载支付渠道图片后更新截图，临时渲染脚本已清理。
- HTML 同步 B 配色后 43 项浏览器检查通过；紫色对比页另有 18 项浏览器检查通过。
- 本次交付文本为 UTF-8／LF。本次涉及路径的差异与文档链接检查通过；全工作区检查另发现已有 `patient_data_source.dart:213` 尾部空白、`ROADMAP.md` 中两个旧 Windows 审计文档断链，未扩大本次范围处理。

预览见 [三模块排序](../prototypes/android_selection_sort_redesign/README.md) 和 [财务页面](../prototypes/android_management_redesign/README.md) 。

未运行应用、构建 APK、修改后端／数据库结构／真实业务数据或执行 Git 提交。真实 Android 的系统安全区、系统字体、实际列表排序与返回手势待真机验收。
