# agent-skills

跨客户端的 Agent 技能集合：一个目录一份正本，用一条命令装进 `.agents/skills`。

技能按 [Agent Skills 规范](https://agentskills.io/specification) 编写。安装器默认使用 `.agents/skills/<name>/SKILL.md`，Codex、DeepSeek Harness 和 opencode 可直接读取。其他客户端可用 `--dir` 指定安装目录。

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
```

其它参数：`--force` 覆盖同名技能、`--list` 列出仓库内技能、`--uninstall base` 从安装目录移除、`--dir <path>` 指定任意目录。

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
├── skills/
│   ├── base/
│   │   └── SKILL.md                # 开发、修复与验证流程
│   └── review-implementation/
│       └── SKILL.md                # 需求验收、代码审查与改后复核
└── README.md
```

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
