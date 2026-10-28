# Android 采购选择材料实施验证

日期：2026-10-27。

## 实施

主人指出实际采购添加项目仍使用旧的绿色居中材料弹窗。检查确认旧布局仍位于 `purchase_item_dialog.dart` 的私有搜索对话框，没有接入已确认 HTML 设计。

现新增 `purchase_material_picker.dart`，替换实际入口并清理旧的私有弹窗代码；颜色集中于 `PurchaseUiStyle`。

- 白色圆角底部面板、绿色小图标、浅色搜索框、材料数量说明。
- 材料名称与类型、编码与规格、单价与单位、库存分层显示，整行单选，高亮保留在弹层内。
- 固定底部取消／确认区。确认后沿用原有项目带入逻辑，保留材料 ID，包括离线负 ID；默认价格为零也可选择。
- 取消／关闭／遮罩／返回不覆盖原项目，重开恢复已选材料。确认读取最新暂选，关闭过程中重复回调不会误弹出下层页面。
- 保留 `MaterialProvider.ensureReady`、`getAllMaterials`、`searchMaterials` 与搜索异常时的本地回退。最新输入接收结果，过期查询或销毁后返回不更新页面。
- 打开不自动弹出键盘；搜索可清空，无结果可恢复；初始化或加载失败有提示及重试。列表滚动时收起键盘，键盘下压缩辅助说明以保留可操作空间。

## 验证

命令在 `android_app/` 执行：

```text
cmd.exe /c flutter test --no-pub test/features/purchases/purchase_material_picker_test.dart test/purchase_picker_ui_preview_temp_test.dart test/features/purchases/purchase_amount_formatter_test.dart
cmd.exe /c flutter analyze --no-pub
```

- 17 项通过：15 项材料选择永久测试、1 项既有金额格式化回归、1 项临时实际渲染验证。覆盖实际采购项目入口、零价格／负 ID、数量保留、单选、四种取消路径、搜索、乱序返回、重试、销毁与关闭期间回调、320／400 宽及 1／2 倍字体与键盘。
- 两倍字体的材料行可能高于键盘下可视区域，测试按行与列表的可见交集点击，并确认真实已选摘要；没有用忽略命中警告代替验证。
- 全项目静态检查无 error，保留已有 2 warning、20 info，无本次新增诊断。
- 已核对 [默认状态](../prototypes/android_selection_sort_redesign/flutter-material.png) 与 [已选状态](../prototypes/android_selection_sort_redesign/flutter-material-selected.png) ，见根 [视觉核对](../../design-qa.md) 。截图加载真实中文／图标字体，使用虚构材料数据。临时测试已清理。

未改后端、数据库结构或真实业务数据，未运行应用、构建 APK 或提交 Git。系统安全区、输入法和实际数据下的真机效果仍待验收。
