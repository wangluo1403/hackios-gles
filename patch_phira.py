#!/usr/bin/env python3
"""把 ANGLE 编译出的 OpenGLES.dylib 打进 Phira.app，让 Phira 用我们的 GLES 实现。

为什么改 App 而不是改系统
------------------------
HackiOS 的系统盘是 boot-ios.img 里的 ramdisk（= root.apfs），每次开机从 boot_a
重新加载，改它就得重建镜像；而重建镜像需要 Linux 的 symlink/chmod，本机 WSL 被
安全策略挡着。改 App 只需要动 Mach-O 里的一条 LC_LOAD_DYLIB 字符串，Windows 原生
就能做。

改什么
------
Phira 的 phira-main 链接了

    /System/Library/Frameworks/OpenGLES.framework/OpenGLES     (54 字符)

把它换成

    @executable_path/Frameworks/OpenGLES                       (36 字符)

新路径更短，直接原地覆盖 + 补 \\0 即可，不需要新增 load command、不需要调整
__LINKEDIT 偏移。然后把这个路径下放我们链接好的 OpenGLES.dylib。

签名
----
改完二进制后原有签名必然失效。HackiOS 的 trollstorehelper 在安装 IPA 时会做
ad-hoc 重签，所以这里不签；如果走别的安装方式，脚本末尾会提示用 ldid。
"""

import argparse
import os
import plistlib
import shutil
import struct
import subprocess
import sys
import zipfile

OLD_PATH = b"/System/Library/Frameworks/OpenGLES.framework/OpenGLES"
NEW_PATH = b"@executable_path/Frameworks/OpenGLES"

LC_LOAD_DYLIB = 0x0C
LC_LOAD_WEAK_DYLIB = 0x80000018
LC_REEXPORT_DYLIB = 0x8000001F

MH_MAGIC_64 = 0xFEEDFACF


def die(msg):
    sys.exit("patch-phira: " + msg)


def find_main_binary(app_dir):
    """App 的主二进制名由 Info.plist 的 CFBundleExecutable 决定，不要硬编码。"""
    plist_path = os.path.join(app_dir, "Info.plist")
    if not os.path.isfile(plist_path):
        die("找不到 %s" % plist_path)
    with open(plist_path, "rb") as f:
        info = plistlib.load(f)
    exe = info.get("CFBundleExecutable")
    if not exe:
        die("Info.plist 里没有 CFBundleExecutable")
    path = os.path.join(app_dir, exe)
    if not os.path.isfile(path):
        die("找不到可执行文件 %s" % path)
    return path, exe


def patch_load_dylib(binary_path, old, new):
    """把 LC_LOAD_DYLIB 里的 old 路径原地改成 new。返回是否改动。"""
    if len(new) > len(old):
        die("新路径比旧路径长，需要重排 load command，本脚本不做这种情况")

    data = bytearray(open(binary_path, "rb").read())
    magic = struct.unpack_from("<I", data, 0)[0]
    if magic != MH_MAGIC_64:
        die("不是 64 位 Mach-O（magic=%#x）" % magic)

    # mach_header_64: magic(0) cputype(4) cpusubtype(8) filetype(12)
    #                 ncmds(16) sizeofcmds(20) flags(24) reserved(28)
    ncmds, sizeofcmds = struct.unpack_from("<II", data, 16)
    off = 32
    changed = 0

    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, off)
        if cmd in (LC_LOAD_DYLIB, LC_LOAD_WEAK_DYLIB, LC_REEXPORT_DYLIB):
            name_off = struct.unpack_from("<I", data, off + 8)[0]
            start = off + name_off
            end = data.index(b"\0", start)
            current = bytes(data[start:end])
            if current == old:
                # cmdsize 不变，只是把字符串换成更短的并补零。
                slot = cmdsize - name_off
                if len(new) + 1 > slot:
                    die("dylib 路径槽位不足：需要 %d，可用 %d" % (len(new) + 1, slot))
                data[start:start + slot] = new + b"\0" * (slot - len(new))
                changed += 1
                print("  改掉一条引用: %s -> %s" % (old.decode(), new.decode()))
        off += cmdsize

    if changed:
        with open(binary_path, "wb") as f:
            f.write(data)
    return changed


