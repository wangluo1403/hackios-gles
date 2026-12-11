#!/usr/bin/env python3
"""把 CI 产物（libannibale-gles.dylib + annibale-gles.bin）装进 root.apfs 并重建 boot-ios.img。

全部在 WSL 内执行（apfs-tool 是 Linux 二进制；/tmp 是 ext4，权限位与软链接都正确）：
  1. apfs-tool census 现有 root.apfs → 整树导出到 /tmp/root-staging
  2. 复制两个 GLES 产物到 staging/lib/
  3. /etc/inject.conf 追加全局 GLES 注入行
     —— 内核按 strncmp(进程名, token, token长度) 前缀匹配，62 个单字母
        token 覆盖所有字母开头的进程名；shim 自己再用
        mainExecutableLinksGLES() 门控，非 GLES 进程构造函数直接返回
  4. mkapfs.py -z --plain fw --blocks 6656 重建 root.apfs（26 MiB，留 5 MiB 余量）
  5. mkstandalone.py 拼 XNUP payload（kernel + 新 ramdisk + flashboot）
  6. reseal-loader-img.py 重封 96 MiB boot-ios.img（含 AVB footer）
  7. 产物拷回 D:\\k90\\out\\boot-ios-gles.img

用法：python install_into_root.py [--dylib ...] [--bin ...] [--blocks N]
"""

import argparse
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
RELEASE = r"C:\Users\ruiru\WorkBuddy\2026-12-11-03-22-22\work\hackios-k90-v0.2.8"
OUT = r"D:\k90\out"
APFS_TOOL = "/mnt/c/Users/ruiru/WorkBuddy/2026-12-11-03-22-22/work/hackios-k90-v0.2.8/hackios-xnu-userland/tools/apfs/prebuilt/apfs-tool-Linux-x86_64"
MKA = "/mnt/c/Users/ruiru/WorkBuddy/2026-12-11-03-22-22/work/hackios-k90-v0.2.8/hackios-xnu-userland/tools/apfs/mkapfs.py"
MKSA = "/mnt/c/Users/ruiru/WorkBuddy/2026-12-11-03-22-22/work/hackios-k90-v0.2.8/hackios-xnu-kernel/xnuloader/mkstandalone.py"
RESEAL = "/mnt/c/Users/ruiru/WorkBuddy/2026-12-11-03-22-22/work/hackios-k90-v0.2.8/hackios-xnu-kernel/tools/reseal-loader-img.py"
KERNEL = "/mnt/c/Users/ruiru/WorkBuddy/2026-12-11-03-22-22/work/hackios-k90-v0.2.8/payload/kernel.bin"
FLASHBOOT = "/mnt/c/Users/ruiru/WorkBuddy/2026-12-11-03-22-22/work/hackios-k90-v0.2.8/payload/flashboot.apfs"
LOADER_SHELL = "/mnt/c/Users/ruiru/WorkBuddy/2026-12-11-03-22-22/work/hackios-k90-v0.2.8/payload/loader-shell.img"

VOLUME = "annibale"
BLOCKS = 6656                # 26 MiB：现用 5053/5467 块，新文件约 +460 块
# 工厂 WiFi MAC（来自原始镜像 cmdline，assemble.py export_wifi_mac 同源）。
# ath12k 固件无内置 MAC，boot-arg 丢了 WiFi 就起不来。
WIFI_MAC = "1c:2a:b0:6b:7e:4c"
# 本轮诊断：只用完整进程名，隔离单字母匹配是否生效/是否引发音频回归。
# （内核 strncmp 前缀匹配语义未在真机证实；字母方案待本轮日志确认后再恢复。）
INJECT_LINE = ("/annibale/lib/libannibale-gles.dylib "
               "SpringBoard phira-main Phira")


def wp(path):
    """Windows 路径 → WSL /mnt 路径"""
    return "/mnt/" + path[0].lower() + path[2:].replace("\\", "/")


