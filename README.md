# agent-skills

跨客户端的 Agent 技能集合：以中立目录 `~/ai-skills` 作为唯一真源，一份正本统一接入 Antigravity、Codex、DeepSeek Harness、opencode 等客户端。

技能按 [Agent Skills 规范](https://agentskills.io/specification) 编写。

## 当前包含的技能与功能

### 1. Skills（`skills/`）

| 技能 | 定位 | 归属 | 核心能力与适用场景 |
|---|---|---|---|
| `base` | 通用开发行为基线 | 跨客户端共享（`~/ai-skills`） | 在仓库中实现功能、修复缺陷、重构或修改配置与文档时使用；规范任务边界判断、最小改动、自审与最小验证交付。 |
| `review-implementation` | 功能实现审查与改后复核 | 跨客户端共享（`~/ai-skills`） | 默认只读取证，用于提测前需求验收、PR/分支/工作区代码回归审查及上轮问题复核（覆盖正确性、兼容性、设计与验证）。 |
| `report-format` | 结果汇报格式与证据规范 | 跨客户端共享（`~/ai-skills`） | 规范研发任务交付、技术调研与方案对比、问题排查与故障定位、实机验证与用例测试四类场景的汇报结构；强制结论先行、事实与推断分离、路径/环境/版本可追溯及 S/M/L 分级控长。 |
| `multi-model-routing` | 多模型编排工作流（手动触发） | Antigravity 主控专用（`~/.gemini/config/skills`） | 默认禁止自动调用，仅当用户显式指定（如「走多模型流程」）时启用完整「Gemini 主控架构 + `deepseek-worker` + `codex-reviewer`」编排，含硬门控、多仓拆分、2 轮 Review 收敛及故障降级规范。 |
| `deepseek-worker` | DeepSeek 执行与调研代理（手动触发） | Antigravity 主控专用（`~/.gemini/config/skills`） | 默认禁止自动调用，仅在用户显式指定时通过 `dsh-worker`（封装 `dsh --profile headless --json`）执行大范围只读调研或按定稿任务书批量编码；支持 `research`/`exec` 模式、流式进度、JSONL 留档、`HEAD` 前后快照校验与会话续跑。 |
| `codex-reviewer` | Codex 只读架构与代码审查（手动触发） | Antigravity 主控专用（`~/.gemini/config/skills`） | 默认禁止自动调用，仅在用户显式指定时通过 `codex-review`（封装 `codex exec --json`）执行方案/文档复核及代码 Diff Review（`plan`/`diff-quick`/`diff-focus` 及二轮复审），强制 `--sandbox read-only` 与 `--ephemeral`。 |

### 2. 多模型按需编排与安装器功能

- **Antigravity 按需多模型编排（`skills/multi-model-routing/SKILL.md`）**：默认全部由主控直接完成、不常驻规则；仅当用户显式开启时，激活「Gemini 主控架构 + `deepseek-worker` 调研/批量执行 + `codex-reviewer` 方案/Diff 把关」的分流硬门控（含反抢活/反自审红线、多仓拆分与规划绑定）、免授权交接目录约定、最多 2 轮 Review 收敛红线及故障降级策略。
- **跨客户端 & Antigravity 一键安装器（`install.sh`）**：
  - 默认以中立非隐藏目录 `~/ai-skills` 作为唯一真源（可用 `--shared-dir` 或 `AGENT_SKILLS_SHARED_DIR` 覆盖），并将 `~/.agents/skills`（及存在 `~/.dsh` 时的 `~/.dsh/skills`）无损软链指向它。
  - 默认全局 / `--project` 安装仅安装跨客户端共享技能（`base`、`review-implementation`、`report-format`），不会把主控专属编排技能灌给 Codex 或 DeepSeek。
  - `--antigravity` 一键部署：共享技能进 `~/ai-skills` 并自动在 `~/.gemini/config/skills.json` 注册该目录；主控专属技能（`multi-model-routing`、`deepseek-worker`、`codex-reviewer`）进 `~/.gemini/config/skills`；在 `~/.local/bin/` 自动建立 `dsh-worker` 与 `codex-review` 软链（`--force` 同时清理旧版常驻 `rules/multi-model-routing.md`）。
  - 支持项目级（`--project`）、自定义目录（`--dir`）、软链开发模式（`--link`）、覆盖/清理旧重复项（`--force`）与卸载（`--uninstall`）。
- **CLI 配置模板（`templates/`）**：提供非敏感的 `dsh` headless profile 补丁模板与 Codex `reviewer` profile 配置模板，方便新机器快速初始化。

## 安装

```bash
# 安装共享技能到 ~/ai-skills，并自动将 ~/.agents/skills（及 ~/.dsh/skills）软链指向它
curl -fsSL https://raw.githubusercontent.com/1014456378/base-skills/main/install.sh | bash

# 只装某个技能到共享目录
curl -fsSL https://raw.githubusercontent.com/1014456378/base-skills/main/install.sh | bash -s -- base

# 装到当前项目（./.agents/skills，进版本库，团队共享）
curl -fsSL https://raw.githubusercontent.com/1014456378/base-skills/main/install.sh | bash -s -- --project base

# Antigravity + 多客户端一体化一键部署（推荐）
curl -fsSL https://raw.githubusercontent.com/1014456378/base-skills/main/install.sh | bash -s -- --antigravity --force

# 已 clone 的话直接用
./install.sh base
./install.sh --project base
./install.sh --link base          # 软链回仓库，适合自己改技能
./install.sh --antigravity        # 一键装到 Antigravity（~/ai-skills + skills.json + 主控专属技能 + ~/.local/bin）
```

其它参数：`--force` 覆盖同名技能（在 `--antigravity` 下同时清理 `~/.gemini/config/skills` 中与 `~/ai-skills` 重复的旧副本/旧软链）、`--list` 列出仓库内技能、`--uninstall base` 移除技能、`--shared-dir <path>` 自定义共享真源目录、`--dir <path>` 仅安装到指定目录（不改软链与 `skills.json`）。

## 为什么用 `~/ai-skills` 作为唯一真源

各家 Agent 客户端往往会对其他或自身的隐藏配置目录（如 `~/.agents/`、`~/.gemini/`、`~/.claude/`、`~/.codex/`）施加**硬编码系统保护边界**：

- **避坑**：不要把 `~/.gemini/config/skills/<name>` 软链指向 `~/.agents/skills/<name>`。Antigravity 扫描列表时虽能发现它，但 `read_file` 解析真实路径后会命中 `~/.agents/` 的硬编码保护边界并直接报错拒绝读取（且无法通过普通白名单覆盖）。
- **正解**：把共享技能实体统一放在非隐藏中立目录 `~/ai-skills/`：
  - Antigravity 通过 `~/.gemini/config/skills.json` 引入 `~/ai-skills`；
  - Codex / opencode / DeepSeek 通过 `~/.agents/skills -> ~/ai-skills`（及 `~/.dsh/skills -> ~/ai-skills`）读取同一份文件；
  - 仅 Antigravity 主控使用的 `multi-model-routing`、`deepseek-worker` 和 `codex-reviewer` 保留在 `~/.gemini/config/skills/`，避免被子 Agent 反向加载。

## 各客户端读哪里

| 客户端 | 全局技能目录 | 统一接入方式 |
|---|---|---|
| Antigravity | `~/.gemini/config/skills` + `~/.gemini/config/skills.json` | 主控专属技能放 `~/.gemini/config/skills`；共享技能由 `skills.json` 引入 `~/ai-skills` |
| DeepSeek Harness | `~/.agents/skills`（rank 500）、`~/.dsh/skills`（rank 400） | `~/.agents/skills`、`~/.dsh/skills` 软链指向 `~/ai-skills` |
| [Codex](https://learn.chatgpt.com/docs/build-skills) | `~/.agents/skills`（项目级 `.agents/skills`） | `~/.agents/skills` 软链指向 `~/ai-skills`（`~/.codex/skills/.system` 保持不动） |
| opencode | `~/.agents/skills`、`~/.claude/skills`、`~/.config/opencode/skill(s)` | `~/.agents/skills` 软链指向 `~/ai-skills` |
| Claude Code | `~/.claude/skills/<name>` | 可软链 `~/.claude/skills -> ~/ai-skills`，或 `--dir ~/.claude/skills` |
| openclaw | `~/.openclaw/workspace/skills/<name>` | `--dir ~/.openclaw/workspace/skills` |

Codex 用户直接使用默认安装命令即可。如果以前装到过 `~/.codex/skills`，请先比较同名技能的内容并保留自己的修改，避免多个版本同时出现在技能列表中。

给其他客户端指定安装目录，例如：

```bash
./install.sh --dir ~/.claude/skills base
```

安装器默认复制文件。需要跟随本地仓库更新时，可在本地克隆目录中使用 `--link`。

## 目录约定

```
agent-skills/
├── install.sh
├── skills/
│   ├── base/
│   │   └── SKILL.md                # 开发、修复与验证流程（共享）
│   ├── codex-reviewer/
│   │   ├── SKILL.md                # Codex 只读方案复核与 Diff Review（Antigravity 主控专用，手动触发）
│   │   └── scripts/review.sh
│   ├── deepseek-worker/
│   │   ├── SKILL.md                # DeepSeek Harness 只读调研与批量执行（Antigravity 主控专用，手动触发）
│   │   └── scripts/run.sh
│   ├── multi-model-routing/
│   │   └── SKILL.md                # Antigravity 多模型编排工作流（Antigravity 主控专用，手动触发）
│   ├── report-format/
│   │   └── SKILL.md                # 交付、调研、排障与实机测试结果汇报规范（共享）
│   └── review-implementation/
│       └── SKILL.md                # 需求验收、代码审查与改后复核（共享）
├── templates/
│   ├── codex-reviewer.config.toml  # Codex reviewer profile 配置模板
│   └── dsh-headless-cordis.patch.yml # dsh headless profile 配置模板
└── README.md
```

## Antigravity 多模型调度迁移指南

若在新机器上启用 `deepseek-worker` 与 `codex-reviewer`：

1. 安装 `dsh`（DeepSeek Harness）与 `codex`（OpenAI Codex CLI），并完成各自账号登录。
2. 一键完成共享真源（`~/ai-skills`）、`~/.gemini/config/skills.json`、`~/.agents/skills` 软链、主控专属技能（`multi-model-routing` / `deepseek-worker` / `codex-reviewer`）与 `~/.local/bin/{dsh-worker,codex-review}` 软链（确保 `~/.local/bin` 在 `PATH` 中）：
   ```bash
   curl -fsSL https://raw.githubusercontent.com/1014456378/base-skills/main/install.sh | bash -s -- --antigravity --force
   ```
3. 参考 `templates/` 初始化底层 CLI profile（仅含非敏感模型配置）：
   - `templates/dsh-headless-cordis.patch.yml` → `~/.dsh/profiles/headless/cordis.patch.yml`
   - `templates/codex-reviewer.config.toml` → `~/.codex/reviewer.config.toml`（或在 `~/.codex/config.toml` 中配置 `[profiles.reviewer]`）

新增技能：

```bash
mkdir -p skills/my-skill
$EDITOR skills/my-skill/SKILL.md
```

`SKILL.md` 的 frontmatter 至少要有 `name`（kebab-case，与目录名一致）和 `description`（说明技能的用途和触发条件）。把使用场景写进 `description`，避免使用非标准的顶层字段 `whenToUse`。

```markdown
---
name: my-skill
description: 一句话说明这个技能解决什么问题、什么情况下该加载。
---

正文：步骤、约束、可复用的命令。
```

技能目录里可以带 `references/`、`scripts/`、`assets/`，正文用相对路径引用；但**不要写死本机绝对路径**，否则换机器就废了。

## 验证

- Antigravity：新开会话后检查 `~/.gemini/config/skills.json` 已注册 `~/ai-skills`，`base` / `review-implementation` / `report-format` 可直接 `read_file` 且无保护边界报错，`multi-model-routing` / `deepseek-worker` / `codex-reviewer` 位于 `~/.gemini/config/skills/`。
- Codex：在技能列表中查看 `base`、`review-implementation` 和 `report-format`。若更新未出现，重启 Codex 后再检查。
- DeepSeek Harness：新开会话，目录里应出现技能名；`skill({ name: "base" })` 能加载。
- opencode：`opencode debug skill`。
- 其它客户端：重启会话后查看各自的技能列表。

## 卸载

```bash
./install.sh --uninstall base
./install.sh --antigravity --uninstall   # 移除本仓库安装的技能、规则与命令软链（保留 ~/ai-skills 中其它技能）
```

## License

MIT
