#!/usr/bin/env python3
"""Prepare a Ladybird checkout + its vcpkg tree for a native Windows build.

Two responsibilities, both idempotent:
  1. Merge the bundled overlay ports (windows/overlay-ports/*) into the Ladybird
     repo's Meta/CMake/vcpkg/overlay-ports/ so vcpkg picks up the Windows fixes.
  2. Inject the vcpkg toolchain fixes (SDK version, mt.exe, INCLUDE/LIBPATH)
     into the vcpkg tree, detected from the live environment (no fixed paths).

Nothing is hardcoded to one machine: SDK/MSVC versions are detected and Windows
8.3 short paths come from the OS, so flag strings with spaces stay valid.

Usage:
    python apply_build_fixes.py --ladybird <path-to-ladybird-repo> \
                                [--vcpkg <path-to-vcpkg-root>] \
                                [--sdk-version 10.0.19041.0]

Normally invoked automatically by build-windows.ps1.
"""
import argparse
import ctypes
from ctypes import wintypes
import filecmp
import glob
import os
import pathlib
import re
import shutil
import sys

HERE = pathlib.Path(__file__).resolve().parent
OVERLAY_SRC = HERE / "overlay-ports"

VCMAKE_MARKER = "# [ladybird-zh] Windows toolchain fixes"
SDKPROBE_MARKER = "[ladybird-zh]"


def say(msg):
    print(f"[fix] {msg}", flush=True)


def warn(msg):
    print(f"[warn] {msg}", flush=True)


def die(msg):
    print(f"[ERROR] {msg}", file=sys.stderr, flush=True)
    sys.exit(1)


def read(p):
    return pathlib.Path(p).read_text(encoding="utf-8", errors="replace")


def write(p, text):
    pathlib.Path(p).write_text(text, encoding="utf-8")


def short_path(path):
    buf = ctypes.create_unicode_buffer(2048)
    fn = ctypes.windll.kernel32.GetShortPathNameW
    fn.argtypes = [wintypes.LPCWSTR, wintypes.LPWSTR, wintypes.DWORD]
    fn.restype = wintypes.DWORD
    n = fn(str(path), buf, 2048)
    return (buf.value if n else str(path)).replace("\\", "/")


# ------------------------------------------------------------------ detection
def detect_sdk_root():
    pf86 = os.environ.get("ProgramFiles(x86)", r"C:\Program Files (x86)")
    return pathlib.Path(pf86) / "Windows Kits" / "10"


def detect_sdk_version(sdk_root, explicit):
    if explicit:
        return explicit
    versions = [
        pathlib.Path(d).name
        for d in glob.glob(str(sdk_root / "Include" / "*"))
        if re.fullmatch(r"\d+\.\d+\.\d+\.\d+", pathlib.Path(d).name)
    ]
    if not versions:
        die(f"No Windows SDK found under {sdk_root / 'Include'}")
    return "10.0.19041.0" if "10.0.19041.0" in versions else sorted(versions)[-1]


def detect_msvc():
    candidates = []
    for pf in (os.environ.get("ProgramFiles", r"C:\Program Files"),
               os.environ.get("ProgramFiles(x86)", r"C:\Program Files (x86)")):
        candidates += glob.glob(os.path.join(pf, "Microsoft Visual Studio", "*", "*",
                                             "VC", "Tools", "MSVC", "*"))
    if not candidates:
        warn("MSVC toolset not found; only SDK flags will be injected")
        return None
    return short_path(sorted(candidates)[-1])


def find_vcpkg(ladybird, explicit):
    if explicit:
        return pathlib.Path(explicit)
    for rel in ("Build/vcpkg-release", "Build/vcpkg"):
        c = ladybird / rel
        if (c / "scripts" / "buildsystems" / "vcpkg.cmake").exists():
            return c
    return None  # Not bootstrapped yet; overlay merge can still proceed.


