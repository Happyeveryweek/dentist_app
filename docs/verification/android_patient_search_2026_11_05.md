# Android 患者及关联业务搜索核查

日期：2026-11-05。范围：患者管理、预约管理、预约患者选择、财务患者选择及财务管理搜索。

## 已定位并修复

- Windows 姓名搜索在已存索引之外，根据姓名补算拼音和首字母；Android 患者数据源及财务查询主要依赖保存的拼音字段。隔离 SQLite 中，姓名索引为空或过期时首字母查询返回空列表，修复前已复现。
- 患者管理允许旧异步请求覆盖新关键词的结果；实际页面测试先返回第二次搜索、再返回第一次搜索，复现结果被覆盖。
- 预约搜索栏和页面各等待 400 毫秒，造成重复延迟；实际页面测试在输入后 450 毫秒仍返回未过滤列表，已删除页面第二层延迟。

## 实施与入口

| 入口 | 调用与修复 |
| --- | --- |
| 患者管理 | SQLite 副本／独立库及 MySQL 患者查询，字母搜索读取轻量列后按当前姓名补算；保留中文、电话、病历号、地址及证件号搜索。页面按请求号丢弃过期结果 |
| 预约管理 | 全部／今日预约使用共用姓名匹配；治疗项目搜索保持，搜索栏保留一次防抖，外部清空后不重新应用旧关键词 |
| 预约患者选择 | 数据源搜索和本地列表匹配共用规则，支持姓名、首字母、全拼、电话、病历号 |
| 财务患者选择 | 共用姓名匹配，兼容已存索引及补算结果；保留内部 ID 搜索，统一支持电话与病历号 |
| 财务管理 | 字母查询在日期／医生权限过滤后补算姓名匹配；明细筛选使用同一规则 |
| 同步会话患者查找 | 使用同一姓名规则，避免仅凭空或过期索引遗漏患者 |

匹配入口为 `android_app/lib/utils/patient_search.dart`，兼容大小写、空格及姓名全拼／首字母。不批量更新拼音索引，不修改患者历史字段、表结构或同步写入策略。既有拼音工具的写入生成行为保持。

## 验证

- 新增 `test/services/patient_search_test.dart`，12 项永久回归，覆盖查询、医生权限、日期、搜索前后患者原文一致、同步查询、实际预约页面及两个患者选择框、患者列表异步竞态。
- 搜索、财务缓存、历史字段保护、严格在线写入及患者详情组合共 55 项通过；清空预约搜索的补充断言另在相应用例重跑。
- Android 全项目静态检查、差异及 UTF-8／LF 检查结果见本轮 ROADMAP 记录。
- 测试仅使用临时隔离数据及页面测试；未连接真实 MySQL、修改真实患者记录、构建 APK 或启动真机应用。旧直连 MySQL 分支已核对代码，但未作实库验收。

在 `android_app` 目录可运行：

```text
cmd.exe /c flutter analyze --no-pub
cmd.exe /c flutter test --no-pub test/services/patient_search_test.dart test/features/financial/financial_cache_helper_test.dart test/services/data_sync/untouched_fields_write_test.dart test/services/data_sync/strict_online_write_test.dart test/features/patients/patient_detail_charge_test.dart
```
