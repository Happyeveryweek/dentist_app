> 2026-10-19 更新：以下是各轮历史证据，旧“尚未接入”描述不代表当前代码。当前 1～5 项接入及限制见 [本轮交付核对](mysql_primary_sync_delivery_2026_10_19.md)；最终验证以 ROADMAP 最新结果为准。原 83 项矩阵未整体宣告通过，P8 未执行。

# 83 项验收记录

日期：2026-10-18。状态只用：通过、部分验证、未执行、失败。部分验证不能当成完整通过。未连接正式业务库；本轮已连接同 NAS 实例下独立的 `dental_clinic_test`，最新证据见文末。内存事务夹具不能代替 MySQL。

固定哈希向量：`patient.save` / operation `abcdefabcdefabcdefabcdefabcdefab` / 字段 `address=""`、`name=牙齿`、`phone=null`。两端实际哈希都是 `97b49f39b4d0a5fab4715dbaf4caf4f14cd95cbbd7d334c69fae60a00d02013b`。

## 结果

| 编号 | 结果 | 证据与缺口 |
| --- | --- | --- |
| A04 | 部分验证 | Windows 真实 SQLite 用 WAL 后 `VACUUM INTO` 能读回患者。没有旧库 WAL 文件。 |
| A12 | 通过 | 两端 `audit_regressions_test` 钉死同一个哈希。 |
| A14 | 部分验证 | Windows SQLite 读回 6 个 NULL 列。Android 没有打开 SQLite。 |
| A15 | 部分验证 | 两端编码器拒绝非法日期和非法 UTF-8，并保留字面 `%20`。没有写入两端数据库后再读回。 |
| A16 | 部分验证 | Windows 真实 MySQL DECIMAL／NULL 往返和完整缓存快照通过；修正 mysql1 的 double 转换，改为服务端文本投影。Android 实际数据库未验证。 |
| C06 | 部分验证 | `DeadlineScheduler` 验证五个周期；本次另验证会话探测失败后重新调度。两端旧健康检查/重试路径尚未全部核销，不能认定全局重连验收通过。 |
| C23 | 部分验证 | Windows 空缓存用户和患者为 0，缺失文件不创建。Android 未打开 SQLite。 |
| A06 A07 A10 A13 B26 B30 | 部分验证 | 内存主库看到幂等、拒绝异内容、事务回滚、取消竞争、收费不改总费用、分类不跨类别。不是 MySQL。 |
| D11 | 部分验证 | `restoreFromBackup` 和 `restoreFromMySQLDump` 在 TRUNCATE 前抛出“恢复被拒绝”。独立 SQLite 文件恢复测试仍通过。没有覆盖全部入口，也没有做 UUID 轮换。 |

其余编号未执行：A01 A02 A03 A05 A08 A09 A11，B01–B25 B27–B29 B31，C01–C05 C07–C22 C24，D01–D10 D12。

没有失败项。未执行不是“等授权再验证已写完的功能”，而是对应业务流程还没有接到两端日常入口。

## 患者会话里程碑

状态：部分验证。证据来自 Windows SQLite 替身主库 `patient_session_milestone_test`，不是隔离 MySQL 的行锁、可重复读快照或 BLOB 验收。

已在替身上看到：正式工厂创建、绑定、释放会话；没有 v2 文件时不改 `app_config.json`，也不激活全局新模式；协议不符时不把缓存标成已完成；在线新增后缓存读到同一正式 ID 和提交字段；回执落地时游标不动，随后增量收敛才前进；离线新增、连续编辑、删除后重开，原任务和输入还在，恢复后用原操作编号回传且不重复创建；响应丢失后按已有回执恢复；另一设备改同一行时阻塞，本地输入和远端行都留下，本机游标不前进；无权限删除被拒绝，管理员删除会核对关联成员并留下墓碑；未完成 repair 暂停发送；绑定后的患者增删改和列表、搜索、详情、统计不再调用旧数据源；负 ID 同步后，打开中的详情和表单编号改为正式 ID。

Android 已把同一工厂接进启动、登录和退出。Android 虚拟机测试不能打开 SQLite，所以上述会话场景没有在 Android 上执行。两端 analyze 无问题。Android 全量测试 73 项通过。Windows 全量在追加编号映射测试前为 214 项通过、1 项跳过；映射测试随后通过。

隔离 MySQL 入口是 `windows_app/test/services/data_sync/patient_session_mysql_integration_test.dart`。现统一使用 `DENTIST_ENABLE_ISOLATED_MYSQL=1` 显式启用，只允许 `dental_clinic_test`。不再使用包含密码的冒号拼接环境变量，也不将密码写入临时 profile 文件。

