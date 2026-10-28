# Windows 预约／财务患者选择设计稿

[打开 HTML 设计稿](index.html) ，浏览器直接打开即可，不需要安装依赖或启动服务。顶部切换“添加预约／添加财务”，两处使用同一套患者选择弹窗。

## 设计

- 保留 Windows 居中弹窗形式，将旧的大色块标题改成白色标题、小面积主题图标和用途说明。
- 桌面弹窗宽 780、高 670，随窗口限制高度，患者列表内部滚动，搜索与关闭／取消始终可见。
- 姓名及性别／年龄集中在首列，配男女分色头像；病历号、联系电话、最近就诊分列对齐。同名患者可依病历号和电话区分。
- 保留姓名、拼音、首字母、病历号及电话搜索，支持清空和无结果状态。
- 点击患者行直接带入，不增加二次确认。支持上下键定位、Enter 选择和 Escape 关闭；取消保持原选择，重开显示选中态。
- HTML 采用当前 Windows 紫粉灰主题的 `#9A78A8` 方向；实际组件读取 `context.tokens`，随主题切换，不把示例紫色硬编码到业务组件。

## 预览

- [添加预约场景](preview-appointment.png)
- [添加财务场景](preview-finance.png)
- [搜索与同名患者](preview-search.png)
- [重开后的已选状态](preview-selected.png)

已按主人确认的设计实施：`windows_app/lib/widgets/patient_selection_dialog.dart` 由 `appointment_form_dialog.dart` 和 `financial_form_dialog.dart` 共用。两处传入用途文案和当前患者 ID，保留原查询、预约牙位带入及财务数据源归属。16 位预览患者均为虚构示例，不访问业务数据。

浏览器交互与布局验证见 [设计核对](design-qa.md) 。实际 Flutter 预览：

- [预约选择患者](flutter-appointment.png)
- [财务选择患者](flutter-finance.png)
- [已有选择](flutter-selected.png)

24 项患者选择永久测试及实际渲染验证通过，详见 [本轮实施验证](../../verification/windows_shared_pickers_2026_10_27.md) 。未运行／构建应用，真机效果待验收。