# ------------------------------------------------------------------ overlay merge
def merge_overlay_ports(ladybird):
    """Copy bundled overlay ports into the Ladybird repo (overwrite same-name ports)."""
    dst_root = ladybird / "Meta" / "CMake" / "vcpkg" / "overlay-ports"
    dst_root.mkdir(parents=True, exist_ok=True)
    if not OVERLAY_SRC.exists():
        warn(f"no bundled overlay ports at {OVERLAY_SRC}")
        return
    for port_dir in sorted(OVERLAY_SRC.iterdir()):
        if not port_dir.is_dir():
            continue
        dst = dst_root / port_dir.name
        changed = False
        if dst.exists():
            # Copy file by file, only when different, to preserve unrelated edits.
            for src_file in port_dir.rglob("*"):
                if src_file.is_dir():
                    continue
                rel = src_file.relative_to(port_dir)
                target = dst / rel
                target.parent.mkdir(parents=True, exist_ok=True)
                if not target.exists() or not filecmp.cmp(src_file, target, shallow=False):
                    shutil.copy2(src_file, target)
                    changed = True
        else:
            shutil.copytree(port_dir, dst)
            changed = True
        say(f"overlay port {port_dir.name}: {'merged' if changed else 'up to date'}")
    # Make sure vcpkg-configuration.json registers the overlay dir (upstream already does).
    cfg = ladybird / "vcpkg-configuration.json"
    if cfg.exists():
        text = read(cfg)
        if "overlay-ports" not in text:
            warn("vcpkg-configuration.json has no overlay-ports entry; vcpkg may ignore our ports")
        else:
            say("vcpkg-configuration.json already registers overlay-ports")


# ------------------------------------------------------------------ toolchain injection
def patch_vcpkg_cmake(vcpkg, sdk_ver, sdk_root_short, sdk_ver_short, msvc_short):
    f = vcpkg / "scripts" / "buildsystems" / "vcpkg.cmake"
    if not f.exists():
        warn(f"vcpkg.cmake not found: {f}")
        return
    text = read(f)
    if VCMAKE_MARKER in text:
        say("vcpkg.cmake already patched")
        return

    sdk_inc = f"{sdk_root_short}/Include/{sdk_ver_short}"
    sdk_lib = f"{sdk_root_short}/Lib/{sdk_ver_short}"
    mt = f"{sdk_root_short}/bin/{sdk_ver_short}/x64/mt.exe"
    inc_parts = [f"/I{sdk_inc}/um", f"/I{sdk_inc}/ucrt", f"/I{sdk_inc}/shared"]
    if msvc_short:
        inc_parts.insert(0, f"/I{msvc_short}/include")
    inc_flags = " ".join(inc_parts) + " /D_CRT_USE_BUILTIN_OFFSETOF"
    lib_parts = [f"/LIBPATH:{sdk_lib}/um/x64", f"/LIBPATH:{sdk_lib}/ucrt/x64"]
    if msvc_short:
        lib_parts.insert(0, f"/LIBPATH:{msvc_short}/lib/x64")
    lib_flags = " ".join(lib_parts)

    hdr = f'''{VCMAKE_MARKER} - added by wuya51/ladybird windows bootstrap.
set(CMAKE_SYSTEM_VERSION "{sdk_ver}" CACHE STRING "Windows SDK version" FORCE)
set(ENV{{WindowsSDKVersion}} "{sdk_ver}\\\\")
set(ENV{{WindowsSdkDir}} "{sdk_root_short}/")
set(WindowsSDKVersion "{sdk_ver}\\\\" CACHE STRING "Windows SDK version" FORCE)
set(WindowsSdkDir "{sdk_root_short}/" CACHE PATH "Windows SDK root" FORCE)
set(CMAKE_MT "{mt}" CACHE FILEPATH "Windows SDK mt.exe" FORCE)
set(ENV{{PATH}} "{sdk_root_short}/bin/{sdk_ver_short}/x64;$ENV{{PATH}}")
set(ENV{{INCLUDE}} "$ENV{{INCLUDE}};{sdk_inc}/um;{sdk_inc}/ucrt;{sdk_inc}/shared;{sdk_inc}/winrt")
if(WIN32)
    set(_zh_inc "{inc_flags}")
    set(VCPKG_C_FLAGS "${{_zh_inc}} ${{VCPKG_C_FLAGS}}")
    set(VCPKG_CXX_FLAGS "${{_zh_inc}} ${{VCPKG_CXX_FLAGS}}")
    set(_zh_lib "{lib_flags}")
    set(CMAKE_EXE_LINKER_FLAGS_INIT "${{_zh_lib}} ${{CMAKE_EXE_LINKER_FLAGS_INIT}}")
    set(CMAKE_SHARED_LINKER_FLAGS_INIT "${{_zh_lib}} ${{CMAKE_SHARED_LINKER_FLAGS_INIT}}")
    set(CMAKE_STATIC_LINKER_FLAGS_INIT "${{_zh_lib}} ${{CMAKE_STATIC_LINKER_FLAGS_INIT}}")
    set(CMAKE_MODULE_LINKER_FLAGS_INIT "${{_zh_lib}} ${{CMAKE_MODULE_LINKER_FLAGS_INIT}}")
endif()

'''
    write(f, hdr + text)
    say("patched vcpkg.cmake (SDK / MT / INCLUDE / LIBPATH)")


