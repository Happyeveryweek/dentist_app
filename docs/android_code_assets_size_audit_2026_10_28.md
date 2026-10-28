# Android 代码、资源与安装包体积检查

核对日期：2026-10-28。先只读检查源码及已有 APK，随后经主人明确确认清理 10 张旧图片和 62 个临时文件；未重新构建或运行应用。

## 结论与优先级

- 当前 release APK 为 96,474,983 字节（96.47 MB／92.01 MiB），打包时间为 2026-10-27 14:43；这是历史产物，不代表本轮未提交源码已经构建验证。
- 三套 CPU 架构的原生库占 78.48 MB，约为 APK 的 81.3%。减少分发包内的架构数量，比清理开发脚本更直接影响包体积。
- 10 张旧像素形象 PNG 共 7,298,077 字节（7.30 MB／6.96 MiB），没有源码或测试引用，但确实仍在已有 APK 中。已按主人确认删除；已有 APK 不会随源码删除而自动变小，后续重新构建才会体现。
- 25 张黏土形象及动画分层 WebP、登录背景仍有实际引用，应保留。黏土形象在已有 APK 中合计仅 330,342 字节。
- `tool/` 内的 62 个临时文件已按主人确认清理，其中 57 个是 Python 脚本；保留 2 个已跟踪的形象生成脚本。已有 release／debug APK 均未包含 Python 文件，清理脚本主要减少工作区杂物。
- 408 个 `lib/` Dart 文件中，381 个可从 `main.dart` 的 import／export／part 图到达，另有 27 个待复核文件。其中至少 6 个被测试直接导入，不能把无应用入口等同于无用。

## 已有 release APK 的内容

数据来自 `android_app/build/app/outputs/apk/release/app-release.apk` 的 ZIP 中央目录，按 ZIP 条目的实际压缩尺寸统计。分类之和与 APK 文件大小之间包含 ZIP 元数据及对齐开销。

| 类别 | 包内大小 | 说明 |
| --- | ---: | --- |
| 原生库 | 78.48 MB | 同时包含 arm64-v8a、armeabi-v7a、x86_64 |
| Flutter 资源 | 16.46 MB | 字体、图片、图标及资源清单 |
| DEX | 0.92 MB | 一个 classes.dex |
| 其他条目 | 0.47 MB | Android 资源、Manifest 等 |

三套原生库分别为 26.01 MB、24.86 MB、27.61 MB。仅按移除另两套架构估算，arm64 单架构包约为 44 MB；这是内容推算，实际大小需要另行获准构建才能确定，且会缩小设备兼容范围。优先考虑按 ABI 分包，保留不同设备对应的安装包；通过应用商店分发时可另评估 AAB。

中文字体 `NotoSansSC-Regular.ttf` 源文件为 10.56 MB，在已有 release APK 中占 6.30 MB，只有一个实际文件。`pubspec.yaml` 的 400／700 字重指向同一路径，没有导致字体复制两份。姓名、地址和病历可能含任意中文，不能只为减包按固定界面文案裁剪字体。

已有 debug APK 为 121.38 MB，包含调试内核与调试引擎，不应与 release APK 直接比较。没有证据表明几十个未引用 Dart 文件是当前 90 多 MB 包体积的主要来源。

## 已确认清理的资源

当前 `assistantAvatars` 的五个选择全部使用 `ai_clay_*.webp` 及显式分层资源。已核对 `lib/`、`test/` 及设计文档的文件名引用和 `pubspec.yaml` 的整个图片目录声明；以下 10 张 PNG 原本因目录声明被打包，现已确认删除。

```text
android_app/assets/images/ai_pixel_dog.png
android_app/assets/images/ai_pixel_dog_blink.png
android_app/assets/images/ai_pixel_dragon.png
android_app/assets/images/ai_pixel_dragon_blink.png
android_app/assets/images/ai_pixel_sheep.png
android_app/assets/images/ai_pixel_sheep_blink.png
android_app/assets/images/ai_pixel_snake.png
android_app/assets/images/ai_pixel_snake_blink.png
android_app/assets/images/ai_pixel_tooth.png
android_app/assets/images/ai_pixel_tooth_blink.png
```

