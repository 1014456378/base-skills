#!/usr/bin/env bash
# agent-skills 安装器：以中立目录（默认 ~/ai-skills）为唯一真源，统一接入各客户端。
#
#   ./install.sh                     安装共享技能到 ~/ai-skills，并同步 ~/.agents/skills（及 ~/.dsh/skills）软链
#   ./install.sh base                只装 base 到共享目录
#   ./install.sh --project base      装到当前项目的 .agents/skills
#   ./install.sh --link base         用软链接代替复制（改仓库即生效）
#   ./install.sh --shared-dir /path  指定共享真源目录（默认 ~/ai-skills，或用 AGENT_SKILLS_SHARED_DIR）
#   ./install.sh --dir /path base    仅安装到指定目录（不改动软链与 skills.json）
#   ./install.sh --force base        覆盖已存在的同名技能（--antigravity 下同时清理旧重复副本）
#   ./install.sh --list              列出仓库里的技能
#   ./install.sh --uninstall base    从安装目录移除
#   ./install.sh --antigravity       方案 1 全量部署：共享技能进 ~/ai-skills + skills.json + 软链；
#                                    主控专属技能（deepseek-worker/codex-reviewer）进 ~/.gemini/config/skills
#                                    + rules/multi-model-routing.md + ~/.local/bin/{dsh-worker,codex-review}
#
# 远端一行安装（无需 clone）：
#   curl -fsSL https://raw.githubusercontent.com/1014456378/base-skills/main/install.sh | bash -s -- base
#   curl -fsSL https://raw.githubusercontent.com/1014456378/base-skills/main/install.sh | bash -s -- --antigravity --force
#
# 环境变量：
#   AGENT_SKILLS_REPO        仓库地址，远端执行时用于 clone（默认见下）
#   AGENT_SKILLS_SHARED_DIR  共享真源目录（默认 ~/ai-skills）

set -euo pipefail

REPO_URL="${AGENT_SKILLS_REPO:-https://github.com/1014456378/base-skills.git}"
DEFAULT_SHARED_DIR="${AGENT_SKILLS_SHARED_DIR:-$HOME/ai-skills}"

# Antigravity 主控专用技能：默认全局/项目安装不装入共享目录，避免 Codex / DeepSeek 反向加载。
ANTIGRAVITY_ONLY_SKILLS=("deepseek-worker" "codex-reviewer")

usage() {
  sed -n '2,23p' "$0" 2>/dev/null | sed 's/^# \{0,1\}//' || echo "用法见仓库 README"
}

scope="user"      # user | project
target_dir=""
shared_dir="$DEFAULT_SHARED_DIR"
mode="copy"       # copy | link
force="0"
uninstall="0"
list_only="0"
antigravity="0"
skills=()

while [ $# -gt 0 ]; do
  case "$1" in
    --project)     scope="project"; shift ;;
    --global)      scope="user"; shift ;;
    --antigravity) antigravity="1"; shift ;;
    --shared-dir)  shared_dir="${2:?--shared-dir 需要路径}"; shift 2 ;;
    --dir)         target_dir="${2:?--dir 需要路径}"; shift 2 ;;
    --link)        mode="link"; shift ;;
    --copy)        mode="copy"; shift ;;
    --force|-f)    force="1"; shift ;;
    --uninstall)   uninstall="1"; shift ;;
    --list|-l)     list_only="1"; shift ;;
    -h|--help)     usage; exit 0 ;;
    -*)            echo "未知参数: $1" >&2; usage >&2; exit 2 ;;
    *)             skills+=("$1"); shift ;;
  esac
done

contains() {
  local needle="$1" item
  shift
  for item in "$@"; do [ "$item" = "$needle" ] && return 0; done
  return 1
}

is_antigravity_only() {
  contains "$1" "${ANTIGRAVITY_ONLY_SKILLS[@]}"
}