## Codex 第 1 步：连接恢复收尾

本步已实现两端 `ReconnectingPrimaryStore`，执行器继续引用同一存储对象，重连只替换经过数据库 UUID、协议/结构版本及游标下限检查的底层连接。只把传输类异常降级；身份、权限和结构错误不伪装为离线。完整缓存允许断网进入，重连失败重新调度，探测超时及会话关闭后迟到连接不发布。自动回传等待原账号认证，另一账号不自动代传。

先复现两个失败：完整缓存启动后探测不再次调用连接器；身份错误被当成离线启动。修复后新增 Windows SQLite 替身场景验证原任务重试、正式 ID 映射、登录门槛及“已确认提交但镜像断线不重复创建命令”。本步不宣称 Android 真机、真实 MySQL 或全局 Provider 切换验收通过。

- Windows `analyze --no-pub`：无问题。接手时的 `isolated_mysql_acceptance_test.dart` 一处 `const` 提示已最小修正。
- Android `analyze --no-pub`：无问题。
- Windows 相关测试 49 项通过：`reconnecting_primary_store_test`、`sync_connection_recovery_test`、`patient_session_milestone_test`、`sync_core_test`、`audit_regressions_test`、`sync_sqlite_guard_test`。
- Android 协议测试 27 项通过：`reconnecting_primary_store_test`、`sync_core_test`、`audit_regressions_test`。
- 实际命令通过已安装的 `dart.exe` 和 `flutter_tools.snapshot` 执行；本次临时 Windows 调用脚本已清理。
- 本轮未连接 `dental_clinic_test` 或正式库，未运行应用、构建安装包或执行 P8。Windows 全量测试包含未显式门控的 MySQL 初始化文件，本步仅执行上述明确不联网的测试文件，不能将 49 项写为全工程测试数量。

仍待完成：真实 MySQL 行锁、快照、断线及 BLOB 集成验证；Android 实际 SQLite 会话；患者/预约完整离线聚合、编辑基准和回执内存映射；其他业务模块、全局配置、图片模板、repair 与恢复流程。原 83 项矩阵的其余状态不因本步服务层测试自动升为通过。

## 前轮检查记录

- Windows `flutter analyze --no-pub`：无问题。全量测试在患者编号映射测试加入前为 214 项通过、1 项跳过。映射测试单独通过。
- Android `flutter analyze --no-pub`：无问题。全量测试 73 项通过。Android 没有执行 SQLite 会话测试。
- 命令经 `dart.exe` 和 `flutter_tools.snapshot` 执行，因为 `flutter.bat` 无法覆盖引擎戳记。

## Codex 本轮两步：Windows 患者预约闭环与隔离测试环境

状态：本轮范围已实现并通过自动化；桌面人工测试待用户执行。不能将本轮结果扩展为全方案或 83 项全部通过。

1. 患者新增／编辑及本次预约在同一聚合命令内执行；离线患者与预约、命令、依赖和编辑上下文在同一个 SQLite 事务中保存。预约使用独立持久临时 ID 分配器，根患者引用不能被输入覆盖。单独预约增删改可离线保存，重启后以原 operation ID 上传，前序患者／预约创建及修改依赖可解析。负 ID 子记录纳入关联删除。
2. 预约的按患者、日期、今日、医生、ID、全量及两个新增入口均优先读取／写入绑定会话；患者指定数据源搜索／读取也进入会话。回执、本地行和 ID／外键映射同事务，事务成功后才更新内存映射及 UI。已确认提交后即使拉取断线，本次输入也保留在缓存，不再新造命令。
3. 患者与预约模型携带各自读取时的编辑版本；患者表单只提交实际修改的字段，未编辑的 NULL、空文本、电话原文、历史牙位 JSON、病史及费用不会按表单默认值重写。独立患者旧表单在后续刷新后仍被旧版本校验拒绝。新删除操作不复用离线临时行的零版本。
4. mysql1 0.20.0 的普通和预处理结果读取器均将 NEWDECIMAL 转为 double；已对照安装包源码，将金额及日期／时间列在 MySQL 查询时显式投影为文本，保留十进制及日期形状。复制仍经原始行 codec。备注原字段的 UTF-8 字节和离线编辑内容均已核实正确；失败曾来自验收查询额外 CAST 后驱动返回 NULL，最终改用原字段解码并同时核对缓存内容。
5. 新增 `main_sync_test.dart`，复用真实患者／预约表单和 Provider，采用独立本地目录、设备身份和测试账号。所有连接固定测试库并校验 UUID；不调用正常 main、旧模块或 SharedPreferences 写入。启动资料不包含密码；首次测试密码只通过协议以 PBKDF2 哈希保存。正常应用入口未激活全局切换，P8 未执行。见 [Android Studio 测试说明](mysql_primary_sync_windows_test_guide_2026_10_18.md)。

