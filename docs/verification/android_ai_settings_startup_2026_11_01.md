# Android AI 模型配置与启动告警

## 实现范围

- AI 配置主区直接展示 API Key、默认模型和推理强度。模型支持填写标识；强度按服务商提供受支持档位。DeepSeek 与 MiniMax 默认均为 `low`，识别与查询一致；手动保存的强度优先于默认值。
- 模型、强度、地址或 Key 任一变化均使连接测试失效；测试使用当前选择的真实参数，成功后才可保存。编辑 Key 显示固定星号占位，不向输入框回填已保存的明文，测试与保存使用真实旧 Key；输入新 Key 则替换。保留取消恢复保护。
- 移除独立清除按钮。编辑时删除全部星号后，直接点击保存，经当前服务商的清除确认后执行删除，无需先测试连接；无旧 Key 的空白表单仍禁止保存，不发送空 Key。清除范围继续由原仓库按服务商隔离。
- 所选强度进入普通识别、牙位二次识别、查询流式请求及 Responses 回退请求。
- 模型与加密 Key 沿用账号库同步；推理偏好使用现有本机设置文件，按账号、设备、数据库和服务商读取，不新增数据库列。同步来的地址或模型与本机偏好不一致时回到默认，避免给新模型套用旧设置。
- 只读状态保留“编辑配置”主按钮。编辑态取消、测试、保存按可用宽度排列，兼容窄屏／大字体。
- 初始化未绑定会话不再直接显示 MySQL 故障。配置／连接／数据源初始化确认失败后设置故障状态并通知横幅；重新初始化或成功绑定会话清除旧故障。首次配置、独立 SQLite、离线和需要重启分别保持原有流程。
- 写入会话门禁与同步冲突／恢复保护保持原有规则。

## 参数核对依据

- [DeepSeek Chat Completions](https://api-docs.deepseek.com/api/create-chat-completion) ：`thinking.type` 控制启停，`reasoning_effort` 支持 `none/low/high/max`；默认开启思考并发送 `low`，显式选择覆盖默认，仍可手选 `none`。
- [MiniMax OpenAI 兼容接口](https://platform.minimax.io/docs/api-reference/text-openai-api) ：M3.1-Flash 不能关闭思考；提供 `low/medium/high/xhigh/max`，应用默认发送 `low`，不发送禁用思考参数。
- [火山方舟 Chat Completions](https://www.volcengine.com/docs/82379/1494384) ：保留 `minimal` 关闭思考路径，提供其它思考深度；开启时发送 `thinking.type=enabled`，不引入已有链路异常的 `thinking.type=disabled`。
- [OpenAI Responses SDK 参数](https://github.com/openai/openai-python/blob/main/src/openai/types/responses/response_create_params.py) ：Responses 使用 `reasoning.effort`；Chat Completions 使用 `reasoning_effort`。自定义模型最终支持范围由当前配置的连接测试验证。

## 验证结果

- `flutter analyze --no-pub`：无问题。
- 首轮 9 个相关测试文件共 73 项全部通过，包含配置读写与密码重加密／离线同步、各服务商普通与流式参数、预约实际控制器调用及连接等待／失败／成功／离线恢复的横幅与写入保护。
- 最新默认低推理与星号编辑改动共验证 75 项：首次整组 74 项通过，1 项因弹窗与表单同名“取消”导致测试定位歧义；将定位限定在确认弹窗后，配置页全部 7 项复验通过，其余 68 项保持通过。覆盖两家普通／流式默认 `low`、手选强度优先、星号沿用真实 Key、新 Key 替换、空保存清除／取消确认、无旧 Key 的空表单禁用，以及 320 宽和 2 倍字体。
- 最新日志：`backups/ai_low_reasoning_key_edit_analyze.log`、`backups/ai_low_reasoning_key_edit_tests.log`、`backups/ai_low_reasoning_key_edit_widget_tests.log`。

## 手动验收

1. 打开已保存的 AI 配置，直接查看模型和强度；编辑时不显示已保存的 Key 明文。
2. 修改模型／强度，确认需重新测试才可保存；保存后退出重开，检查回填；取消修改应恢复旧配置。
3. 切换服务商，检查分别保存的模型与本机推理偏好；删除全部星号后点击保存，清除确认框应标明当前服务商，取消后配置保留，确认后仅清除该服务商。
4. 正常冷启动不闪红色 MySQL 未就绪提示；断网且有完整副本时仍显示离线提示；配置无法打开时进入诊断并显示故障。
5. 在窄屏及系统大字体下检查编辑、清除、测试和保存按钮可点击。

真实 AI 服务响应及设备冷启动效果需真机验收。本轮验证使用模拟 AI 响应和隔离数据库，不连接真实业务库，不修改真实配置或数据，不运行应用、不构建 APK。
