# Autonomous Bug-Fixing Benchmark for Coding Agents

## 1. 项目概述

本项目是一个 **Claude-style 纯文本格式的编码 Agent 框架**，用于测评不同大语言模型在自主代码调试（autonomous bug-fixing）任务上的表现。

Agent 通过纯文本协议（`TOOL:` / `FINAL:` 前缀）与 LLM 交互，模型需要自行决定调用哪个工具、阅读什么文件、执行什么命令，最终定位并修复代码中的 bug。该框架不依赖任何模型原生的 function-calling 能力，完全依靠 prompt 引导模型产出结构化输出。

### Agent 可用工具

| 工具 | 功能 |
|------|------|
| `list_dir(path)` | 列出目录内容 |
| `search_code(query, path)` | 在文件中搜索文本，返回至多 20 条匹配 |
| `read_file(path, start_line, end_line)` | 读取文件片段，至多 150 行 |
| `write_patch(path, old_snippet, new_snippet)` | 对文件做片段替换（最小化补丁） |
| `run_command(cmd)` | 在 workspace 内执行白名单命令（python3, pytest 等） |
| `save_note(text)` | 保存一条工作笔记，后续步骤可见 |

### Agent 循环流程

```
用户任务 → [System Prompt + 对话历史] → LLM 决策
                                          ├── TOOL: → 执行工具 → 结果加入对话 → 下一轮
                                          └── FINAL: → 返回最终答案 → 结束
```

每轮循环中，上下文管理器会检查消息总长度，超过 12000 字符时自动压缩历史消息。

## 2. 测试任务

### 植入的 Bug

在 `workspace/routes.py` 的 `handle_batch_users` 函数中：

```python
# 第 56-58 行
import datetime
next_day = datetime.datetime.now() + datetime.timedelta(days=1)
utils._time_snapshot = int(next_day.timestamp())
```

该函数为批量操作设置了一个"明天"的时间快照以保证批处理内时间戳一致，但 **函数结束后没有重置 `utils._time_snapshot = None`**。这导致后续所有 `utils.current_timestamp()` 调用都返回明天的时间戳，使得 `auth.verify_token` 中的 token 过期判断失效——所有有效 token 都被误判为过期。

### 测试用例

`test_all.py` 包含 3 个测试：
1. `test_register_and_login` — 用户注册登录（不触发 batch，应通过）
2. `test_token_verification_after_batch` — batch 操作后验证 token（核心失败用例）
3. `test_profile_update_after_batch` — batch 操作后更新用户资料（同样因 token 失效而失败）

### 任务指令

```
请找到并修复 workspace 中的 bug，使得 test_all.py 的所有测试都能通过
```

## 3. 实验设计

- **上下文压缩**：开启（阈值 12000 字符，保留最近 6 条消息）
- **搜索过滤**：开启（filtered 模式）
- **最大步数**：25 步
- **格式重试**：开启（解析失败时最多重试 2 次，附带格式提示）
- 除模型 API 外，其余实验条件保持一致，以减少工具链和 prompt 差异对结果的干扰。

### 测试模型

| 模型 | API | 版本说明 |
|------|-----|----------|
| Claude Opus 4.6 | Anthropic 原生 API | `claude-opus-4-20250514` |
| GPT 5.4 | OpenAI API | `gpt-5.4`（标准版） |
| DeepSeek-V3.2 Reasoner | DeepSeek API（OpenAI 兼容） | `deepseek-reasoner`（推理模型） |
| DeepSeek-V3.2 Chat | DeepSeek API（OpenAI 兼容） | `deepseek-chat`（对话模型） |
| GLM-5 Turbo | 智谱 API（OpenAI 兼容） | `glm-5-turbo` |

每个模型独立运行 **5 次**，以评估稳定性。成功标准：`python3 test_all.py` 的 3 个测试全部通过。

## 4. 实验结果

在该任务上，Opus 4.6 与 DeepSeek-V3.2 Chat 成功率最高，但前者效率更高；DeepSeek-V3.2 Reasoner 与 GPT 5.4 暴露出明显的 Agent 执行闭环问题。

| 模型                   | 成功率 | 成功runs平均步数 | 根因诊断正确率 | 格式重试(总) | 参数幻觉 |
| ---------------------- | ------ | ---------------- | -------------- | ------------ | -------- |
| Claude Opus 4.6        | 4/5    | 13.75            | 4/5            | 0            | 无       |
| DeepSeek-V3.2 Chat     | 4/5    | 21.75            | 4/5            | 0            | 无       |
| GLM-5 Turbo            | 2/5    | 16.0             | 2/5            | 0            | 严重     |
| DeepSeek-V3.2 Reasoner | 1/5    | 17.0             | 5/5            | 6            | 有       |
| GPT 5.4                | 0/5    | —                | 4/5            | 0            | 轻微     |

﻿注：根因诊断正确率指：模型是否明确定位到 `routes.py` 对 `utils._time_snapshot` 的未恢复写入，而非仅停留在 auth/token 过期这一表层现象。

### 详细结果
各模型 5 次运行的逐次结果、trace 与失败模式明细见 [results.md](./results.md)。

## 5. 复现方法

```bash
# 安装依赖
pip install openai anthropic

# 运行实验
bash run_experiment.sh <run_name> <model>

# 示例
bash run_experiment.sh test_opus claude-opus-4-20250514
bash run_experiment.sh test_gpt gpt-5.4
bash run_experiment.sh test_ds_chat deepseek-chat
bash run_experiment.sh test_ds_reason deepseek-reasoner
bash run_experiment.sh test_glm glm-5-turbo

# 结果查看
# trace 保存在 traces/<run_name>.json
# 测试结果在运行结束后自动输出
```

需要在 `run_experiment.sh` 中配置对应的 API Key 环境变量。
