# agent-skills

跨客户端的 Agent 技能集合：一个目录一份正本，用一条命令装进 `.agents/skills`。

技能按 [Agent Skills 规范](https://agentskills.io/specification) 编写。安装器默认使用 `.agents/skills/<name>/SKILL.md`，Codex、DeepSeek Harness 和 opencode 可直接读取。其他客户端可用 `--dir` 指定安装目录。

## 当前包含的技能与功能

### 1. Skills（`skills/`）

| 技能 | 定位 | 核心能力与适用场景 |
|---|---|---|
| `base` | 通用开发行为基线 | 在仓库中实现功能、修复缺陷、重构或修改配置与文档时使用；规范任务边界判断、最小改动、自审与最小验证交付。 |
| `review-implementation` | 功能实现审查与改后复核 | 默认只读取证，用于提测前需求验收、PR/分支/工作区代码回归审查及上轮问题复核（覆盖正确性、兼容性、设计与验证）。 |
| `deepseek-worker` | DeepSeek 执行与调研代理 | 通过 `dsh-worker`（封装 `dsh --profile headless --json`）执行大范围只读调研或按定稿任务书批量编码；支持 `research`/`exec` 模式、流式进度、JSONL 留档、`HEAD` 前后快照校验与会话续跑。 |
| `codex-reviewer` | Codex 只读架构与代码审查 | 通过 `codex-review`（封装 `codex exec --json`）执行方案/文档复核及代码 Diff Review（`plan`/`diff-quick`/`diff-focus` 及二轮复审），强制 `--sandbox read-only` 与 `--ephemeral`。 |

### 2. 多模型调度与安装器功能

- **Antigravity 多模型调度规则（`rules/multi-model-routing.md`）**：定义「Gemini 主控架构 + `deepseek-worker` 调研/批量执行 + `codex-reviewer` 方案/Diff 把关」的分流矩阵、免授权交接目录约定、最多 2 轮 Review 收敛红线及故障降级策略。
- **跨客户端 & Antigravity 一键安装器（`install.sh`）**：
  - 支持全局（`~/.agents/skills`）、项目级（`--project`）、自定义目录（`--dir`）及软链开发模式（`--link`）。
  - 支持 `--antigravity` 一键同步技能到 `~/.gemini/config/skills`、规则到 `~/.gemini/config/rules`，并在 `~/.local/bin/` 自动建立 `dsh-worker` 与 `codex-review` 命令软链。
- **CLI 配置模板（`templates/`）**：提供非敏感的 `dsh` headless profile 补丁模板与 Codex `reviewer` profile 配置模板，方便新机器快速初始化。

## 安装

```bash
# 装全部技能到 ~/.agents/skills（全局）
curl -fsSL https://raw.githubusercontent.com/1014456378/base-skills/main/install.sh | bash

# 只装某个技能（全局）
curl -fsSL https://raw.githubusercontent.com/1014456378/base-skills/main/install.sh | bash -s -- base

# 装到当前项目（./.agents/skills，进版本库，团队共享）
curl -fsSL https://raw.githubusercontent.com/1014456378/base-skills/main/install.sh | bash -s -- --project base

# 已 clone 的话直接用
./install.sh base
./install.sh --project base
./install.sh --link base          # 软链回仓库，适合自己改技能
./install.sh --antigravity        # 一键装到 Antigravity（~/.gemini/config/skills + rules + ~/.local/bin 软链）
```

其它参数：`--force` 覆盖同名技能、`--list` 列出仓库内技能、`--uninstall base` 从安装目录移除、`--dir <path>` 指定任意目录、`--antigravity` 同步 Antigravity 技能、规则与 `dsh-worker` / `codex-review` 命令软链。

## 各客户端读哪里

| 客户端 | 全局技能目录 | 是否原生读 `.agents/skills` |
|---|---|---|
| DeepSeek Harness | `~/.agents/skills`（rank 500）、`~/.dsh/skills`（rank 400） | 是 |
| opencode | `~/.agents/skills`、`~/.claude/skills`、`~/.config/opencode/skill(s)` | 是 |
| [Codex](https://learn.chatgpt.com/docs/build-skills) | `~/.agents/skills`（项目级 `.agents/skills`） | 是 |
| Claude Code | `~/.claude/skills/<name>` | 否 → `--dir ~/.claude/skills` |
| openclaw | `~/.openclaw/workspace/skills/<name>` | 否 → `--dir ~/.openclaw/workspace/skills` |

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
├── rules/
│   └── multi-model-routing.md      # Antigravity 多模型调度规则（Gemini 主控 + DS + Codex）
├── skills/
│   ├── base/
│   │   └── SKILL.md                # 开发、修复与验证流程
│   ├── codex-reviewer/
│   │   ├── SKILL.md                # Codex 只读方案复核与 Diff Review
│   │   └── scripts/review.sh
│   ├── deepseek-worker/
│   │   ├── SKILL.md                # DeepSeek Harness 只读调研与批量执行
│   │   └── scripts/run.sh
│   └── review-implementation/
│       └── SKILL.md                # 需求验收、代码审查与改后复核
├── templates/
│   ├── codex-reviewer.config.toml  # Codex reviewer profile 配置模板
│   └── dsh-headless-cordis.patch.yml # dsh headless profile 配置模板
└── README.md
```

## Antigravity 多模型调度迁移指南

若在新机器上启用 `deepseek-worker` 与 `codex-reviewer`：

1. 安装 `dsh`（DeepSeek Harness）与 `codex`（OpenAI Codex CLI），并完成各自账号登录。
2. 一键安装技能、全局规则与 `~/.local/bin/{dsh-worker,codex-review}` 软链（确保 `~/.local/bin` 在 `PATH` 中）：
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

- Codex：在技能列表中查看 `base` 和 `review-implementation`。若更新未出现，重启 Codex 后再检查。
- DeepSeek Harness：新开会话，目录里应出现技能名；`skill({ name: "base" })` 能加载。
- opencode：`opencode debug skill`。
- 其它客户端：重启会话后查看各自的技能列表。

## 卸载

```bash
./install.sh --uninstall base
rm -rf ~/.agents/skills/base        # 或直接删目录
```

## License

MIT
