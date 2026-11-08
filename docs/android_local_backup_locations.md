# Android 备份位置

## 使用

1. 打开设置 → 备份还原，先选择备份对象：MySQL 本地副本或独立 SQLite。
2. 在“备份位置”点击“选择文件夹”，使用 Android 系统选择器授权文件夹。
3. 当前对象的手动备份和自动备份都会使用所选位置，重启后仍保留。
4. “恢复默认”切回应用内部备份目录。

两个备份对象分别保存位置设置。应用会在所选文件夹下建立 `dentist_app_backups/replica` 或 `dentist_app_backups/standalone` 子目录；每次新备份再创建一个同名日期文件夹，应用内部目录采用同样布局。

切换位置只改变后续备份和列表的位置，不搬移或删除原备份。重新选择原文件夹，或恢复默认内部目录，即可查看原位置中的备份。切换位置会清除该对象的“上次备份”时间，使下一次自动备份检查可以在新位置创建备份。

默认内部目录可能随卸载应用一起清除。系统可能限制选择存储根目录、下载根目录或其他应用私有目录，以文件夹选择器实际允许的目录为准。

## 完整位置显示

备份位置显示完整的可读层级，如 `内部共享存储/Alarms/dentist_app_backups/replica`；外部存储标出卷 ID，长路径换行并可选择复制。旧配置即使只有末级目录名称，也会从原授权 URI 生成完整显示，原授权和备份位置继续沿用。其他文档提供方显示完整 URI，不猜测物理路径。

仅对标准外部存储提供方按已核对的 [AOSP Android 15 ExternalStorageProvider](https://android.googlesource.com/platform/frameworks/base/+/refs/heads/android15-release/packages/ExternalStorageProvider/src/com/android/externalstorage/ExternalStorageProvider.java) 的 `rootId:relativePath` 生成展示文字，读写仍使用授权 URI。此次显示修正属于 Dart 层。

## 文件命名

新备份使用本地备份时间：`replica_20261021_134619.sqlite` 或 `standalone_20261021_134619.sqlite`，格式为 `对象_yyyyMMdd_HHmmss.sqlite`。

同一秒内重复备份时追加 `_01`、`_02` 等序号，检查同名数据库及配套文件，避免覆盖。外部目录也会检查已有备份名称。配套文件共用数据库文件名，追加 `.manifest.json` 或 `.meta.json`。

```text
replica/
  replica_20261107_164500/
    replica_20261107_164500.sqlite
    replica_20261107_164500.sqlite.manifest.json
    replica_20261107_164500.sqlite.meta.json
```

既有平铺的日期备份继续列出、校验及还原，不自动搬动；删除和按份数清理只处理对应文件，分组目录为空时才删除目录，不删除用户自行放入的其他文件。独立 SQLite 使用数据库和 meta 两个文件，不需要副本 manifest。

备份列表仅识别新时间格式，不兼容旧随机名称或旧数字时间戳名称。旧文件不会自动重命名或删除。

## 完整性与失败处理

- 先在应用缓存生成并校验 SQLite 快照；本地副本同时保留 manifest。
- 写入外部目录后逐文件回读 SHA-256，元数据最后写入。写入失败不更新成功时间，清理本次临时文件，不回退到另一目录。
- 保留份数只作用于当前选定目录中当前对象的备份，不清理旧目录中的备份。
- 还原前将外部备份暂存到应用缓存，沿用原有哈希、数据库、身份、待回传任务与恢复检查；缺失 manifest 的本地副本不能还原。
- 授权失效时显示错误，重新选择文件夹或恢复默认。恢复默认不会删除外部备份。

## 验证范围

- 2026-11-07：ADB 只读核对确认模拟器的 `SDCARD` 是 `/storage/0000-0000`，其中同名目录为空；备份位于内部共享存储 `/storage/emulated/0`，SQLite、manifest、meta 及媒体索引均存在。当前选中的根目录本身已是 `replica`，固定子目录因此再嵌套一次；本轮保留原位置，仅改善显示。
- 完整路径新增 4 项回归，旧末级标签和跨卷区分两项先失败后通过；覆盖根目录、中文／空格、其他提供方及 320 px／1.5 倍字体。目录与本地备份组合 22 项通过，Android 全项目静态检查无问题。首次将界面测试插到 SQLite 测试前导致后续恢复超时，恢复数据库先、界面后的顺序后组合通过，未放宽生产检查或测试超时。

- `local_backup_service_test.dart`：原有内部备份、还原、保留份数、自动周期与恢复守卫。
- `backup_directory_test.dart`：模拟原生目录协议，使用真实文件和 SQLite 验证外部备份、还原、自动备份、旧目录保留、授权失败、写入失败、哈希篡改、manifest 缺失与本地副本完整恢复；另有 320px 界面验证。
- Kotlin 桥接使用本机已有 Android SDK、Flutter embedding 和 Kotlin 编译器独立编译检查；本轮分组改动已重新检查，不代表系统 DocumentsProvider 已实机验收。

原生通道需要停止应用后重新运行，仅热重载无法加载。人工验收：选择目录 → 手动备份 → 确认外部文件 → 完整重启后检查位置保留 → 切回默认确认旧备份仍在。还原会替换数据库，只在明确需要时通过现有确认弹窗执行。

## Android 授权依据

官方 [Storage Access Framework 文档](https://developer.android.com/training/data-storage/shared/documents-files?hl=en) 说明 `ACTION_OPEN_DOCUMENT_TREE` 的目录范围授权、`takePersistableUriPermission` 的持久授权，以及目录移动／删除后授权仍可能失效的边界。本实现使用 URI 读写，不将 URI 转为文件系统路径，不新增广泛存储权限或依赖。
