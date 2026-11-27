#!/usr/bin/env bash
# Ladybird 汉化版「拉取上游更新 + 重新注入汉化」一键流程（Linux/macOS/WSL2）
# 顺序：撤销汉化 -> 确认干净 -> fetch + fast-forward -> 重新注入

set -euo pipefail

OVERLAY="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="${LADYBIRD_REPO:-}"
SKIP_PULL=0
NO_BACKEND=0
CHECK_ONLY=0

usage() {
    cat <<'EOF'
用法: ./update.sh [选项]

选项:
  --repo PATH       Ladybird 官方源码仓库路径（必需，或设置环境变量 LADYBIRD_REPO）
  --skip-pull       仅重新注入汉化，不拉取上游
  --no-backend      只做前端汉化
  --check-only      只检查上游有无更新，不修改任何文件
  -h, --help        显示帮助
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --repo) REPO="$2"; shift 2 ;;
        --skip-pull) SKIP_PULL=1; shift ;;
        --no-backend) NO_BACKEND=1; shift ;;
        --check-only) CHECK_ONLY=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "未知参数: $1" >&2; usage; exit 1 ;;
    esac
done

if [[ -z "$REPO" ]]; then
    CANDIDATE="$(dirname "$OVERLAY")/repo"
    if [[ -d "$CANDIDATE/.git" ]]; then REPO="$CANDIDATE"; fi
fi
if [[ -z "$REPO" || ! -d "$REPO/.git" ]]; then
    echo "错误: 找不到 Ladybird 仓库，请用 --repo 指定路径。" >&2
    exit 1
fi

say() { printf '\033[36m%s\033[0m\n' "$*"; }
warn() { printf '\033[33m%s\033[0m\n' "$*"; }
die() { echo "错误: $*" >&2; exit 1; }

OLD_HEAD="$(git -C "$REPO" rev-parse --short HEAD)"

echo ""
say "===== Ladybird 汉化版更新流程 ====="
say "当前上游基线: $OLD_HEAD"

if [[ "$CHECK_ONLY" -eq 1 ]]; then
    git -C "$REPO" fetch origin || die "fetch 失败，请检查网络"
    BEHIND="$(git -C "$REPO" rev-list --count HEAD..origin/master)"
    AHEAD="$(git -C "$REPO" rev-list --count origin/master..HEAD)"
    say "上游落后 $BEHIND 个提交，本地领先 $AHEAD 个提交"
    say "检查完成，未修改任何文件。"
    exit 0
fi

say ""
say "[1/4] 撤销现有汉化注入..."
bash "$OVERLAY/apply-zh.sh" --repo "$REPO" --revert

if [[ -n "$(git -C "$REPO" status --porcelain)" ]]; then
    warn "工作区仍有未提交改动："
    git -C "$REPO" status --short
    die "请先手动处理这些改动再更新（例如 git -C '$REPO' checkout -- .）"
fi
say "  工作区干净，可以安全拉取。"

say ""
if [[ "$SKIP_PULL" -eq 1 ]]; then
    warn "[2/4] 已指定 --skip-pull，跳过拉取"
else
    say "[2/4] 拉取上游 origin/master..."
    git -C "$REPO" fetch origin || die "fetch 失败，请检查网络或代理"
    git -C "$REPO" merge --ff-only origin/master || die "快进失败：本地有额外提交或不兼容改动，请人工处理"
fi
NEW_HEAD="$(git -C "$REPO" rev-parse --short HEAD)"
if [[ "$OLD_HEAD" == "$NEW_HEAD" ]]; then say "  上游无新提交，仍为 $NEW_HEAD"; else say "  已更新: $OLD_HEAD -> $NEW_HEAD"; fi

say ""
say "[3/4] 重新注入汉化..."
APPLY_ARGS=(--repo "$REPO")
[[ "$NO_BACKEND" -eq 1 ]] && APPLY_ARGS+=(--no-backend)
bash "$OVERLAY/apply-zh.sh" "${APPLY_ARGS[@]}"

say ""
say "[4/4] 最终结果："
git -C "$REPO" status --short
echo ""
say "更新完成。当前源码 = 上游 $NEW_HEAD + 汉化 overlay。"
warn "提示：构建前请确认 CMake 已重新配置，以纳入新增的资源文件。"
