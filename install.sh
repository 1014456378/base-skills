#!/usr/bin/env bash
# agent-skills 安装器：把本仓库 skills/<name>/ 装进 .agents/skills（跨客户端技能目录）。
#
#   ./install.sh                     安装全部技能到 ~/.agents/skills
#   ./install.sh base                只装 base
#   ./install.sh --project base      装到当前目录的 .agents/skills
#   ./install.sh --link base         用软链接代替复制（改仓库即生效）
#   ./install.sh --dir /path base    指定安装目录
#   ./install.sh --force base        覆盖已存在的同名技能
#   ./install.sh --list              列出仓库里的技能
#   ./install.sh --uninstall base    从安装目录移除
#
# 远端一行安装（无需 clone）：
#   curl -fsSL https://raw.githubusercontent.com/1014456378/base-skills/main/install.sh | bash -s -- base
#
# 环境变量：
#   AGENT_SKILLS_REPO   仓库地址，远端执行时用于 clone（默认见下）

set -euo pipefail

REPO_URL="${AGENT_SKILLS_REPO:-https://github.com/1014456378/base-skills.git}"

usage() {
  sed -n '2,24p' "$0" 2>/dev/null | sed 's/^# \{0,1\}//' || echo "用法见仓库 README"
}

scope="user"      # user | project
target_dir=""
mode="copy"       # copy | link
force="0"
uninstall="0"
list_only="0"
skills=()

while [ $# -gt 0 ]; do
  case "$1" in
    --project)   scope="project"; shift ;;
    --global)    scope="user"; shift ;;
    --dir)       target_dir="${2:?--dir 需要路径}"; shift 2 ;;
    --link)      mode="link"; shift ;;
    --copy)      mode="copy"; shift ;;
    --force|-f)  force="1"; shift ;;
    --uninstall) uninstall="1"; shift ;;
    --list|-l)   list_only="1"; shift ;;
    -h|--help)   usage; exit 0 ;;
    -*)          echo "未知参数: $1" >&2; usage >&2; exit 2 ;;
    *)           skills+=("$1"); shift ;;
  esac
done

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
for d in "$skills_root"/*/; do
  [ -f "$d/SKILL.md" ] && available+=("$(basename "$d")")
done
if [ ${#available[@]} -eq 0 ]; then
  echo "仓库里没有技能（$skills_root/*/SKILL.md）" >&2
  exit 1
fi

if [ "$list_only" = "1" ]; then
  printf '%s\n' "${available[@]}"
  exit 0
fi

# 3. 解析目标目录
if [ -z "$target_dir" ]; then
  if [ "$scope" = "project" ]; then
    target_dir="$PWD/.agents/skills"
  else
    target_dir="$HOME/.agents/skills"
  fi
fi
mkdir -p "$target_dir"
target_dir="$(cd "$target_dir" && pwd)"

# 4. 未指定技能时默认全部
if [ ${#skills[@]} -eq 0 ]; then
  skills=("${available[@]}")
fi

contains() {
  local needle="$1" item
  shift
  for item in "$@"; do [ "$item" = "$needle" ] && return 0; done
  return 1
}

# 5. 校验请求的技能名：拼写错误直接失败，避免静默跳过
unknown=()
for name in "${skills[@]}"; do
  contains "$name" "${available[@]}" || unknown+=("$name")
done
if [ ${#unknown[@]} -gt 0 ]; then
  echo "未知技能: ${unknown[*]}（可用：${available[*]}）" >&2
  exit 2
fi

# 6. 安装 / 卸载
installed=0
skipped=0
for name in "${skills[@]}"; do
  dest="$target_dir/$name"
  case "$dest" in
    "$target_dir"/*) ;;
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
    continue
  fi

  if [ -e "$dest" ] || [ -L "$dest" ]; then
    if [ "$force" != "1" ]; then
      echo "已存在，跳过: ${dest}（用 --force 覆盖）"
      skipped=$((skipped + 1))
      continue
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
done

if [ "$uninstall" != "1" ] && [ "$installed" -gt 0 ]; then
  echo
  echo "提示：技能目录对已启动的客户端不会立即生效——新开会话即可；"
  echo "      DSH 见 skill({name})，opencode 可用 opencode debug skill 核对。"
fi
[ "$skipped" -gt 0 ] && echo "（跳过 $skipped 项）"
exit 0
