#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Ladybird 汉化层 · 上游更新伴侣工具

设计目标：上游 Ladybird 每天更新，本仓库按月跟进。官方一更新不应该导致
汉化代码「全改」，而应该把改动面收敛到真正被碰到的少数几处。
注意：本工具不承诺「零改动」——上游大版本重构时确实会有多处要跟进，
它的价值是精确列出到底是哪几处、其余一律不用动。

本工具读取仓库根的 overlay-manifest.json（唯一数据源），提供：

  touchpoints   列出汉化层全部触点（改上游哪些文件）
  verify        只读体检：当前工作树的注入 / 补丁 / 资源是否健康
  check         上游影响分析：base_commit -> target 之间，哪些触点受影响、
                补丁还能不能套用、锚点还在不在，并给出后续命令
  regen         上游改了某补丁的上下文时，只重新生成这一个补丁
  sync          体检通过后，把 manifest 的上游基线推进到新 commit

所有命令都不改上游源码，check / verify / touchpoints 完全只读。
"""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

OK = "  [OK]   "
WARN = "  [WARN] "
BAD = "  [FAIL] "


# --------------------------------------------------------------------------- helpers
def load_manifest(overlay: Path) -> dict:
    p = overlay / "overlay-manifest.json"
    if not p.exists():
        die(f"找不到 {p}")
    try:
        return json.loads(p.read_text(encoding="utf-8"))
    except json.JSONDecodeError as e:
        die(f"overlay-manifest.json 不是合法 JSON: {e}")


def die(msg: str, code: int = 2) -> "NoReturn":  # type: ignore[name-defined]
    print(f"[ERROR] {msg}", file=sys.stderr)
    sys.exit(code)


def git(repo: Path, *args: str, check: bool = True) -> str:
    r = subprocess.run(
        ["git", "-C", str(repo), *args],
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        encoding="utf-8", errors="replace",
    )
    if check and r.returncode != 0:
        die(f"git {' '.join(args)} 失败: {r.stderr.strip()}")
    return r.stdout.strip()


def git_try(repo: Path, *args: str) -> tuple[int, str]:
    r = subprocess.run(
        ["git", "-C", str(repo), *args],
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        encoding="utf-8", errors="replace",
    )
    return r.returncode, (r.stdout + r.stderr).strip()


def norm(p: str) -> str:
    return p.replace("\\", "/").lstrip("./")


def read_upstream_file(repo: Path, rev: str, rel: str) -> str | None:
    code, out = git_try(repo, "show", f"{rev}:{norm(rel)}")
    if code != 0:
        return None
    return out.replace("\r\n", "\n")


def read_worktree_file(repo: Path, rel: str) -> str | None:
    p = repo / rel.replace("/", "\\")
    if not p.exists():
        return None
    return p.read_text(encoding="utf-8", errors="replace").replace("\r\n", "\n")


def strip_markers(text: str, marker: dict) -> str:
    b, e = re.escape(marker["begin"]), re.escape(marker["end"])
    return re.sub(rf"[ \t]*{b}.*?{e}[ \t]*\r?\n?", "", text, flags=re.S)


def find_anchor_lines(text: str, anchor_lines: list[str]) -> int:
    """返回连续匹配 anchor_lines 的起始行号出现次数（模拟 apply-zh.ps1）。"""
    lines = text.split("\n")
    n = len(anchor_lines)
    hits = 0
    for i in range(len(lines) - n + 1):
        if all(anchor_lines[j] in lines[i + j] for j in range(n)):
            hits += 1
    return hits


# --------------------------------------------------------------------------- patch parsing
HUNK_RE = re.compile(r"^@@ -\d+(?:,\d+)? \+\d+(?:,\d+)? @@")


def parse_patch(path: Path) -> dict[str, list[list[str]]]:
    """返回 {文件路径: [每个 hunk 的 old 行列表]}。old 行 = 上下文行 + 删除行。"""
    result: dict[str, list[list[str]]] = {}
    cur_file: str | None = None
    cur_hunk: list[str] | None = None
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.startswith("diff --git "):
            if cur_file and cur_hunk is not None:
                result[cur_file].append(cur_hunk)
            m = re.match(r"diff --git a/(.+?) b/(.+)$", line)
            cur_file = m.group(2) if m else None
            if cur_file:
                result.setdefault(cur_file, [])
            cur_hunk = None
        elif line.startswith("--- ") or line.startswith("+++ "):
            continue
        elif line.startswith("index ") or line.startswith("new file ") or line.startswith("deleted file "):
            continue
        elif HUNK_RE.match(line):
            if cur_file and cur_hunk is not None:
                result[cur_file].append(cur_hunk)
            cur_hunk = []
        elif cur_hunk is not None:
            if line.startswith(" ") or line.startswith("-"):
                cur_hunk.append(line[1:])
            elif line.startswith("+") or line.startswith("\\"):
                pass
            else:
                # 空行在 unified diff 里通常写作单个空格，这里容错
                cur_hunk.append(line)
    if cur_file and cur_hunk is not None:
        result[cur_file].append(cur_hunk)
    return result


def hunk_applies(old_lines: list[str], target_lines: list[str]) -> tuple[bool, str]:
    """判断 hunk 的 old 侧是否仍能在目标版本里定位（允许偏移与少量上下文漂移）。"""
    n = len(old_lines)
    if n == 0:
        return True, ""
    # 1) 严格连续窗口
    for i in range(len(target_lines) - n + 1):
        if target_lines[i:i + n] == old_lines:
            return True, ""
    # 2) 宽松：取有辨识度的锚点行，按顺序在目标里出现即可
    anchors = [s for s in old_lines if len(s.strip()) >= 8]
    if not anchors:
        anchors = old_lines
    pos = 0
    for a in anchors:
        found = -1
        for j in range(pos, len(target_lines)):
            if a == target_lines[j]:
                found = j
                break
        if found < 0:
            return False, a.strip()[:70]
        pos = found + 1
    return True, ""


def patch_targets(overlay: Path, rel: str) -> dict[str, list[list[str]]]:
    return parse_patch(overlay / norm(rel))


# --------------------------------------------------------------------------- touchpoints
def collect_touchpoints(overlay: Path, m: dict) -> dict[str, list[str]]:
    """{上游相对路径: [来源 id, ...]}"""
    tp: dict[str, list[str]] = {}
    for item in m["patches"]:
        for f in patch_targets(overlay, item["file"]):
            tp.setdefault(norm(f), []).append(f"patch:{Path(item['file']).name}")
    for r in m["injections"]:
        tp.setdefault(norm(r["file"]), []).append(f"inject:{r['id']}")
    for a in m["assets"]:
        tp.setdefault(norm(a["dst"]), []).append(f"asset:{Path(a['src']).name}")
    for w in m["extra_watch"]:
        for p in w["paths"]:
            tp.setdefault(norm(p), []).append(f"watch:{w['id']}")
    return tp


def cmd_touchpoints(args, overlay: Path, m: dict, repo: Path) -> int:
    tp = collect_touchpoints(overlay, m)
    print(f"汉化层触点共 {len(tp)} 个上游路径（上游改动到这些之外的文件，汉化零改动）：\n")
    for f in sorted(tp):
        print(f"  {f}")
        for src in tp[f]:
            print(f"      <- {src}")
    print(f"\n上游基线: {m['upstream']['base_commit']} ({m['upstream']['base_commit_date']})")
    return 0


# --------------------------------------------------------------------------- verify
def cmd_verify(args, overlay: Path, m: dict, repo: Path) -> int:
    print("=== 只读体检：当前工作树 ===")
    print(f"repo    : {repo}")
    print(f"HEAD    : {git(repo, 'rev-parse', '--short', 'HEAD')}")
    print(f"基线    : {m['upstream']['base_commit'][:12]}\n")
    failures = 0

    print("[1/3] HTML 注入锚点")
    grouped: dict[str, list[dict]] = {}
    for r in m["injections"]:
        grouped.setdefault(r["file"], []).append(r)
    for rel, rules in grouped.items():
        text = read_worktree_file(repo, rel)
        if text is None:
            print(f"{BAD}{rel} 不存在")
            failures += 1
            continue
        clean = strip_markers(text, m["marker"])
        for r in rules:
            hits_after = find_anchor_lines(text, r["anchor_lines"])
            hits_clean = find_anchor_lines(clean, r["anchor_lines"])
            snippet = overlay / norm(r["snippet"])
            ok = (hits_clean == 1 and snippet.exists()
                  and m["marker"]["begin"] in text and hits_after >= 1)
            if ok:
                print(f"{OK}{r['id']:<24} 锚点唯一 / 片段存在 / 注入块在位")
            else:
                print(f"{BAD}{r['id']:<24} 清理后锚点命中 {hits_clean} 次（需 1），片段存在={snippet.exists()}")
                failures += 1

    print("\n[2/3] 上游源码补丁")
    for item in m["patches"]:
        rel = item["file"]
        p = overlay / norm(rel)
        name = p.name
        if not p.exists():
            print(f"{BAD}{name} 文件缺失"); failures += 1; continue
        c_rev, _ = git_try(repo, "apply", "-R", "--check", str(p))
        c_fwd, _ = git_try(repo, "apply", "--check", str(p))
        if c_rev == 0:
            print(f"{OK}{name:<34} 已应用")
        elif c_fwd == 0:
            print(f"{OK}{name:<34} 尚未应用，但可正常套用")
        else:
            print(f"{BAD}{name:<34} 既未应用也套不上 → 上游上下文已变，需 regen")
            failures += 1

    print("\n[3/3] 独立资源与监视路径")
    for a in m["assets"]:
        src, dst = overlay / norm(a["src"]), repo / norm(a["dst"]).replace("/", "\\")
        if not src.exists():
            print(f"{BAD}源缺失 {a['src']}"); failures += 1
        elif not dst.exists():
            print(f"{WARN}目标未复制 {a['dst']}（apply-zh.ps1 尚未运行？）")
        elif src.read_bytes() != dst.read_bytes():
            print(f"{WARN}内容与源不一致 {a['dst']}")
        else:
            print(f"{OK}{a['dst']}")
    for w in m["extra_watch"]:
        for p in w["paths"]:
            if (repo / norm(p).replace("/", "\\")).exists():
                print(f"{OK}{p} ({w['id']})")
            else:
                print(f"{WARN}{p} 不存在（由 {w['owner']} 生成，构建期处理）")

    print()
    if failures:
        print(f"体检未通过：{failures} 项异常。运行 windows\\check-upstream.ps1 看上游影响报告。")
    else:
        print("体检通过：汉化层与当前上游源码一致，可以构建。")
    return 1 if failures else 0


# --------------------------------------------------------------------------- check
def choose_target(repo: Path, requested: str | None) -> str:
    if requested:
        return requested
    code, _ = git_try(repo, "rev-parse", "--verify", "origin/master")
    if code == 0:
        return "origin/master"
    code, _ = git_try(repo, "rev-parse", "--verify", "origin/main")
    if code == 0:
        return "origin/main"
    return "HEAD"


def cmd_check(args, overlay: Path, m: dict, repo: Path) -> int:
    base = args.base or m["upstream"]["base_commit"]
    target = choose_target(repo, args.target)

    if args.fetch:
        print(f"拉取上游 {m['upstream']['repository']} ({m['upstream']['branch']}) ...")
        code, out = git_try(repo, "fetch", "origin", m["upstream"]["branch"])
        print("  " + (out.splitlines()[0] if out else ("完成" if code == 0 else "失败（使用本地已有 ref）")))

    code, _ = git_try(repo, "rev-parse", "--verify", base)
    if code != 0:
        die(f"基线 commit {base} 不在本地仓库，请先 git -C repo fetch --unshallow 或调整 manifest")
    code, out = git_try(repo, "rev-parse", "--verify", target)
    if code != 0:
        die(f"目标 {target} 无法解析；可加 --fetch 先拉取，或用 --target 指定本地 commit/tag")

    tp = collect_touchpoints(overlay, m)
    changed_out = git(repo, "diff", "--name-only", f"{base}..{target}")
    changed = {norm(x) for x in changed_out.splitlines() if x.strip()}
    hit = sorted(changed & set(tp))

    print("=== 上游更新影响报告 ===")
    print(f"基线    : {base[:12]} ({m['upstream']['base_commit_date']})")
    print(f"目标    : {target}  @ {git(repo, 'show', '-s', '--format=%cs', target)}")
    code, cnt = git_try(repo, "rev-list", "--count", f"{base}..{target}")
    print(f"跨度    : {cnt.strip() if code == 0 else '?'} 个上游 commit，共改动 {len(changed)} 个文件")
    print(f"汉化触点: {len(tp)} 个路径，本次被上游改动 {len(hit)} 个\n")

    if not hit:
        print("结论 [SAFE]：上游这次更新没有碰到任何汉化触点。")
        print("  → 本次无需改动汉化层，只需推进基线一行（大版本更新请以 REVIEW 报告为准）：")
        print(f"     python windows\\overlay.py sync --target {target}")
        print("  → 然后按常规重新构建 / 打包即可。")
        return 0

    print("被碰到的触点：")
    for f in hit:
        print(f"  {f}")
        for s in tp[f]:
            print(f"      <- {s}")
    print()

    review: list[tuple[str, str]] = []
    compatible = 0

    print("--- 逐项判定 ---")
    # 补丁
    for item in m["patches"]:
        rel, name = item["file"], Path(item["file"]).name
        targets = patch_targets(overlay, rel)
        files = [norm(x) for x in targets]
        affected = [f for f in files if f in changed]
        if not affected:
            print(f"{OK}补丁 {name:<34} 上游未改它的文件，无需理会")
            continue
        # 上下文是否仍可套用：取目标版本文件内容
        all_ok, reason = True, ""
        for f, hunks in targets.items():
            content = read_upstream_file(repo, target, f)
            if content is None:
                all_ok, reason = False, f"{f} 在新版本中被删除/改名"
                break
            tl = content.split("\n")
            for h in hunks:
                ok, miss = hunk_applies(h, tl)
                if not ok:
                    all_ok, reason = False, f"{f}: 找不到上下文 “{miss}”"
                    break
            if not all_ok:
                break
        if all_ok:
            print(f"{OK}补丁 {name:<34} 上游改了 {','.join(affected)}，但补丁仍能套用 → 本次无需改动")
            compatible += 1
        else:
            print(f"{BAD}补丁 {name:<34} 需要重做：{reason}")
            review.append((f"补丁 {name}", name))

    # 注入锚点
    grouped: dict[str, list[dict]] = {}
    for r in m["injections"]:
        grouped.setdefault(r["file"], []).append(r)
    for rel, rules in grouped.items():
        affected = norm(rel) in changed
        content = read_upstream_file(repo, target, rel)
        for r in rules:
            if content is None:
                print(f"{BAD}注入 {r['id']:<34} 目标文件在新版本中不存在")
                review.append((f"注入 {r['id']}", r["id"]))
                continue
            hits = find_anchor_lines(strip_markers(content, m["marker"]), r["anchor_lines"])
            if hits == 1:
                tag = "上游改了该文件，锚点仍在" if affected else "上游未改该文件"
                print(f"{OK}注入 {r['id']:<34} {tag} → 本次无需改动")
                compatible += 1
            else:
                print(f"{BAD}注入 {r['id']:<34} 锚点命中 {hits} 次 → 只改 manifest 里这一条 anchor_lines")
                review.append((f"注入 {r['id']}", r["id"]))

    # 资源 / watch
    for a in m["assets"]:
        d = norm(a["dst"])
        if d in changed:
            print(f"{WARN}资源 {Path(a['src']).name:<34} 上游在同名路径有改动，确认是否冲突")
            review.append((f"资源 {a['src']}", a["src"]))
    for w in m["extra_watch"]:
        for p in w["paths"]:
            if norm(p) in changed:
                print(f"{WARN}监视 {w['id']:<34} {p} 有上游改动（低风险，检查 {w['owner']}）")
                review.append((f"监视 {w['id']}", w["id"]))

    print()
    if not review:
        print(f"结论 [COMPATIBLE]：{compatible} 项触点仍兼容，本次无需改动汉化层。")
        print(f"  → 只需推进基线：python windows\\overlay.py sync --target {target}")
    else:
        print(f"结论 [REVIEW]：改动面收敛到 {len(review)} 处，其余 {compatible} 项不用动：")
        for label, key in review:
            print(f"  · {label}")
        print("\n  补丁类：在新上游源码上手工重做该处改动后，只重生成这一个补丁：")
        print("     python windows\\overlay.py regen <补丁文件名>")
        print("  注入类：只编辑 overlay-manifest.json 里对应那一条 anchor_lines。")
        print("  改完执行：python windows\\overlay.py verify → sync --target <target> → 构建")

    if args.show_diff and hit:
        print("\n--- 上游在触点文件上的实际改动 ---")
        for f in hit:
            d = git(repo, "diff", "--unified=2", f"{base}..{target}", "--", f)
            if d:
                print(f"\n### {f}\n{d[:2500]}")
    return 1 if review else 0


# --------------------------------------------------------------------------- regen
def cmd_regen(args, overlay: Path, m: dict, repo: Path) -> int:
    name = Path(args.patch).name
    item = next((x for x in m["patches"] if Path(x["file"]).name == name), None)
    if item is None:
        die(f"manifest 里没有补丁 {name}；可用: {', '.join(Path(x['file']).name for x in m['patches'])}")
    targets = patch_targets(overlay, item["file"])
    if not targets:
        die(f"无法从 {item['file']} 解析出目标文件（补丁可能已损坏）")
    files = [norm(f) for f in targets]
    print(f"将从当前工作树重新生成 {name}，涉及上游文件：")
    for f in files:
        print(f"  {f}")
    print("\n前提：工作树里这些文件只应包含「这一个补丁」的改动。")
    print("      （建议先 apply-zh.ps1 -Revert，checkout 新上游，再手工重做这一处）\n")

    code, diff = git_try(repo, "diff", "--", *files)
    if code != 0:
        die(f"git diff 失败: {diff}")
    if not diff.strip():
        die("工作树没有相关改动，无法生成补丁")
    # 去掉 blob 绑定，避免补丁与某个具体上游 commit 绑死
    cleaned = "\n".join(l for l in diff.splitlines() if not l.startswith("index ")) + "\n"
    if not args.yes:
        print(f"将写入 {len(cleaned.splitlines())} 行到 {item['file']}。加 -y 跳过确认。")
        return 0
    (overlay / norm(item["file"])).write_text(cleaned, encoding="utf-8", newline="\n")
    print(f"{OK}已重生成 {item['file']}（已去掉 index 行，不绑定具体 blob）")
    print("  下一步：python windows\\overlay.py verify")
    return 0


# --------------------------------------------------------------------------- sync
def cmd_sync(args, overlay: Path, m: dict, repo: Path) -> int:
    target = choose_target(repo, args.target)
    code, head = git_try(repo, "rev-parse", target)
    if code != 0:
        die(f"无法解析 {target}")
    head = head.strip().splitlines()[0]
    date = git(repo, "show", "-s", "--format=%cs", head)

    if not args.force:
        print("推进基线前先跑一次只读体检 ...\n")
        rc = cmd_verify(argparse.Namespace(), overlay, m, repo)
        if rc != 0:
            die("体检未通过，基线未改动。修好后再 sync（或 --force 强行推进）")
        print()

    old = m["upstream"]["base_commit"]
    m["upstream"]["base_commit"] = head
    m["upstream"]["base_commit_date"] = date
    p = overlay / "overlay-manifest.json"
    p.write_text(json.dumps(m, ensure_ascii=False, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(f"{OK}基线已推进: {old[:12]} -> {head[:12]} ({date})")
    print(f"  写入 {p}")
    print("  记得把 overlay-manifest.json 一起提交，别人 clone 后才知道该 checkout 哪个上游版本。")
    return 0


# --------------------------------------------------------------------------- main
def main() -> int:
    ap = argparse.ArgumentParser(description="Ladybird 汉化层 · 上游更新伴侣工具")
    ap.add_argument("--repo", default=None, help="上游 Ladybird 仓库路径（默认 ../repo）")
    ap.add_argument("--overlay", default=None, help="本仓库根路径（默认脚本上级目录）")
    sub = ap.add_subparsers(dest="cmd", required=True)

    sub.add_parser("touchpoints", help="列出全部汉化触点")
    sub.add_parser("verify", help="只读体检当前工作树")

    c = sub.add_parser("check", help="上游更新影响分析")
    c.add_argument("--target", default=None, help="目标 commit/tag/分支（默认 origin/master，回退 HEAD）")
    c.add_argument("--base", default=None, help="覆盖 manifest 基线，用于复盘任意历史区间")
    c.add_argument("--fetch", action="store_true", help="先 git fetch 上游再分析")
    c.add_argument("--show-diff", action="store_true", help="附带触点文件的上游 diff")

    r = sub.add_parser("regen", help="只重新生成一个补丁")
    r.add_argument("patch", help="补丁文件名，如 backend-i18n.patch")
    r.add_argument("-y", "--yes", action="store_true", help="直接写入")

    s = sub.add_parser("sync", help="体检通过后推进上游基线")
    s.add_argument("--target", default=None, help="目标 commit（默认 origin/master）")
    s.add_argument("--force", action="store_true", help="跳过体检强行推进")

    args = ap.parse_args()
    overlay = Path(args.overlay).resolve() if args.overlay else Path(__file__).resolve().parent.parent
    repo = Path(args.repo).resolve() if args.repo else (overlay.parent / "repo").resolve()
    if not (repo / ".git").exists():
        die(f"不是 Ladybird 仓库: {repo}（用 --repo 指定，或用环境变量 LADYBIRD_REPO）")
    m = load_manifest(overlay)

    return {
        "touchpoints": cmd_touchpoints,
        "verify": cmd_verify,
        "check": cmd_check,
        "regen": cmd_regen,
        "sync": cmd_sync,
    }[args.cmd](args, overlay, m, repo)


if __name__ == "__main__":
    sys.exit(main())
