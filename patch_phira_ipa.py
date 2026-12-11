#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""给 Phira 的 IPA 打上 GLES 桥：主二进制加 LC_LOAD_DYLIB，ANGLE 塞进 Frameworks。

为什么要改二进制而不是继续靠 inject.conf：
  /etc/inject.conf 的注入对平台进程（SpringBoard）有效，但 Phira 是沙盒 App，
  dyld 在 App 进程里对"插入库"的处理和平台进程不同，实测 dylib 被 mmap 后
  构造函数一次都没跑。链接期依赖（LC_LOAD_DYLIB）走的是另一条代码路径，
  不受这个限制。代价是必须重新装 App。

三个 load command 会被就地删除换空间（不移动任何 section 数据）：
  LC_UUID(24) + LC_SOURCE_VERSION(24 里的 16) + LC_ENCRYPTION_INFO_64(24) = 64
正好放得下一条带 40 字节名字区的 LC_LOAD_DYLIB。三者对运行都非必需：
cryptid 本来就是 0，UUID 只用于崩溃报告，SOURCE_VERSION 是版本号。
"""
import os
import shutil
import struct
import sys
import tempfile
import zipfile

DYLIB_NAME = "ag.dylib"
LC_SEGMENT_64 = 0x19
LC_UUID = 0x1B
LC_SOURCE_VERSION = 0x2A
LC_ENCRYPTION_INFO_64 = 0x2C
LC_LOAD_DYLIB = 0xC
DROP = (LC_UUID, LC_SOURCE_VERSION, LC_ENCRYPTION_INFO_64)

LOAD_PATH = "@executable_path/Frameworks/" + DYLIB_NAME


def read_lcs(d):
    magic, = struct.unpack_from("<I", d, 0)
    if magic != 0xFEEDFACF:
        raise SystemExit("不是 64 位小端 Mach-O（magic=%08x）" % magic)
    ncmds, sizeofcmds = struct.unpack_from("<II", d, 16)
    off = 32
    lcs = []
    for _ in range(ncmds):
        cmd, size = struct.unpack_from("<II", d, off)
        if size < 8 or off + size > 32 + sizeofcmds:
            raise SystemExit("load command 越界 cmd=%#x size=%d off=%d" % (cmd, size, off))
        lcs.append((cmd, d[off:off + size]))
        off += size
    if off != 32 + sizeofcmds:
        raise SystemExit("load command 总长对不上 %d != %d" % (off, 32 + sizeofcmds))
    return ncmds, sizeofcmds, lcs


def build_dylib_lc(path):
    name = path.encode() + b"\0"
    name = name + b"\0" * ((4 - len(name) % 4) % 4)
    size = 24 + len(name)
    return struct.pack("<IIIIII", LC_LOAD_DYLIB, size, 24, 2, 0x10000, 0x10000) + name


def patch_macho(path, verbose=True):
    d = bytearray(open(path, "rb").read())
    ncmds, sizeofcmds, lcs = read_lcs(d)

    new_lc = build_dylib_lc(LOAD_PATH)
    dropped = [lc for lc in lcs if lc[0] in DROP]
    if len(dropped) != len(DROP):
        raise SystemExit("要删的 load command 没找全：%s" %
                         [hex(c) for c, _ in lcs if c in DROP])
    freed = sum(len(raw) for _, raw in dropped)
    if freed != len(new_lc):
        raise SystemExit("腾出的空间 %d 与新增 LC %d 不等，拒绝原地改写"
                         % (freed, len(new_lc)))

    if any(lc[0] in (LC_LOAD_DYLIB,) and DYLIB_NAME.encode() in lc[1] for lc in lcs):
        if verbose:
            print("  已经链过 %s，跳过" % DYLIB_NAME)
        return False

    kept = [lc for lc in lcs if lc[0] not in DROP]
    body = b"".join(raw for _, raw in kept) + new_lc
    if len(body) != sizeofcmds:
        raise SystemExit("重排后长度 %d != %d" % (len(body), sizeofcmds))

    struct.pack_into("<I", d, 16, len(kept) + 1)   # ncmds：删掉的 + 新增的那条
    d[32:32 + sizeofcmds] = body

    open(path, "wb").write(d)
    if verbose:
        print("  %s: ncmds %d -> %d，新增 %s" % (os.path.basename(path), ncmds,
                                                 len(kept) + 1, LOAD_PATH))
    return True


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    src = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
        os.path.expanduser("~"), "Downloads", "Phira-v0.6.7.ipa")
    out = sys.argv[2] if len(sys.argv) > 2 else os.path.join(here, "Phira-gles.ipa")

    shim = os.path.join(here, "libannibale-gles.dylib")
    egl = os.path.join(here, "libEGL.dylib")
    gles = os.path.join(here, "libGLESv2.dylib")
    for f in (src, shim, egl, gles):
        if not os.path.isfile(f):
            raise SystemExit("缺文件: %s" % f)

    # 中间目录放系统临时区：解包后的 Phira 有 40 MB 上下，
    # 落在仓库里会被 git add -A 顺手提交进去。
    work = tempfile.mkdtemp(prefix="phira-ipa-")
    print("工作目录 %s" % work)

    print("解包 %s" % os.path.basename(src))
    with zipfile.ZipFile(src) as z:
        names = z.namelist()
        z.extractall(work)

    apps = sorted({"/".join(n.split("/")[:2]) for n in names
                   if n.startswith("Payload/") and n.count("/") >= 2
                   and n.split("/")[1].endswith(".app")})
    if len(apps) != 1:
        raise SystemExit("Payload 下应只有一个 .app，实际 %s" % apps)
    app_rel = apps[0]
    app_dir = os.path.join(work, app_rel.replace("/", os.sep))
    print("主 bundle: %s" % app_rel)

    exe = None
    for n in os.listdir(app_dir):
        p = os.path.join(app_dir, n)
        if os.path.isfile(p) and open(p, "rb").read(4) == b"\xcf\xfa\xed\xfe":
            exe = p
            break
    if exe is None:
        raise SystemExit("找不到主可执行文件")
    print("主可执行文件: %s (%.1f MB)" % (os.path.basename(exe),
                                          os.path.getsize(exe) / 1048576.0))

    print("改 load command")
    changed = patch_macho(exe)

    fw = os.path.join(app_dir, "Frameworks")
    os.makedirs(fw, exist_ok=True)
    for srcf, dstn in ((shim, DYLIB_NAME), (egl, "libEGL.dylib"), (gles, "libGLESv2.dylib")):
        dst = os.path.join(fw, dstn)
        shutil.copy2(srcf, dst)
        print("  Frameworks/%-18s %8.1f KB" % (dstn, os.path.getsize(dst) / 1024.0))

    # 旧签名一定失效，留着只会让安装器在校验阶段失败
    sig = os.path.join(app_dir, "_CodeSignature")
    if os.path.isdir(sig):
        shutil.rmtree(sig)
        print("  已删除旧的 _CodeSignature（安装时重签）")

    # App Store 残留的加密信息目录同样要去掉
    for junk in ("SC_Info",):
        p = os.path.join(app_dir, junk)
        if os.path.isdir(p):
            shutil.rmtree(p)
            print("  已删除 %s" % junk)

    print("重新打包 -> %s" % out)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for root, _, files in os.walk(work):
            for fn in files:
                full = os.path.join(root, fn)
                rel = os.path.relpath(full, work).replace(os.sep, "/")
                z.write(full, rel)
    print("完成: %.1f MB" % (os.path.getsize(out) / 1048576.0))
    print("changed=%s" % changed)
    shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    main()