def patch_sdk_probe(vcpkg, sdk_ver):
    f = vcpkg / "scripts" / "cmake" / "vcpkg_get_windows_sdk.cmake"
    if not f.exists():
        return
    if SDKPROBE_MARKER in read(f):
        say("vcpkg_get_windows_sdk.cmake already patched")
        return
    write(f, f'''function(vcpkg_get_windows_sdk out_var)  # {SDKPROBE_MARKER}
    if("$ENV{{WindowsSDKVersion}}" MATCHES [[^([0-9.]*)([\\]|/)?$]])
        set("${{out_var}}" "${{CMAKE_MATCH_1}}" PARENT_SCOPE)
    else()
        set("${{out_var}}" "{sdk_ver}" PARENT_SCOPE)
    endif()
endfunction()
''')
    say("patched vcpkg_get_windows_sdk.cmake (SDK fallback)")


def ensure_mt_on_path(sdk_root, sdk_ver, msvc_bin):
    """Copy mt.exe + its private DLL next to clang-cl so link.exe finds a working copy."""
    src = sdk_root / "bin" / sdk_ver / "x64"
    dst = msvc_bin
    if not dst or not pathlib.Path(dst).exists():
        return
    for name in ("mt.exe", "mt.exe.config", "MidlrtMd.dll"):
        s, d = src / name, pathlib.Path(dst) / name
        if s.exists() and not d.exists():
            shutil.copy2(s, d)
            say(f"copied {name} -> {dst}")


# ------------------------------------------------------------------ main
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ladybird", required=True, help="path to a Ladybird repo")
    ap.add_argument("--vcpkg", default=None)
    ap.add_argument("--sdk-version", default=None)
    ap.add_argument("--skip-overlay", action="store_true", help="do not merge overlay ports")
    args = ap.parse_args()

    ladybird = pathlib.Path(args.ladybird).resolve()
    if not (ladybird / "Meta" / "ladybird.py").exists():
        die(f"--ladybird does not look like a Ladybird repo: {ladybird}")

    sdk_root = detect_sdk_root()
    sdk_ver = detect_sdk_version(sdk_root, args.sdk_version)
    sdk_root_short = short_path(sdk_root)
    sdk_ver_short = pathlib.Path(short_path(sdk_root / "bin" / sdk_ver)).name
    msvc_short = detect_msvc()
    msvc_full = None
    if msvc_short:
        # Locate the non-short MSVC bin dir for copying mt.exe.
        hits = glob.glob(os.path.join(os.environ.get("ProgramFiles", r"C:\Program Files"),
                                      "Microsoft Visual Studio", "*", "*", "VC", "Tools", "MSVC", "*", "bin", "Hostx64", "x64"))
        msvc_full = hits[-1] if hits else None

    vcpkg = find_vcpkg(ladybird, args.vcpkg)
    say(f"Ladybird : {ladybird}")
    say(f"vcpkg    : {vcpkg or 'not bootstrapped yet'}")
    say(f"SDK      : {sdk_ver} (short {sdk_ver_short})")
    say(f"MSVC     : {msvc_short or 'not found'}")

    if not args.skip_overlay:
        merge_overlay_ports(ladybird)

    if vcpkg is None:
        warn("vcpkg tree not present yet. Overlay ports are merged; run the toolchain "
             "injection again after `ladybird.py vcpkg` bootstraps it, or simply run "
             "the build once (build-windows.ps1 re-runs this script before building).")
        say("=== Overlay ports prepared; vcpkg injection deferred to next pass ===")
        return

    patch_vcpkg_cmake(vcpkg, sdk_ver, sdk_root_short, sdk_ver_short, msvc_short)
    patch_sdk_probe(vcpkg, sdk_ver)
    ensure_mt_on_path(sdk_root, sdk_ver, msvc_full)
    say("=== Build environment prepared (idempotent) ===")


if __name__ == "__main__":
    main()
