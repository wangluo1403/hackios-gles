#!/usr/bin/env python3
"""把 ANGLE + EAGLShim 编译出的 GLES 实现打进 Phira.app，让 Phira 用我们的 GLES。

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
__LINKEDIT 偏移。

然后往 Payload/Phira.app/Frameworks/ 放三个文件：

    OpenGLES                              ← 我们的 shim（EAGLContext + re-export）
    libGLESv2.framework/libGLESv2         ← ANGLE 的 GLES 入口
    libEGL.framework/libEGL               ← ANGLE 的 EGL

签名
----
改完二进制后原有签名必然失效。HackiOS 的 trollstorehelper 在安装 IPA 时会做
ad-hoc 重签，所以这里不签；如果走别的安装方式，脚本末尾会提示用 ldid。

权限位
------
Windows 上 os.stat 拿不到可执行位，直接 zipfile.write 会把 phira-main 写成 0666，
装到设备上就起不来。所以 repack 会复用原 IPA 里每个条目的 external_attr，
新加的文件按 0755 写。
"""

import argparse
import os
import plistlib
import shutil
import struct
import sys
import tarfile
import zipfile

OLD_PATH = b"/System/Library/Frameworks/OpenGLES.framework/OpenGLES"
NEW_PATH = b"@executable_path/Frameworks/OpenGLES"

LC_LOAD_DYLIB = 0x0C
LC_LOAD_WEAK_DYLIB = 0x80000018
LC_REEXPORT_DYLIB = 0x8000001F

MH_MAGIC_64 = 0xFEEDFACF

# 新加的可执行文件需要 0755；普通文件 0644
MODE_EXEC = 0o755 << 16
MODE_FILE = 0o644 << 16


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


def list_dylib_refs(binary_path):
    """列出所有 dylib 引用，方便排查“路径变了但引用没匹配上”。"""
    data = open(binary_path, "rb").read()
    if struct.unpack_from("<I", data, 0)[0] != MH_MAGIC_64:
        return []
    ncmds = struct.unpack_from("<I", data, 16)[0]
    off = 32
    out = []
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, off)
        if cmd in (LC_LOAD_DYLIB, LC_LOAD_WEAK_DYLIB, LC_REEXPORT_DYLIB):
            name_off = struct.unpack_from("<I", data, off + 8)[0]
            start = off + name_off
            end = data.index(b"\0", start)
            out.append(data[start:end].decode("utf-8", "replace"))
        off += cmdsize
    return out


def patch_load_dylib(binary_path, old, new):
    """把 LC_LOAD_DYLIB 里的 old 路径原地改成 new。返回改动条数。"""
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


def original_modes(ipa_path):
    """原 IPA 里每个条目的权限位。Windows 上没法从文件系统拿到，只能从 zip 里取。"""
    modes = {}
    with zipfile.ZipFile(ipa_path) as z:
        for info in z.infolist():
            modes[info.filename] = info.external_attr
    return modes


def repack(app_dir, out_ipa, modes):
    payload_root = os.path.dirname(app_dir)
    base = os.path.dirname(payload_root)
    if os.path.exists(out_ipa):
        os.remove(out_ipa)

    exec_names = {"OpenGLES", "libGLESv2", "libEGL"}
    with zipfile.ZipFile(out_ipa, "w", zipfile.ZIP_DEFLATED) as z:
        for root, dirs, files in os.walk(payload_root):
            for name in files:
                full = os.path.join(root, name)
                rel = os.path.relpath(full, base).replace(os.sep, "/")
                if name in exec_names or name == "phira-main":
                    attr = MODE_EXEC
                else:
                    attr = MODE_FILE
                # 原 IPA 里有的条目沿用它的权限位，避免把 +x 丢掉
                if rel in modes:
                    attr = modes[rel]
                zi = zipfile.ZipInfo(rel, date_time=(2026, 12, 11, 0, 0, 0))
                zi.compress_type = zipfile.ZIP_DEFLATED
                zi.external_attr = attr
                with open(full, "rb") as f:
                    z.writestr(zi, f.read())