保留：`ai_clay_*.webp`、`login_clinical_console.png`、中文字体及仍使用的图标。工作区另有 6 张 `ai_assistant*.webp` 的既存删除记录，本次没有执行这些删除。

## 已确认清理的开发脚本

`android_app/tool/` 中以下临时内容共 62 个文件，已确认删除：57 个 `_*.py` 补丁／排查脚本、`_debug_bind_test.dart` 及 `_md_rank/` 中的 4 个片段／试验文件。这些内容此前未纳入 Git，也未进入 APK；保留现有业务代码和永久回归测试。

`ai_avatar_layers.py`、`ai_avatar_layers_animals.py` 是已跟踪的黏土形象生成工具，不是运行时依赖；执行依赖外部原始图片。若仍需重新生成形象，保留有价值；当前不建议因安装包体积而删除它们。

`android_app/test/material_ui_preview_temp_test.dart` 是临时截图生成测试，未纳入本轮提交；它与永久材料表单回归测试用途不同。

## 无主应用入口的 Dart 文件

以下是静态依赖图的复核候选，不是已获准删除的清单。测试工具、维护逻辑和被其他候选导入的辅助文件仍需逐项确认用途；release 编译可移除不可达代码，清理这些文件主要改善维护性。

```text
lib/features/appointments/widgets/appointment_action_buttons.dart
lib/features/appointments/widgets/appointment_info_card.dart
lib/features/appointments/widgets/appointment_status_chip.dart
lib/features/appointments/widgets/patient_info_card.dart
lib/features/appointments/widgets/treatment_info_display.dart
lib/features/financial/widgets/charge_info_section.dart
lib/features/financial/widgets/dialog_header.dart
lib/features/financial/widgets/financial_statistics_card.dart
lib/features/financial/widgets/monthly_processing_chart.dart
lib/features/financial/widgets/monthly_trend_chart.dart
lib/features/financial/widgets/notes_section.dart
lib/features/financial/widgets/patient_selection_section.dart
lib/features/financial/widgets/payment_method_dropdown_field.dart
lib/features/financial/widgets/section_title.dart
lib/features/patients/widgets/patient_stats_bar.dart
lib/features/purchases/widgets/purchase_amount_item.dart
lib/features/purchases/widgets/purchase_empty_state.dart
lib/features/purchases/widgets/purchase_info_row.dart
lib/features/purchases/widgets/purchase_stat_card.dart
lib/features/purchases/widgets/purchase_statistics_card.dart
lib/services/data_sync/memory_primary_store.dart
lib/services/data_sync/restore_guard.dart
lib/services/data_sync/schema_migration_service.dart
lib/utils/schema_validator.dart
lib/utils/sync_table_config.dart
lib/widgets/date_time_card.dart
lib/widgets/stateful_text_field.dart
```

至少以下文件仍被测试直接导入：`treatment_info_display.dart`、`charge_info_section.dart`、`payment_method_dropdown_field.dart`、`memory_primary_store.dart`、`schema_migration_service.dart`、`sync_table_config.dart`。本轮没有删除这些文件或测试，也未调整数据库、依赖、Gradle 或 ABI 配置。

## 本轮验证

- 两端 `flutter analyze --no-pub` 均为 `No issues found!`。修复采用明确泛型、正确的 State 生命周期检查、必要的 const、局部命名及控制流花括号，没有增加 ignore 标记。
- Windows 启动／公共选择器／设置布局／预约带入相关回归 73 项通过。
- Android 管理页面／选择器／同步与 AI 日期编辑相关回归 240 项通过、3 项失败。失败为两个 AI 草稿保存断言及患者图片“下载成功”提示断言，未为提交或消除 lint 修改这些业务规则。
- lint 修复、财务与仍使用的形象资源专项 43 项全部通过。未重新运行或构建应用，未修改真实数据库。
- 清理后 Android 全项目静态检查再次无问题；现用头像动画与登录头像的 6 项资源回归全部通过。
