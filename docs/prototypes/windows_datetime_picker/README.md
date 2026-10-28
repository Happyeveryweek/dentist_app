# Windows 公共日期与时间选择

[打开 HTML 设计稿](index.html) ，顶部可切换首诊日期、靠底部字段、预约时分和日期范围筛选，右上角可开关位置标注。浏览器直接打开，无依赖或服务器。

主人已确认设计，Windows 公共组件及实际入口已实施。HTML 用于说明布局与定位规则，数据为虚构示例，不访问业务数据库。

## 公共组件与位置

| 场景 | 位置与交互 | HTML 预览 | 实际 Flutter |
| --- | --- | --- | --- |
| 首诊／收费／采购／病历等单日期 | 入口左下方；点击日期直接带入，支持手填、月份和年份切换 | [下方展开](preview-date-below.png) | [日期](flutter-date.png) |
| 靠近底部的日期字段 | 下方不足且上方空间更大时向上展开，仍与入口对齐 | [上方展开](preview-date-above.png) | [向上避让](flutter-date-above.png) |
| 预约时分 | 从时间输入框展开，24 小时制，选择后确认 | [预约时分](preview-time.png) | [时间](flutter-time.png) |
| 列表／统计日期范围 | 与筛选入口右边缘对齐；一个面板选择两端，应用前不改原范围 | [范围筛选](preview-range.png) | [日期范围](flutter-range.png) |

面板与入口间隔 8px，窗口边缘保留 16px；窗口缩放后重新定位，窄窗口内收窄并滚动中间内容。没有额外深色遮罩；点击外部或按 Esc 关闭当前选择器，标题和底部操作区保持可见，Tab 在浮层内循环。

8px／16px 是本项目的设计取值，不是 Microsoft 文档规定的强制像素值。正常入口传入实际控件的位置；无触发控件的程序调用采用窗口内居中兜底。

## 组件边界

- 单日期共用 `ModernDatePickerDialog.show`；具体时分共用 `ModernTimePickerDialog.show`；范围共用 `ReusableDateRangePicker.show`。
- 三者复用 `DesktopPicker` 的定位、关闭和焦点管理，以及 `DesktopCalendar` 和固定标题／操作区。
- 沿用每个入口传入的日期上下限，取消不回填。分钟仍提供 `00／15／30／45`，已有非整刻时间可以原样保留。
- 所有视觉读取 Windows 主题 token，示例紫色不会被硬编码到业务模块。标注线和右侧说明仅出现在 HTML 设计稿中。
- 实际入口覆盖患者首诊／牙位记录／关联预约、预约日期与时间、财务新增／明细编辑、采购和病历日期，以及列表与统计的日期范围。

## 依据与验证

- [Microsoft：Calendar date picker](https://learn.microsoft.com/en-us/windows/apps/develop/ui/controls/calendar-date-picker) ：用于从上下文日历选择单日期，入口展开的日历覆盖其他 UI，不挤动原布局。
- [Microsoft：Flyouts](https://learn.microsoft.com/en-us/windows/apps/design/controls/dialogs-and-flyouts/flyouts) ：浮层关联具体控件，可指定展开方向；全窗口居中是单独的 Full 放置模式。
- [Microsoft：Time picker](https://learn.microsoft.com/en-us/windows/apps/design/controls/time-picker) ：提供鼠标、键盘和触控输入单个时间值的入口。

上述官方页面已实际打开并核对。HTML 53 项交互、输入校验、位置及窗口边界检查通过，无脚本异常。Flutter 实施与相关回归见 [本轮验证记录](../../verification/windows_shared_pickers_2026_10_27.md) 。未运行／构建 Windows 应用，系统输入法、DPI 与原生窗口下效果待真机验收。