def unpack(ipa_path, work_dir):
    if os.path.isdir(work_dir):
        shutil.rmtree(work_dir)
    os.makedirs(work_dir)
    with zipfile.ZipFile(ipa_path) as z:
        z.extractall(work_dir)
    app_dir = os.path.join(work_dir, "Payload")
    apps = [d for d in os.listdir(app_dir) if d.endswith(".app")]
    if len(apps) != 1:
        die("Payload 里应当恰好有一个 .app，实际 %d 个" % len(apps))
    return os.path.join(app_dir, apps[0])


def repack(app_dir, out_ipa):
    payload_root = os.path.dirname(app_dir)
    if os.path.exists(out_ipa):
        os.remove(out_ipa)
    with zipfile.ZipFile(out_ipa, "w", zipfile.ZIP_DEFLATED) as z:
        for root, dirs, files in os.walk(payload_root):
            for name in files:
                full = os.path.join(root, name)
                rel = os.path.relpath(full, os.path.dirname(payload_root))
                # 保留符号链接原样（Phira 里有 Frameworks 的软链时不要解引用）
                z.write(full, rel.replace(os.sep, "/"))


def main():
    ap = argparse.ArgumentParser(description="把自定义 OpenGLES.dylib 打进 Phira.app")
    ap.add_argument("--ipa", default=r"D:/k90/share/Phira-v0.6.7.ipa")
    ap.add_argument("--dylib", default=os.path.join(os.path.dirname(os.path.abspath(__file__)),
                                                    "OpenGLES.dylib"),
                    help="GitHub Actions 产出的 OpenGLES.dylib")
    ap.add_argument("--out", default=r"D:/k90/share/Phira-gles.ipa")
    ap.add_argument("--work", default=r"D:/k90/tmp/phira-patch")
    ap.add_argument("--keep", action="store_true", help="保留解包目录便于检查")
    args = ap.parse_args()

    if not os.path.isfile(args.ipa):
        die("找不到 IPA: %s" % args.ipa)
    if not os.path.isfile(args.dylib):
        die("找不到 %s —— 先从 GitHub Actions 下载产物" % args.dylib)

    print("[1] 解包 %s" % args.ipa)
    app_dir = unpack(args.ipa, args.work)
    print("    %s" % app_dir)

    print("[2] 定位主二进制")
    binary, exe_name = find_main_binary(app_dir)
    print("    %s (%d 字节)" % (exe_name, os.path.getsize(binary)))

    print("[3] 改 OpenGLES 引用")
    n = patch_load_dylib(binary, OLD_PATH, NEW_PATH)
    if n == 0:
        die("没找到 %s 这条引用 —— 这个 IPA 可能已经改过，或链接方式不同"
            % OLD_PATH.decode())

    print("[4] 放入自定义 GLES 实现")
    fw_dir = os.path.join(app_dir, "Frameworks")
    os.makedirs(fw_dir, exist_ok=True)
    target = os.path.join(fw_dir, "OpenGLES")
    shutil.copyfile(args.dylib, target)
    print("    %s (%d 字节)" % (target, os.path.getsize(target)))

    # 记录来源，方便以后核对版本
    stamp = os.path.join(app_dir, "GLES_SHIM_INFO.txt")
    with open(stamp, "w", encoding="utf-8") as f:
        f.write("OpenGLES.dylib 由 gles-shim/EAGLShim.m + ANGLE(Metal backend) 链接而成\n")
        f.write("替换引用: %s -> %s\n" % (OLD_PATH.decode(), NEW_PATH.decode()))

    print("[5] 重新打包 %s" % args.out)
    repack(app_dir, args.out)
    print("    %d 字节" % os.path.getsize(args.out))

    if not args.keep:
        shutil.rmtree(args.work)

    print()
    print("完成。装到设备：")
    print("  1) 把 %s 拷到手机的 /private/var/tmp/ipa/（trollstorehelper watch 会自己装）" % args.out)
    print("  2) 或者用 TrollStore 直接打开安装")
    print()
    print("如果安装时报签名错误，需要在一台有 ldid 的机器上执行：")
    print("  ldid -S %s/Payload/Phira.app/%s" % (os.path.basename(args.work), exe_name))


if __name__ == "__main__":
    main()
