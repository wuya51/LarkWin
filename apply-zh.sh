#!/usr/bin/env bash
# 幂等注入 Ladybird 设置页汉化（上游仓库保持可 git pull）
# 用法见 README.md。适用于 Linux / macOS / WSL2。

set -euo pipefail

REPO=""
OVERLAY="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NO_BACKEND=0
REVERT=0

usage() {
    cat <<'EOF'
用法: ./apply-zh.sh [选项]

选项:
  --repo PATH        Ladybird 官方源码仓库路径（必需，或设置环境变量 LADYBIRD_REPO）
  --no-backend       只做前端汉化，不应用 C++ / CMake 补丁
  --revert           撤销所有汉化注入，恢复仓库到干净上游状态
  -h, --help         显示帮助

示例:
  ./apply-zh.sh --repo ~/src/ladybird
  ./apply-zh.sh --repo ~/src/ladybird --revert
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --repo) REPO="$2"; shift 2 ;;
        --no-backend) NO_BACKEND=1; shift ;;
        --revert) REVERT=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "未知参数: $1" >&2; usage; exit 1 ;;
    esac
done

if [[ -z "$REPO" ]]; then REPO="${LADYBIRD_REPO:-}"; fi
if [[ -z "$REPO" ]]; then
    CANDIDATE="$(dirname "$OVERLAY")/repo"
    if [[ -d "$CANDIDATE/.git" ]]; then REPO="$CANDIDATE"; fi
fi
if [[ -z "$REPO" || ! -d "$REPO/.git" ]]; then
    echo "错误: 找不到 Ladybird 仓库，请用 --repo 指定路径。" >&2
    exit 1
fi

SETTINGS_HTML="$REPO/Base/res/ladybird/about-pages/settings.html"
SETTINGS_DIR="$REPO/Base/res/ladybird/about-pages/settings"
if [[ ! -f "$SETTINGS_HTML" ]]; then
    echo "错误: 找不到设置页: $SETTINGS_HTML" >&2
    exit 1
fi

say() { printf '\033[36m%s\033[0m\n' "$*"; }
warn() { printf '\033[33m%s\033[0m\n' "$*"; }
die() { echo "错误: $*" >&2; exit 1; }

apply_patch() {
    local patch="$1"
    [[ -f "$patch" ]] || die "找不到补丁: $patch"
    if git -C "$REPO" apply -R --check "$patch" >/dev/null 2>&1; then
        say "  [跳过] $(basename "$patch") 已应用"
        return 0
    fi
    if ! git -C "$REPO" apply --3way "$patch"; then
        die "补丁 $(basename "$patch") 应用失败（上游改动冲突），请运行 git -C '$REPO' status 查看冲突文件"
    fi
    say "  [完成] 已应用 $(basename "$patch")"
}

revert_patch() {
    local patch="$1"
    if git -C "$REPO" apply -R --3way "$patch" >/dev/null 2>&1; then
        say "  [撤销] 已反向应用 $(basename "$patch")"
    else
        warn "  [跳过] $(basename "$patch") 当前未应用"
    fi
}

# ---------- 1. HTML 幂等注入 / 撤销，2. 资源复制 ----------
python3 - "$REPO" "$OVERLAY" "$REVERT" <<'PY'
import sys, pathlib, re, shutil

repo = pathlib.Path(sys.argv[1])
overlay = pathlib.Path(sys.argv[2])
revert = sys.argv[3] == "1"

html_path = repo / "Base/res/ladybird/about-pages/settings.html"
settings_dir = repo / "Base/res/ladybird/about-pages/settings"
marker = re.compile(r'[ \t]*<!-- LADYBIRD_ZH_I18N_BEGIN -->.*?<!-- LADYBIRD_ZH_I18N_END -->[ \t]*\r?\n?', re.S)

def say(msg): print(f"\033[36m  {msg}\033[0m")
def warn(msg): print(f"\033[33m  {msg}\033[0m")

raw = html_path.read_bytes()
newline = "\r\n" if b"\r\n" in raw else "\n"
html = raw.decode("utf-8")

if revert:
    cleaned = marker.sub("", html)
    if cleaned != html:
        html_path.write_bytes(cleaned.encode("utf-8"))
        say("[撤销] 已移除 settings.html 中的汉化注入块")
    else:
        warn("[跳过] settings.html 中没有汉化注入块")
else:
    # 先清掉旧注入，保证幂等
    html = marker.sub("", html)

    select_snippet = (overlay / "snippets/language-select.html").read_text(encoding="utf-8").replace("\r\n", "\n").replace("\n", newline)
    script_snippet = (overlay / "snippets/script-tags.html").read_text(encoding="utf-8").replace("\r\n", "\n").replace("\n", newline)

    def insert_before(html, pattern, snippet, label, flags=0):
        hits = list(re.finditer(pattern, html, flags))
        if len(hits) != 1:
            raise SystemExit(f"错误: {label} 锚点匹配到 {len(hits)} 处，上游结构可能已变化，请人工检查 settings.html")
        anchor = hits[0].group(0)
        return html.replace(anchor, snippet + anchor, 1)

    html = insert_before(
        html,
        r'(?m)^[ \t]*<div class="card-group inline-container">[ \t]*\r?\n[ \t]*<span id="color-theme-title">',
        select_snippet, "color-theme-title"
    )
    html = insert_before(
        html,
        r'(?m)^[ \t]*<script src="resource://ladybird/about-pages/settings/advanced\.js" type="module"></script>',
        script_snippet, "advanced.js 脚本引入"
    )
    html_path.write_bytes(html.encode("utf-8"))
    say("[完成] settings.html 已注入语言选择框与 i18n 脚本")

# 资源复制 / 删除
asset_map = [
    ("i18n.js", "i18n.js"),
    ("ui-language.js", "ui-language.js"),
    ("locales/zh-CN.js", "locales/zh-CN.js"),
]
for src, dst in asset_map:
    target = settings_dir / dst
    if revert:
        if target.exists():
            target.unlink()
            say(f"[撤销] 已删除 {dst}")
    else:
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(overlay / "assets" / src, target)
if not revert:
    say("[完成] 已复制 3 个汉化资源文件")
PY

# ---------- 3. 后端 / CMake 补丁 ----------
for patch in backend-i18n.patch cmake-resources.patch; do
    [[ "$NO_BACKEND" -eq 1 && "$patch" == "backend-i18n.patch" ]] && continue
    patch_path="$OVERLAY/patches/$patch"
    if [[ "$REVERT" -eq 1 ]]; then
        revert_patch "$patch_path"
    else
        apply_patch "$patch_path"
    fi
done

echo ""
say "=== 当前仓库状态 ==="
git -C "$REPO" status --short
echo ""
if [[ "$REVERT" -eq 1 ]]; then
    say "撤销完成。仓库现在应能直接 git pull。"
else
    say "汉化注入完成。可以开始构建；重复运行本脚本不会产生重复代码。"
fi