最终验证：

- Windows `analyze --no-pub`：无问题。
- Windows 全量测试：234 项通过，3 项显式联网入口跳过；默认全量不会连接 NAS。
- 显式设置测试库门控，串行执行 `isolated_mysql_acceptance_test`、`patient_session_mysql_integration_test`、`isolated_mysql_probe_test`：10 项全部通过。
- 真实库用例覆盖全局元数据行锁实际阻塞、幂等及异内容拒绝、事务回滚、提交前关闭真实连接、患者预约聚合、子行失败整笔回滚、跨连接旧版本冲突、DECIMAL／NULL／BLOB、完整快照、物理客户端断开后的写入降级、离线任务重启持久化、登录后的自动探测回传、正式 ID／外键一致、重复同步不新增回执、关联删除及全部业务行版本完整性。
- 本地用例另外验证事务中途失败时患者、预约、任务、编辑上下文及 ID 分配全部回滚；旧患者编辑基准不因刷新被替换；隔离入口错误密码拒绝、登录、两个真实表单打开、无修改保存保留 NULL／空字符串／历史 JSON／病史、不创建旧业务 SQLite。
- 恢复用例调用正式定时器同一个 `probe()` 回调，五档重连周期有可控时钟测试；未实际等待 5 分钟做桌面人工验收。未运行 Windows 应用或构建安装包；Android 本轮未修改、未做真机验收。

测试库处理边界：首次只读确认已有 17 张表，没有清库重建。对现有表核对列顺序、类型、空值及 InnoDB，身份不符停止。BLOB 验收旧写法留下的 12 条无版本合成行，经限定 ID、固定字段、父记录签名及二进制内容核实后，仅在同一测试库事务中补齐版本元数据；没有修改它们的业务字段。BLOB 用例现将业务行及对应版本同事务提交，最终完整性检查无遗漏。测试运行保留合成数据及协议墓碑。未读取、复制或改写正式患者、正式图片或正式密码哈希。

仍未完成：其他业务 Provider 接入、Android 业务闭环、全局数据源设置及旧健康检查核销、Android 图片导入、病历与模板迁移、全部恢复／repair 入口、冲突处理界面、完整 83 项矩阵和 P8。患者／预约的本轮自动化通过不替代这些项目。

## Windows 剩余业务接入补充证据（2026-10-18）

- `patient_session_milestone_test.dart`：20 项通过。新增实际 Provider 的多模块离线保存、重启、原操作回传、正式 ID／外键映射、材料和病历修改删除、收费项修改删除及用户在线密码修改；文本模板离线增改持久回传；独立表单基准不被刷新替换，未编辑历史 NULL 不回写；图片写入中途故障时组／图片／BLOB／任务全部回滚；更新缺 ID 与离线权限不足不生成任务；离线旧表单不能借新任务绕过原基准，基准任务回传后仍可继续编辑。SQLite 替身不代替 MySQL。
- `sync_test_entrypoint_test.dart`：1 项通过。独立账号真实密码登录，患者／预约真实表单回归，打开财务、采购、材料、病历分类、文本模板、用户、患者页面且未创建旧 SQLite 文件。
- `aggregate_mysql_integration_test.dart`：显式启用固定 `dental_clinic_test` 后 1 项通过。真实 MySQL 验证在线材料、离线财务／采购／患者图片／病历聚合，重启恢复后数量、`9.90` 金额、BLOB、原文、外键与每条原操作唯一回执；重复同步无重复图片。仅新增随机标识合成样本，未清库，未访问正式库。
- 新入口使用全部真实业务页面，但正常 `main.dart` 和设置尚未切换。未执行旧 JSON 实际导入、Android 本轮接入、repair／恢复全入口、P8；83 项矩阵不能因上述专项自动整体改为通过。

- 本轮显式 MySQL 回归另含患者／预约真实客户端断连、重启及登录后探测回传，以及只读全表版本登记完整性检查，与多模块聚合合计 3 项通过。

最终检查：Windows `flutter analyze --no-pub` 无问题，`flutter test --no-pub` 全量 240 项通过、4 项按 MySQL 门控跳过；显式测试库另有上述 3 项通过。`git diff --check` 通过，本轮修改文件为 LF。未运行应用、构建安装包、修改正式库或执行 P8。