WSL_SCRIPT = r'''
set -eu
T="{apfs_tool}"
IMG="{src_img}"
STAGE=/tmp/root-staging
DYLIB="{dylib}"
BIN="{bin}"
OUTD=/mnt/d/k90/out

echo "== 1. 导出整树 =="
rm -rf "$STAGE"; mkdir -p "$STAGE"
"$T" census "$IMG" > /tmp/gles-census.txt 2>/dev/null
while IFS=$'\t' read -r path type mode uid gid size hash; do
    rel="${{path#/}}"
    [ -z "$rel" ] && continue
    m="0${{mode: -4}}"
    if [ "$type" = "4" ]; then
        mkdir -p "$STAGE/$rel"
    elif [ "$type" = "10" ]; then
        mkdir -p "$STAGE/$(dirname "$rel")"
        tgt=$("$T" cat "$IMG" "$rel" 2>/dev/null)
        ln -sfn "$tgt" "$STAGE/$rel"
    else
        mkdir -p "$STAGE/$(dirname "$rel")"
        "$T" cat "$IMG" "$rel" > "$STAGE/$rel"
        chmod "$m" "$STAGE/$rel"
    fi
done < /tmp/gles-census.txt
echo "文件 $(find "$STAGE" -type f | wc -l)  目录 $(find "$STAGE" -type d | wc -l)  软链接 $(find "$STAGE" -type l | wc -l)"

echo "== 2. 复制 GLES 产物 =="
cp "$DYLIB" "$STAGE/lib/libannibale-gles.dylib"
cp "$BIN"   "$STAGE/lib/annibale-gles.bin"
chmod 644 "$STAGE/lib/libannibale-gles.dylib" "$STAGE/lib/annibale-gles.bin"
ls -la "$STAGE/lib/libannibale-gles.dylib" "$STAGE/lib/annibale-gles.bin"

echo "== 3. 更新 inject.conf =="
CONF="$STAGE/etc/inject.conf"
grep -q libannibale-gles.dylib "$CONF" || printf '%s\n' "{inject_line}" >> "$CONF"
echo "conf 共 $(wc -c < "$CONF") 字节（内核 sysctl 缓冲上限 1024）"
[ "$(wc -c < "$CONF")" -le 1024 ] || {{ echo "conf 超过 1024 字节！"; exit 1; }}
tail -1 "$CONF"

echo "== 4. 重建 root.apfs（{blocks} 块）=="
python3 "{mkapfs}" -z --plain fw --blocks {blocks} -o /tmp/root-gles.apfs "{volume}=$STAGE"
"$T" info /tmp/root-gles.apfs

echo "== 5. 完整性抽查 =="
"$T" cat "$IMG" lib/libannibaleair.dylib | sha256sum
"$T" cat /tmp/root-gles.apfs lib/libannibaleair.dylib | sha256sum

echo "== 6. XNUP payload =="
# wifi_mac 必须传：K90 的 ath12k 固件不带 MAC（its address 00:00:00:00:00:00），
# 丢了这个 boot-arg 驱动会 "NO ADDRESS → 下电"，WiFi 直接起不来。
printf '%s\n' "{wifi_mac}" > /tmp/wifi_mac.txt
python3 "{mkstandalone}" --kernel "{kernel}" --ramdisk /tmp/root-gles.apfs \
    --boot-image "{flashboot}" --wifi-mac-file /tmp/wifi_mac.txt \
    -o /tmp/payload-gles.bin --no-lz4
grep -a -o 'wifi_mac=[0-9a-f:]*' /tmp/payload-gles.bin | head -1

echo "== 7. 重封 boot-ios.img =="
python3 "{reseal}" "{loader_shell}" /tmp/payload-gles.bin -o /tmp/boot-ios-gles.img
cp /tmp/root-gles.apfs "$OUTD/root-gles.apfs"
cp /tmp/boot-ios-gles.img "$OUTD/boot-ios-gles.img"
ls -la "$OUTD/root-gles.apfs" "$OUTD/boot-ios-gles.img"
echo "== 完成 =="
'''


def wsl(cmd):
    p = subprocess.run(["wsl", "-e", "bash", "-c", cmd],
                       capture_output=True, text=True)
    print(p.stdout)
    if p.stderr.strip():
        print(p.stderr, file=sys.stderr)
    if p.returncode != 0:
        sys.exit(f"WSL 步骤失败（退出码 {p.returncode}）")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dylib", default=os.path.join(HERE, "libannibale-gles.dylib"))
    ap.add_argument("--bin", default=os.path.join(HERE, "annibale-gles.bin"))
    ap.add_argument("--blocks", type=int, default=BLOCKS)
    args = ap.parse_args()

    for f in (args.dylib, args.bin):
        if not os.path.isfile(f):
            sys.exit(f"缺产物 {f}，先 python ci.py fetch")
    src_img = os.path.join(OUT, "root.apfs")
    if not os.path.isfile(src_img):
        sys.exit(f"缺 {src_img}")

    script = WSL_SCRIPT.format(
        apfs_tool=APFS_TOOL, src_img=wp(src_img),
        dylib=wp(args.dylib), bin=wp(args.bin),
        inject_line=INJECT_LINE, mkapfs=MKA, mkstandalone=MKSA,
        kernel=KERNEL, flashboot=FLASHBOOT, reseal=RESEAL,
        loader_shell=LOADER_SHELL, volume=VOLUME, blocks=args.blocks,
        wifi_mac=WIFI_MAC,
    )
    print("== 开始装机 ==")
    wsl(script)

    boot_new = os.path.getsize(os.path.join(OUT, "boot-ios-gles.img"))
    old = os.path.getsize(os.path.join(OUT, "boot-ios.img"))
    print(f"\nboot-ios-gles.img: {boot_new} 字节   旧 boot-ios.img: {old} 字节")
    if boot_new > 96 * 1024 * 1024:
        sys.exit("超过 96 MiB boot 分区！减小 --blocks 重试")
    print("\n刷机：fastboot 模式下  fastboot flash boot_b D:\\k90\\out\\boot-ios-gles.img")
    print("日志验证：fastboot -s xnuloader oem log && fastboot -s xnuloader get_staged D:\\k90\\out\\gles-boot.log")
    print("关注：'进程 ... 注入' / 'ANGLE' / '上下文就绪' / Phira 是否出画面")


if __name__ == "__main__":
    main()
