# Android 首次数据源配置 · HTML 设计稿

本地双击 `index.html` 即可打开。左侧（或顶部）切换场景；中间为手机框预览。无需安装依赖或启动 Flutter。

## 设计目标

- **缺配置 ≠ 诊断**：新手机没有 `sync_profile_v2.json` 时，直接进入本首次向导，不再把 `GlobalSyncSourcePanel` / `SyncConfigurationPage` 当首屏（默认还偏向 MySQL）。
- **单机优先**：默认推荐「本机独立 SQLite」，一键在应用私有目录创建并使用；MySQL 留给要连诊所 Windows 主库的场景。
- **视觉**：对齐 Windows 首次向导的 materials 语汇（卡片、choice、quiet-note、form-footer）与紫粉灰 dental 主题；无 emoji。手机竖屏单列布局，底部固定主操作。
- **输入框**：`TextField` 无边框，外层 `.field-box` 承担边框与焦点环。
- **行为对齐**：选 SQLite（允许创建）/ MySQL、测试连接、保存、提示完整重启；设置页 `SyncConfigurationPage` 仍服务登录后的变更。

## 与 Windows 设计的差异（刻意）

| 点 | Windows | Android（本稿） |
|---|---|---|
| 壳 | 桌面窗口 + 左侧步骤栏 | 手机框 + 顶部步骤点 + 可滚动内容 |
| 独立库 | 默认 Roaming 路径，可「选择已有文件」 | **应用私有目录一键创建**；高级区可选用已有文件 |
| MySQL 主机 | 常见 `127.0.0.1` | 默认空 + 提示填 **局域网 IP**，明确勿填 `localhost` |
| 主题切换 | 五套 WindowsThemeVariant | 预览默认紫粉灰；附「医疗蓝」对照（贴近现网 Android 蓝） |

## 场景

| 页签 | 内容 |
|---|---|
| 1 选择路径 | 欢迎 + 双卡片：本机 SQLite（推荐） / MySQL 主库 |
| 2 本机 SQLite | 应用私有路径摘要、一键创建、可选已有文件 |
| 3 MySQL 主库 | host/port/db/user/password、局域网提示、测试连接、保存 |
| 4 完成 | 保存摘要 + 重启提示 |
| 诊断（独立） | 真正故障时的极简诊断；明确写清「不是首次引导」 |

## 预览图

- `preview-welcome.png` — 选择路径
- `preview-sqlite.png` — 本机 SQLite
- `preview-mysql.png` — MySQL 主库
- `preview-ready.png` — 完成
- `preview-diagnostic.png` — 独立诊断页

## 验证说明

所有状态只在页面内存中；刷新即重置。不写 `sync_profile_v2.json`、不连数据库、不创建文件。此稿仅视觉与流程，不代表 Flutter 已实现。

## 与现网代码的关系（落地时对照，本轮不改代码）

- 现状：`SyncSessionFactory.attachFromConfigDirectory` 在配置文件缺失时设 `diagnosticRequired`，首屏走 `GlobalSyncSourcePanel` → `SyncConfigurationPage`；默认 `_source = mysql_primary`；`selectStandalone` / `inspectStandaloneTarget` **要求已有文件且含 users+patients，不会创建**。
- 建议（对齐 Windows）：
  - 配置缺失 → `firstRunRequired` → `FirstRunDatasourcePage`（本向导）
  - 配置存在但会话仍无法打开 / 结构异常 → 主题化诊断页（不是首次引导）
  - 新增 `selectStandaloneAllowCreate`：对应用私有默认路径允许创建并初始化表结构
  - 正式设置页 `SyncConfigurationPage` 保留，供登录后变更；首次向导是其安装形态，字段与保存语义应对齐