# 展开开头的 ~/
expand_tilde() {
  case "$1" in
    "~")   printf '%s\n' "$HOME" ;;
    "~/"*) printf '%s/%s\n' "$HOME" "${1#~/}" ;;
    *)     printf '%s\n' "$1" ;;
  esac
}

# 规范化展示路径（用于写入 skills.json，优先保留 ~/ 便于跨机器复用）
to_tilde_path() {
  local p="$1"
  local home_real
  home_real="$(cd "$HOME" && pwd -P)"
  case "$p" in
    "$HOME"|"$home_real")   printf '~\n' ;;
    "$HOME/"*)              printf '~/%s\n' "${p#"$HOME/"}" ;;
    "$home_real/"*)         printf '~/%s\n' "${p#"$home_real/"}" ;;
    *)                      printf '%s\n' "$p" ;;
  esac
}

# 1. 定位仓库根目录：本地执行用脚本所在目录；管道执行则 clone 到临时目录。
src_root=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
  src_root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi
if [ -z "$src_root" ] || [ ! -d "$src_root/skills" ]; then
  tmp_dir="$(mktemp -d)"
  trap 'rm -rf "$tmp_dir"' EXIT
  echo "克隆 $REPO_URL ..."
  git clone --depth 1 --quiet "$REPO_URL" "$tmp_dir/repo"
  src_root="$tmp_dir/repo"
fi
skills_root="$src_root/skills"

# 2. 收集仓库内可用技能（含 SKILL.md 的目录）
available=()
shared_available=()
for d in "$skills_root"/*/; do
  [ -f "$d/SKILL.md" ] || continue
  name="$(basename "$d")"
  available+=("$name")
  if ! is_antigravity_only "$name"; then
    shared_available+=("$name")
  fi
done
if [ ${#available[@]} -eq 0 ]; then
  echo "仓库里没有技能（$skills_root/*/SKILL.md）" >&2
  exit 1
fi

if [ "$list_only" = "1" ]; then
  printf '%s\n' "${available[@]}"
  exit 0
fi

