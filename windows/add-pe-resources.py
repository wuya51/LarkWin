#!/usr/bin/env python3
"""Inject an application icon and VERSIONINFO into built Ladybird executables.

Why: the native Windows build links plain PE binaries with no RT_ICON /
RT_VERSION resources, so Explorer shows a generic icon and the file
"Properties -> Details" tab is empty. Re-linking is not an option at packaging
time, so we rewrite the .rsrc section in place with the Win32
BeginUpdateResource / UpdateResource / EndUpdateResource API.

Pure stdlib + ctypes. No third-party modules, no Windows SDK tools required,
so anyone cloning the repo can reproduce the package.

Usage:
  python add-pe-resources.py --bin <payload\\bin> --icon <ladybird.ico> \
      --version 1.0.0 --zh-author wuya51 --url https://github.com/wuya51/ladybird
"""

import argparse
import ctypes
import glob
import os
import struct
import sys
from ctypes import wintypes

RT_ICON = 3
RT_GROUP_ICON = 14
RT_VERSION = 16
LANG_NEUTRAL = 0
LANG_EN_US = 0x0409


# --------------------------------------------------------------------------
# Little helpers for the VS_VERSIONINFO binary tree
# --------------------------------------------------------------------------
def pad4(data):
    return data + b"\x00" * ((4 - (len(data) % 4)) % 4)


def wstr(text):
    return text.encode("utf-16le") + b"\x00\x00"


def node(key, value, value_len, value_type, children=b""):
    """One node of the VERSIONINFO tree.

    value_len is in WCHARs for text nodes (wType=1) and in bytes for binary
    nodes (wType=0). wLength counts this node including its children but
    excluding the trailing DWORD padding.
    """
    head = pad4(struct.pack("<HHH", 0, value_len, value_type) + wstr(key))
    body = head + pad4(value) + children
    body = struct.pack("<H", len(body)) + body[2:]
    return pad4(body)


