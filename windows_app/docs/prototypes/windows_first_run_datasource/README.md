# Windows 首次数据源配置 · HTML 设计稿

本地双击 `index.html` 即可打开。顶部可切换五套 `WindowsThemeVariant` 主题，以及五个场景页签。无需安装依赖或启动 Flutter。

## 设计目标

- **缺配置 ≠ 诊断**：新电脑没有 `sync_profile_v2.json` 时，直接进入本首次向导，不再先落 `DatabaseDiagnosticsPage`。
- **单机优先**：默认推荐「本机独立 SQLite」，无需 MySQL；多机/联网诊所再选「连接 MySQL 主库」。
- **视觉**：延续 materials / 数据源设置页语汇（卡片、choice、quiet-note、form-footer），跟随五主题 token；无 emoji。
- **输入框**：`TextField` 无边框，外层 `Container`（`.field-box`）承担边框与焦点环。
- **行为对齐现有能力**：选 MySQL / SQLite、测试连接、保存、提示完整重启；独立库可默认路径或选已有文件。

## 场景

| 页签 | 内容 |
|---|---|
| 1 选择路径 | 欢迎 + 双卡片：本机 SQLite（推荐） / MySQL 主库 |
| 2 本机 SQLite | 默认文件位置摘要、可选已有文件、确认保存 |
| 3 MySQL 主库 | host/port/db/user/password、测试连接、保存 |
| 4 完成 | 保存摘要 + 重启提示 |
| 诊断（独立） | 真正故障时的极简主题化诊断；明确写清「不是首次引导」 |

## 预览图

- `preview-welcome.png` — 选择路径
- `preview-sqlite.png` — 本机 SQLite
- `preview-mysql.png` — MySQL 主库
- `preview-ready.png` — 完成
- `preview-diagnostic.png` — 独立诊断页

## 验证说明

所有状态只在页面内存中；刷新即重置。不写 `sync_profile_v2.json`、不连数据库、不创建文件。此稿仅视觉与流程，不代表 Flutter 已实现。

## 与现网代码的关系

- 现状：`SyncSessionFactory.attachFromConfigDirectory` 在配置文件缺失时设 `diagnosticRequired`，首屏为简陋 `DatabaseDiagnosticsPage`。
- 建议：配置缺失 → 本首次向导；仅当配置存在但会话仍无法打开 / 结构异常时 → 主题化诊断页。
- 正式设置页 `SyncConfigurationPage` + `DataSettings*` 仍服务已登录后的变更；本向导是其首次安装形态，字段与保存语义应对齐。
