# agent-skills

跨客户端的 Agent 技能集合：一个目录一份正本，用一条命令装进 `.agents/skills`。

`.agents/skills/<name>/SKILL.md` 是 [agentskills.io](https://agentskills.io) 约定的跨客户端技能目录，DeepSeek Harness 和 opencode 原生读取；其余客户端用 `--dir` 指到自己的目录即可，内容完全一致。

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
./install.sh --link base          # 软链回仓库，改完即生效，适合自己改技能
./install.sh --dir ~/.codex/skills base
```

其它参数：`--force` 覆盖同名技能、`--list` 列出仓库内技能、`--uninstall base` 从安装目录移除、`--dir <path>` 指定任意目录。

## 各客户端读哪里

| 客户端 | 全局技能目录 | 是否原生读 `.agents/skills` |
|---|---|---|
| DeepSeek Harness | `~/.agents/skills`（rank 500）、`~/.dsh/skills`（rank 400） | 是 |
| opencode | `~/.agents/skills`、`~/.claude/skills`、`~/.config/opencode/skill(s)` | 是 |
| Codex CLI | `~/.codex/skills/<name>`（项目级 `.codex/skills`） | 否 → `--dir ~/.codex/skills` |
| Claude Code | `~/.claude/skills/<name>` | 否 → `--dir ~/.claude/skills` |
| openclaw | `~/.openclaw/workspace/skills/<name>` | 否 → `--dir ~/.openclaw/workspace/skills` |

给不读该约定的客户端装同一份技能：

```bash
mkdir -p ~/.codex/skills ~/.claude/skills
./install.sh --dir ~/.codex/skills base
./install.sh --dir ~/.claude/skills base
```

安装器用复制而不是软链，避免个别客户端不跟随符号链接；需要"改仓库即生效"时用 `--link`。

## 目录约定

```
agent-skills/
├── install.sh
├── skills/
│   ├── base/
│   │   └── SKILL.md                # 通用 Agent 行为基线
│   └── review-implementation/
│       └── SKILL.md                # 功能实现审查与改后复核
└── README.md
```

新增技能：

```bash
mkdir -p skills/my-skill
$EDITOR skills/my-skill/SKILL.md
```

`SKILL.md` 的 frontmatter 至少要有 `name`（kebab-case，且与目录名一致）和 `description`（一句话说明"什么时候用"，这是唯一进入目录的字段，写得越具体越容易命中）：

```markdown
---
name: my-skill
description: 一句话说明这个技能解决什么问题、什么情况下该加载。
---

正文：步骤、约束、可复用的命令。
```

技能目录里可以带 `references/`、`scripts/`、`assets/`，正文用相对路径引用；但**不要写死本机绝对路径**，否则换机器就废了。

## 验证

- DeepSeek Harness：新开会话，目录里应出现技能名；`skill({ name: "base" })` 能加载。
- opencode：`opencode debug skill`。
- 其它客户端：重启会话后查看各自的技能列表。

已启动的会话不会热更新目录，安装后新开会话即可。

## 卸载

```bash
./install.sh --uninstall base
rm -rf ~/.agents/skills/base        # 或直接删目录
```

## License

MIT