# 3. 未指定技能时的默认集合：
#    - --antigravity：全部技能（共享技能进 shared_dir，主控专属技能进 ~/.gemini/config/skills）
#    - 其它模式：仅跨客户端共享技能（不把主控编排技能灌给 Codex / DSH / 项目目录）
if [ ${#skills[@]} -eq 0 ]; then
  if [ "$antigravity" = "1" ]; then
    skills=("${available[@]}")
  else
    skills=("${shared_available[@]}")
  fi
fi

# 4. 校验请求的技能名：拼写错误直接失败，避免静默跳过
unknown=()
for name in "${skills[@]}"; do
  contains "$name" "${available[@]}" || unknown+=("$name")
done
if [ ${#unknown[@]} -gt 0 ]; then
  echo "未知技能: ${unknown[*]}（可用：${available[*]}）" >&2
  exit 2
fi

# 工具函数：无损将客户端技能目录软链指向共享真源目录
ensure_symlink_dir() {
  local link_path="$1" target="$2"
  local parent_dir
  parent_dir="$(dirname "$link_path")"
  mkdir -p "$parent_dir" "$target"

  local target_real
  target_real="$(cd "$target" && pwd -P)"

  if [ -L "$link_path" ]; then
    if [ -d "$link_path" ]; then
      local cur_real
      cur_real="$(cd "$link_path" && pwd -P)"
      if [ "$cur_real" = "$target_real" ]; then
        return 0
      fi
    fi
    echo "警告: ${link_path} 已是软链接（指向 $(readlink "$link_path")），跳过自动替换" >&2
    return 0
  fi

  if [ -d "$link_path" ]; then
    local link_real
    link_real="$(cd "$link_path" && pwd -P)"
    if [ "$link_real" = "$target_real" ]; then
      return 0
    fi

    # 迁移已有实体目录中的内容到共享真源（零丢失策略）
    local conflicts=0
    local entry base dst
    local old_nullglob old_dotglob
    old_nullglob="$(shopt -p nullglob || true)"
    old_dotglob="$(shopt -p dotglob || true)"
    shopt -s nullglob dotglob
    for entry in "$link_path"/*; do
      base="$(basename "$entry")"
      [ "$base" = "." ] || [ "$base" = ".." ] && continue
      dst="$target_real/$base"
      if [ ! -e "$dst" ] && [ ! -L "$dst" ]; then
        mv "$entry" "$dst"
      elif diff -rq "$entry" "$dst" >/dev/null 2>&1; then
        rm -rf "$entry"
      else
        echo "警告: 迁移 $link_path 时发现同名且内容不同的条目 '$base'，已保留原目录未替换软链" >&2
        conflicts=1
      fi
    done
    eval "$old_nullglob"
    eval "$old_dotglob"

    if [ "$conflicts" = "1" ]; then
      return 0
    fi
    rmdir "$link_path"
  elif [ -e "$link_path" ]; then
    echo "警告: ${link_path} 已存在且不是目录，跳过软链" >&2
    return 0
  fi

  ln -s "$target_real" "$link_path"
  echo "已链接目录 $link_path -> $target_real"
}

# 工具函数：创建或安全合并 ~/.gemini/config/skills.json，使 entries 包含共享目录
ensure_antigravity_skills_json() {
  local config_dir="$HOME/.gemini/config"
  local json_path="$config_dir/skills.json"
  local share_abs="$1"
  local share_entry
  share_entry="$(to_tilde_path "$share_abs")"
  mkdir -p "$config_dir"

  if command -v python3 >/dev/null 2>&1; then
    python3 - "$json_path" "$share_entry" "$share_abs" <<'PY'
import json, os, sys

json_path, share_entry, share_abs = sys.argv[1], sys.argv[2], sys.argv[3]
norm_target = os.path.realpath(os.path.expanduser(share_abs))

data = {}
if os.path.exists(json_path) and os.path.getsize(json_path) > 0:
    with open(json_path, "r", encoding="utf-8") as f:
        data = json.load(f)
    if not isinstance(data, dict):
        raise SystemExit(f"错误: {json_path} 顶层不是 JSON 对象")

entries = data.get("entries")
if entries is None:
    entries = []
    data["entries"] = entries
if not isinstance(entries, list):
    raise SystemExit(f"错误: {json_path} 的 entries 不是数组")

found = False
for item in entries:
    if isinstance(item, dict) and isinstance(item.get("path"), str):
        p = item["path"]
        expanded = os.path.expanduser(p)
        if not os.path.isabs(expanded):
            continue
        if os.path.realpath(expanded) == norm_target or p == share_entry:
            found = True
            break

if not found:
    entries.append({"path": share_entry})
    with open(json_path, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")
    print(f"已更新 {json_path}（注册共享目录 {share_entry}）")
else:
    print(f"已配置 {json_path}（包含 {share_entry}）")
PY
  else
    if [ ! -e "$json_path" ]; then
      cat <<EOF > "$json_path"
{
  "entries": [
    {
      "path": "$share_entry"
    }
  ]
}
EOF
      echo "已创建 ${json_path}（注册共享目录 ${share_entry}）"
    else
      echo "提示: 未找到 python3，请确认 $json_path 的 entries 中包含 {\"path\": \"$share_entry\"}" >&2
    fi
  fi
}

# 工具函数：在指定目标目录安装或卸载单个技能
installed=0
skipped=0

process_skill() {
  local name="$1" dest_root="$2"
  mkdir -p "$dest_root"
  dest_root="$(cd "$dest_root" && pwd -P)"
  local dest="$dest_root/$name"
  case "$dest" in
    "$dest_root"/*) ;;
    *) echo "拒绝操作非目标目录路径: $dest" >&2; exit 1 ;;
  esac

  if [ "$uninstall" = "1" ]; then
    if [ -e "$dest" ] || [ -L "$dest" ]; then
      rm -rf "$dest"
      echo "已移除 $dest"
      installed=$((installed + 1))
    else
      echo "未安装，跳过: $dest"
    fi
    return 0
  fi

  if [ -e "$dest" ] || [ -L "$dest" ]; then
    if [ "$force" != "1" ]; then
      echo "已存在，跳过: ${dest}（用 --force 覆盖）"
      skipped=$((skipped + 1))
      return 0
    fi
    rm -rf "$dest"
  fi

  if [ "$mode" = "link" ]; then
    ln -s "$skills_root/$name" "$dest"
    echo "已链接 $dest -> $skills_root/$name"
  else
    cp -R "$skills_root/$name" "$dest"
    echo "已安装 $dest"
  fi
  installed=$((installed + 1))
}

# 5. 按模式分发安装 / 卸载
shared_dir="$(expand_tilde "$shared_dir")"
ag_skills_dir="$HOME/.gemini/config/skills"

if [ -n "$target_dir" ]; then
  # 显式 --dir：仅操作用户指定目录，不改软链或 skills.json
  target_dir="$(expand_tilde "$target_dir")"
  for name in "${skills[@]}"; do
    process_skill "$name" "$target_dir"
  done
  ag_bin_source_dir="$(cd "$target_dir" && pwd -P)"
elif [ "$scope" = "project" ] && [ "$antigravity" != "1" ]; then
  project_dir="$PWD/.agents/skills"
  for name in "${skills[@]}"; do
    process_skill "$name" "$project_dir"
  done
  ag_bin_source_dir=""
elif [ "$antigravity" = "1" ]; then
  # 方案 1：共享技能 -> shared_dir（+ 软链 + skills.json），主控专属技能 -> ~/.gemini/config/skills
  if [ "$uninstall" != "1" ]; then
    mkdir -p "$shared_dir" "$ag_skills_dir"
    shared_dir="$(cd "$shared_dir" && pwd -P)"
    ensure_symlink_dir "$HOME/.agents/skills" "$shared_dir"
    if [ -d "$HOME/.dsh" ]; then
      ensure_symlink_dir "$HOME/.dsh/skills" "$shared_dir"
    fi
  fi

  for name in "${skills[@]}"; do
    if is_antigravity_only "$name"; then
      process_skill "$name" "$ag_skills_dir"
    else
      process_skill "$name" "$shared_dir"
      # 防止旧版在 ~/.gemini/config/skills 下残留同名副本或指向 ~/.agents 的旧软链导致双份/保护边界报错
      if [ "$uninstall" != "1" ]; then
        legacy_dest="$ag_skills_dir/$name"
        if [ -e "$legacy_dest" ] || [ -L "$legacy_dest" ]; then
          if [ "$force" = "1" ]; then
            rm -rf "$legacy_dest"
            echo "已清理旧重复项 ${legacy_dest}（已统一由 ${shared_dir} 提供）"
          else
            echo "提示: $legacy_dest 存在旧副本/软链，建议用 --force 清理以避免与 $shared_dir 重复"
          fi
        fi
      fi
    fi
  done

  if [ "$uninstall" != "1" ]; then
    ensure_antigravity_skills_json "$shared_dir"
  fi
  ag_bin_source_dir="$ag_skills_dir"
else
  # 默认全局模式：共享技能 -> shared_dir，并维护 ~/.agents/skills（及已有 ~/.dsh 时的 ~/.dsh/skills）软链
  if [ "$uninstall" != "1" ]; then
    mkdir -p "$shared_dir"
    shared_dir="$(cd "$shared_dir" && pwd -P)"
    ensure_symlink_dir "$HOME/.agents/skills" "$shared_dir"
    if [ -d "$HOME/.dsh" ]; then
      ensure_symlink_dir "$HOME/.dsh/skills" "$shared_dir"
    fi
  fi
  for name in "${skills[@]}"; do
    process_skill "$name" "$shared_dir"
  done
  ag_bin_source_dir=""
fi

# 6. Antigravity 规则与包装命令软链
if [ "$antigravity" = "1" ]; then
  rules_src="$src_root/rules/multi-model-routing.md"
  rules_dir="$HOME/.gemini/config/rules"
  rule_dest="$rules_dir/multi-model-routing.md"
  bin_dir="$HOME/.local/bin"

  if [ "$uninstall" = "1" ]; then
    if [ -e "$rule_dest" ] || [ -L "$rule_dest" ]; then
      rm -f "$rule_dest"
      echo "已移除规则 $rule_dest"
    fi
    for bin_name in dsh-worker codex-review; do
      bin_path="$bin_dir/$bin_name"
      if [ -L "$bin_path" ]; then
        rm -f "$bin_path"
        echo "已移除命令软链 $bin_path"
      fi
    done
  else
    if [ -f "$rules_src" ]; then
      mkdir -p "$rules_dir"
      if [ -e "$rule_dest" ] || [ -L "$rule_dest" ]; then
        if [ "$force" = "1" ]; then
          rm -f "$rule_dest"
          if [ "$mode" = "link" ]; then
            ln -s "$rules_src" "$rule_dest"
            echo "已链接规则 $rule_dest -> $rules_src"
          else
            cp "$rules_src" "$rule_dest"
            echo "已安装规则 $rule_dest"
          fi
        else
          echo "规则已存在，跳过: ${rule_dest}（用 --force 覆盖）"
        fi
      else
        if [ "$mode" = "link" ]; then
          ln -s "$rules_src" "$rule_dest"
          echo "已链接规则 $rule_dest -> $rules_src"
        else
          cp "$rules_src" "$rule_dest"
          echo "已安装规则 $rule_dest"
        fi
      fi
    fi

    mkdir -p "$bin_dir"
    if [ -n "$ag_bin_source_dir" ] && [ -f "$ag_bin_source_dir/deepseek-worker/scripts/run.sh" ]; then
      chmod +x "$ag_bin_source_dir/deepseek-worker/scripts/run.sh"
      ln -sfn "$ag_bin_source_dir/deepseek-worker/scripts/run.sh" "$bin_dir/dsh-worker"
      echo "已链接命令 $bin_dir/dsh-worker -> $ag_bin_source_dir/deepseek-worker/scripts/run.sh"
    fi
    if [ -n "$ag_bin_source_dir" ] && [ -f "$ag_bin_source_dir/codex-reviewer/scripts/review.sh" ]; then
      chmod +x "$ag_bin_source_dir/codex-reviewer/scripts/review.sh"
      ln -sfn "$ag_bin_source_dir/codex-reviewer/scripts/review.sh" "$bin_dir/codex-review"
      echo "已链接命令 $bin_dir/codex-review -> $ag_bin_source_dir/codex-reviewer/scripts/review.sh"
    fi

    echo
    echo "提示：若在新机器首次使用 deepseek-worker / codex-reviewer，请确认已完成 CLI 登录与配置："
    echo "  - DeepSeek Harness: 确保 ~/.dsh/profiles/headless/cordis.patch.yml 存在（模板见 templates/dsh-headless-cordis.patch.yml）"
    echo "  - Codex CLI:        确保 ~/.codex/reviewer.config.toml（或 ~/.codex/config.toml 中的 [profiles.reviewer]）已配置（模板见 templates/codex-reviewer.config.toml）"
    echo "  - 确保 ~/.local/bin 在 PATH 中"
  fi
fi

if [ "$uninstall" != "1" ] && [ "$installed" -gt 0 ]; then
  echo
  echo "提示：技能目录对已启动的客户端不会立即生效——新开会话即可；"
  echo "      DSH 见 skill({name})，opencode 可用 opencode debug skill 核对。"
fi
[ "$skipped" -gt 0 ] && echo "（跳过 $skipped 项）"
exit 0