def string_node(key, text):
    value = wstr(text)
    return node(key, value, len(value) // 2, 1)


def fixed_file_info(version):
    parts = (version.split(".") + ["0", "0", "0", "0"])[:4]
    nums = []
    for part in parts:
        try:
            nums.append(int(part))
        except ValueError:
            nums.append(0)
    ms = (nums[0] << 16) | (nums[1] & 0xFFFF)
    ls = (nums[2] << 16) | (nums[3] & 0xFFFF)
    # VS_FIXEDFILEINFO: 13 DWORDs
    return struct.pack(
        "<13I",
        0xFEEF04BD,   # dwSignature
        0x00010000,   # dwStrucVersion
        ms, ls,       # dwFileVersionMS/LS
        ms, ls,       # dwProductVersionMS/LS
        0x0000003F,   # dwFileFlagsMask
        0,            # dwFileFlags
        0x00040004,   # dwFileOS = VOS_NT_WINDOWS32
        1,            # dwFileType = VFT_APP
        0,            # dwFileSubtype
        0, 0,         # dwFileDateMS/LS
    )


def build_version_resource(version, exe_name, company, file_desc,
                           product, copyright_text, zh_author, url):
    strings = [
        ("CompanyName", company),
        ("FileDescription", file_desc),
        ("FileVersion", version),
        ("InternalName", exe_name),
        ("LegalCopyright", copyright_text),
        ("OriginalFilename", exe_name),
        ("ProductName", product),
        ("ProductVersion", version),
        ("Comments", "汉化作者: %s | 原作者: %s | 项目: %s" % (zh_author, company, url)),
        ("ChineseLocalizationAuthor", zh_author),
        ("ProjectURL", url),
        ("BuildDescription", "Windows x64 native build, Simplified Chinese overlay"),
    ]
    children = b"".join(string_node(k, v) for k, v in strings)
    string_table = node("040904b0", b"", 0, 1, children)
    string_file_info = node("StringFileInfo", b"", 0, 1, string_table)

    var = node("Translation", struct.pack("<HH", 0x0409, 0x04B0), 4, 0)
    var_file_info = node("VarFileInfo", b"", 0, 1, var)

    ffi = fixed_file_info(version)
    return node("VS_VERSION_INFO", ffi, len(ffi), 0,
                string_file_info + var_file_info)


# --------------------------------------------------------------------------
# ICO parsing -> RT_ICON / RT_GROUP_ICON
# --------------------------------------------------------------------------
def read_ico(path):
    data = open(path, "rb").read()
    if len(data) < 22 or data[:4] != b"\x00\x00\x01\x00":
        raise ValueError("not a valid .ico file: %s" % path)
    count = struct.unpack_from("<H", data, 4)[0]
    result = []
    for i in range(count):
        off = 6 + i * 16
        w, h, colors, reserved, planes, bpp, size, img_off = \
            struct.unpack_from("<BBBBHHII", data, off)
        image = data[img_off:img_off + size]
        if len(image) != size:
            raise ValueError("truncated icon image #%d" % (i + 1))
        result.append({
            "w": w or 256,
            "h": h or 256,
            "bpp": bpp or 32,
            "planes": planes or 1,
            "data": image,
        })
    return result


def build_group_icon(entries, first_id=1):
    # GRPICONDIR + one GRPICONDIRENTRY per image (14 bytes each)
    out = struct.pack("<HHH", 0, 1, len(entries))
    for i, entry in enumerate(entries):
        out += struct.pack(
            "<BBBBHHIH",
            entry["w"] if entry["w"] < 256 else 0,
            entry["h"] if entry["h"] < 256 else 0,
            0, 0,
            entry["planes"],
            entry["bpp"],
            len(entry["data"]),
            first_id + i,
        )
    return out


# --------------------------------------------------------------------------
# Win32 resource update API
# --------------------------------------------------------------------------
def load_api():
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    k32.BeginUpdateResourceW.argtypes = [wintypes.LPCWSTR, wintypes.BOOL]
    k32.BeginUpdateResourceW.restype = wintypes.HANDLE
    k32.UpdateResourceW.argtypes = [
        wintypes.HANDLE, ctypes.c_void_p, ctypes.c_void_p,
        wintypes.WORD, ctypes.c_void_p, wintypes.DWORD,
    ]
    k32.UpdateResourceW.restype = wintypes.BOOL
    k32.EndUpdateResourceW.argtypes = [wintypes.HANDLE, wintypes.BOOL]
    k32.EndUpdateResourceW.restype = wintypes.BOOL
    return k32


def inject(exe_path, resources, api):
    handle = api.BeginUpdateResourceW(exe_path, False)
    if not handle:
        raise OSError(ctypes.get_last_error(),
                      "BeginUpdateResourceW failed for %s" % exe_path)
    try:
        for res_type, res_id, lang, data in resources:
            buf = ctypes.create_string_buffer(data)
            ok = api.UpdateResourceW(
                handle,
                ctypes.c_void_p(res_type),
                ctypes.c_void_p(res_id),
                lang,
                buf,
                len(data),
            )
            if not ok:
                raise OSError(ctypes.get_last_error(),
                              "UpdateResourceW failed (type=%d id=%d) for %s"
                              % (res_type, res_id, exe_path))
    except Exception:
        api.EndUpdateResourceW(handle, True)  # discard
        raise
    if not api.EndUpdateResourceW(handle, False):
        raise OSError(ctypes.get_last_error(),
                      "EndUpdateResourceW failed for %s" % exe_path)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--bin", required=True, help="directory containing the built .exe files")
    ap.add_argument("--icon", required=True, help=".ico file to embed")
    ap.add_argument("--version", required=True)
    ap.add_argument("--zh-author", default="wuya51")
    ap.add_argument("--url", default="https://github.com/wuya51/ladybird")
    ap.add_argument("--company", default="Ladybird Browser Initiative")
    ap.add_argument("--product", default="Ladybird Browser")
    ap.add_argument("--file-description", default="Ladybird Browser - Windows 简体中文汉化版")
    ap.add_argument("--copyright", default="Copyright (C) Ladybird Browser Initiative")
    ap.add_argument("--only", default="", help="comma-separated exe names; default = all .exe")
    args = ap.parse_args()

    if sys.platform != "win32":
        print("[resources] skipped (not running on Windows)")
        return 0

    entries = read_ico(args.icon)
    group = build_group_icon(entries, first_id=1)

    api = load_api()
    if args.only.strip():
        wanted = set(n.strip().lower() for n in args.only.split(","))
        exes = [p for p in glob.glob(os.path.join(args.bin, "*.exe"))
                if os.path.basename(p).lower() in wanted]
    else:
        exes = sorted(glob.glob(os.path.join(args.bin, "*.exe")))
    if not exes:
        raise SystemExit("[resources] no .exe files found under %s" % args.bin)

    for exe in exes:
        name = os.path.basename(exe)
        resources = [
            (RT_GROUP_ICON, 1, LANG_NEUTRAL, group),
        ]
        for i, entry in enumerate(entries):
            resources.append((RT_ICON, 1 + i, LANG_NEUTRAL, entry["data"]))
        resources.append((
            RT_VERSION, 1, LANG_EN_US,
            build_version_resource(
                args.version, name, args.company, args.file_description,
                args.product, args.copyright, args.zh_author, args.url,
            ),
        ))
        before = os.path.getsize(exe)
        inject(exe, resources, api)
        after = os.path.getsize(exe)
        print("[resources] %s: icon + version injected (%d -> %d bytes)"
              % (name, before, after))
    print("[resources] done: %d executables" % len(exes))
    return 0


if __name__ == "__main__":
    sys.exit(main())
