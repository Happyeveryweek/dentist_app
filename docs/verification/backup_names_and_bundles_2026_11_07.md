# 两端备份命名与分组

Windows 设置页的手动／自动备份统一沿用 Android 的本地日期命名：

- MySQL 专属副本：`replica_yyyyMMdd_HHmmss.sqlite`。
- MySQL 主库：`primary_yyyyMMdd_HHmmss.json`。
- 独立 SQLite：`standalone_yyyyMMdd_HHmmss.sqlite`。

两端每次新备份独立创建同名日期文件夹，配套文件与数据库同名。副本 Android 保留 SQLite、manifest、meta 三个文件；Windows 保留自身格式需要的文件：主库／副本两文件，独立库一个完整快照，不新增无用途的配套文件。

同秒冲突检查文件、配套文件和文件夹，追加序号。Windows 两个目标目录共用同一名称和同一份快照，校验后整组发布；复制失败只清理本次临时目录，不发布半份备份。内部批次及主库／设备身份仍保留，恢复不依赖日期文件名。

Android 默认内部目录及系统授权目录均支持分组。列表、哈希校验、还原、删除和保留份数清理同时兼容旧平铺日期备份及新分组，不搬动旧文件；授权目录通过 URI 操作，核对写入后的名称和哈希，不因失败切换目录。原有随机名称识别边界保持，见 [备份位置说明](../android_local_backup_locations.md) 。

## MySQL 工作副本

新建 MySQL 副本采用：

```text
mysql_cache/
  mysql_dental_clinic__<完整主库身份>/
    mysql_dental_clinic_replica.sqlite
```

数据库名清除路径非法字符并限制长度，固定前缀避开 Windows 设备保留名；完整主库身份负责同名数据库隔离，打开时仍校验数据库内部身份。已有旧 UUID 目录原位使用，不移动、删除、复制或重建；数据库名变化后仍按身份找到已存在的新式目录。同一身份存在多个候选副本时拒绝猜测。

两端启动、副本设备身份读取和未绑定会话的切库保护共用此定位；Windows 备份对象详情亦使用同一入口。普通启动／重新下载不迁名。后续按主人确认增加 [初始化本机副本](../mysql_replica_initialization.md) ：仅在明确确认丢弃本机修改、从 MySQL 重建成功后切换到新命名并清理原文件；不自动迁移其他旧副本。

## 验证与边界

- 两端 `replica_file_names_test.dart` 各 8 项：新旧定位、同名隔离、重名拒绝、非法名称、日期和配套文件防覆盖。
- Windows `backup_bundle_test.dart` 4 项：双目录完整组、旧平铺保留、同秒文件夹序号、拒绝覆盖和失败清理。
- Android 真实 SQLite／文件与模拟系统目录协议验证分组、旧平铺列表和还原、保留份数、授权失效、篡改及 manifest 缺失；含完整副本恢复。
- 最终相关组合 Android 61 项、Windows 51 项通过；后者含后续财务组件合并验证。两端静态检查无问题。Kotlin 目录桥使用已有编译器、Android 35 和 Flutter embedding 编译检查通过。
- 扩展检查的 Windows `sync_connection_recovery_test.dart` 两项旧断网用例失败；临时仅恢复本轮之前的路径拼接逻辑后，同两项仍失败：在线写入保护拒绝离线提交，且预期旧待回传队列的断言不成立。未放宽在线写入策略，未改这两项测试。

未运行／构建应用、接入真实主库或操作已有备份。Android 原生目录桥需完整停止后重新运行才能加载；系统 DocumentsProvider 的实际目录传输仍需设备验收。

## Android 普通文件类型误判修正

用户反馈授权目录备份显示“无法读写备份文件夹”。核对发现，本轮新增的上传文件名校验调用了 `displayName(uri)`，而该函数原本强制要求文档 MIME 为目录；因此 SQLite／JSON 普通文件刚创建就被拒绝，清理后呈现通用存储错误。这是本轮引入的类型检查错误，不能据此认为 Android 不支持授权目录。

文件名读取现在明确传入普通文件模式，根目录、备份目标目录及日期分组仍保持目录类型要求。新增 `android_app/test/backup_document_name_test.kt`：旧的强制目录规则下先复现 IOException，修正后 SQLite、JSON、目录和无效名称共 10 项 JVM 回归通过。另重新运行两份 Dart 备份测试共 18 项，通过分组传输、旧备份还原与保留份数检查。

这次修正在 Kotlin 层，必须重新编译并安装运行 Android 程序才能生效；Flutter 热重载和 Dart 热重启均不会更新原生代码。未构建、安装 APK 或触发设备真实备份；不能把 JVM 类型回归当作系统 DocumentsProvider 已实机验收。

后续用户已在模拟器备份成功，ADB 只读确认内部共享存储中的 SQLite、manifest、meta 和媒体索引实际存在；“文件管理器空白”来自打开了不同的 SDCARD 卷。已补充完整位置显示，见 [备份位置核对](../android_local_backup_locations.md) 。读取核对未改设备数据或文件，原生还原及其他厂商提供方仍未实机验收。
