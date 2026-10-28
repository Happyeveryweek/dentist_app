# Windows MySQL 异常时启动白屏定位

状态：已按主人确认方案修复启动显示，相关回归通过；真实网络环境下的窗口显示待验收。

## 证据

主人截图显示窗口已有系统标题栏，但内容为整片白色，稍后能够进入业务界面。

核对修复前 `windows_app/lib/main.dart` 的顺序：

1. Windows `waitUntilReadyToShow` 回调调用 `windowManager.show()`，此时尚未 `runApp`。
2. 随后初始化日期、数据库工厂并 `await SyncSessionFactory.attachFromConfigDirectory(...)`。
3. `sync_session_factory.dart` 的 `openProfile` 先 `await store.reconnect()`；连接失败后才核对并打开专属 SQLite 副本，恢复本地快照状态。
4. 上述等待完成后，`main` 才 `runApp(const DentistApp())`。因此等待 MySQL 连接时已经出现窗口，但没有 Flutter 首屏可绘制。

这是应用启动顺序的问题，不是 2000 多条患者数据或患者选择弹窗的列表渲染问题。现有代码能够使用完整副本离线进入，但这一判断发生在首屏之前。

本次为截图与代码链定位；未运行 Windows 应用、连接真实 MySQL 或测量用户机器的实际等待秒数。

## 已实施

- 新增 `windows_app/lib/widgets/app_startup.dart`。主实例检测完成后立即 `runApp(AppStartup(...))`，首帧绘制后再执行原有初始化。显示准备本地文件、诊疗模板、应用窗口、日期与资源、连接数据源并检查副本等实际阶段，没有虚构进度百分比。
- 初始化函数返回原 `DentistApp` 或 `ErrorApp`，由启动容器切换显示。异常显示可读提示；卸载后的阶段或完成回调不更新界面。
- 保留既有单实例检测、数据源选择、专属副本身份、完整快照和诊断门禁；不因超时自动切换到其他 SQLite，不改变业务同步协议。
- 本次解决首屏等待，不改变主库连接超时、后台重连或缓存发布策略；连接所需时间仍取决于原有流程。

## 验证

- 新增 6 项启动 Widget 回归：初始化回调开始前首屏已存在、Future 等待 20 秒仍可见、阶段更新、成功／诊断／错误结果展示、未捕获异常结束加载、卸载后的延迟回调、小窗口与两倍字体。
- 与既有数据源门禁和患者选择回归合计 10 项通过；最后补首屏断言后，6 项启动及 1 项实际渲染验证再次通过。
- 全项目 `flutter analyze --no-pub` 无 error／warning，保留 3 项既有 info，本次无新增诊断。
- 首次测试因 GitHub 官方 SQLite DLL 下载超时未执行；按依赖官方 hook 的代理支持，用当前代理环境重试后通过。未修改依赖版本、系统代理或项目依赖配置。
- 已生成并查看 [实际 Flutter 启动等待页](windows-startup-preview.png) ，截图为加载中文与图标字体的隔离 Widget 渲染，不是 Windows 应用真机运行。临时渲染测试已清理。

命令在 `windows_app/` 执行：

```text
cmd.exe /c flutter test --no-pub test/widgets/app_startup_test.dart test/services/data_sync/startup_source_gate_test.dart test/widgets/patient_selection_dialog_test.dart
cmd.exe /c flutter analyze --no-pub
```

未运行／构建 Windows 应用或改写真实数据。需在主库不可达时重新启动确认原生窗口显示、实际阶段及离线／诊断入口；本次没有声称缩短主库连接等待时间。