def install_frameworks(app_dir, frameworks_tar, single_dylib):
    fw_dir = os.path.join(app_dir, "Frameworks")
    os.makedirs(fw_dir, exist_ok=True)

    if frameworks_tar:
        with tarfile.open(frameworks_tar, "r:gz") as tf:
            for member in tf.getmembers():
                # 期望结构：Frameworks/OpenGLES、Frameworks/libGLESv2.framework/...
                if not member.name.startswith("Frameworks/"):
                    continue
                rel = member.name[len("Frameworks/"):]
                if not rel:
                    continue
                if member.issym() or member.islnk():
                    # Windows 上建不了软链，直接跳过（构建时已用 cp -RL 解引用）
                    continue
                if member.isdir():
                    os.makedirs(os.path.join(fw_dir, rel), exist_ok=True)
                    continue
                src = tf.extractfile(member)
                if src is None:
                    continue
                dst = os.path.join(fw_dir, rel)
                os.makedirs(os.path.dirname(dst), exist_ok=True)
                with open(dst, "wb") as out:
                    out.write(src.read())
                print("    %s (%d 字节)" % (rel, os.path.getsize(dst)))
    elif single_dylib:
        target = os.path.join(fw_dir, "OpenGLES")
        shutil.copyfile(single_dylib, target)
        print("    OpenGLES (%d 字节)" % os.path.getsize(target))
    else:
        die("既没给 --frameworks-tar 也没给 --dylib")

    required = [
        "OpenGLES",
        os.path.join("libGLESv2.framework", "libGLESv2"),
        os.path.join("libEGL.framework", "libEGL"),
    ]
    missing = [r for r in required if not os.path.isfile(os.path.join(fw_dir, r))]
    if missing:
        die("Frameworks 里缺少：%s" % ", ".join(missing))


def main():
    ap = argparse.ArgumentParser(description="把自定义 GLES 实现打进 Phira.app")
    ap.add_argument("--ipa", default=r"D:/k90/share/Phira-v0.6.7.ipa")
    ap.add_argument("--frameworks-tar", default=None,
                    help="GitHub Actions 产出的 Frameworks.tgz")
    ap.add_argument("--dylib", default=None,
                    help="只有单个 OpenGLES 动态库时用这个（老接口）")
    ap.add_argument("--out", default=r"D:/k90/share/Phira-gles.ipa")
    ap.add_argument("--work", default=r"D:/k90/tmp/phira-patch")
    ap.add_argument("--keep", action="store_true", help="保留解包目录便于检查")
    args = ap.parse_args()

    if not os.path.isfile(args.ipa):
        die("找不到 IPA: %s" % args.ipa)
    if args.frameworks_tar and not os.path.isfile(args.frameworks_tar):
        die("找不到 %s" % args.frameworks_tar)
    if args.dylib and not os.path.isfile(args.dylib):
        die("找不到 %s" % args.dylib)

    print("[1] 解包 %s" % args.ipa)
    app_dir = unpack(args.ipa, args.work)
    print("    %s" % app_dir)
    modes = original_modes(args.ipa)

    print("[2] 定位主二进制")
    binary, exe_name = find_main_binary(app_dir)
    print("    %s (%d 字节)" % (exe_name, os.path.getsize(binary)))

    print("[3] 改 OpenGLES 引用")
    n = patch_load_dylib(binary, OLD_PATH, NEW_PATH)
    if n == 0:
        refs = list_dylib_refs(binary)
        print("    当前 dylib 引用：")
        for r in refs:
            print("      " + r)
        die("没找到 %s 这条引用 —— 这个 IPA 可能已经改过，或链接方式不同"
            % OLD_PATH.decode())

    print("[4] 放入自定义 GLES 实现")
    install_frameworks(app_dir, args.frameworks_tar, args.dylib)

    stamp = os.path.join(app_dir, "GLES_SHIM_INFO.txt")
    with open(stamp, "w", encoding="utf-8") as f:
        f.write("OpenGLES = gles-shim/EAGLShim.m + ANGLE(Metal backend) re-export\n")
        f.write("替换引用: %s -> %s\n" % (OLD_PATH.decode(), NEW_PATH.decode()))

    print("[5] 重新打包 %s" % args.out)
    repack(app_dir, args.out, modes)
    print("    %d 字节" % os.path.getsize(args.out))

    if not args.keep:
        shutil.rmtree(args.work)

    print()
    print("完成。装到设备：")
    print("  1) 把 %s 拷到手机的 /private/var/tmp/ipa/（trollstorehelper watch 会自己装）" % args.out)
    print("  2) 或者用 TrollStore 直接打开安装")
    print()
    print("如果安装时报签名错误，需要在一台有 ldid 的机器上执行：")
    print("  ldid -S Payload/Phira.app/%s" % exe_name)


if __name__ == "__main__":
    main()
