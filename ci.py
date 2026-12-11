#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
ci.py —— 驱动 GitHub Actions 编译 ANGLE + EAGLShim，并把产物回收到本地。

为什么要这个脚本：
  ANGLE 只能在 macOS 上编译（需要 Xcode 的 iOS SDK 与 ld64），本机是 Windows。
  所以编译放在 GitHub 的 macOS runner 上，本脚本负责 触发 → 等待 → 下载 →
  改 Phira 的 dylib 引用 → 出 IPA，全流程一条命令。

用法：
  python ci.py trigger          # 手动触发一次构建
  python ci.py status           # 看当前运行状态与最后执行的步骤
  python ci.py logs             # 拉取失败时的完整日志（只打印末尾）
  python ci.py fetch            # 下载产物到当前目录
  python ci.py install          # 装进系统盘目录树并重建 boot-ios.img
  python ci.py all              # trigger + 等待 + fetch + install
  python ci.py all --ipa D:/k90/share/Phira-v0.6.7.ipa

凭据：
  从环境变量 GITHUB_TOKEN 读取；没有则回落到 git credential store
  （`git credential fill`），不需要手工填。
"""

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import time
import zipfile

OWNER = "wangluo1403"
REPO = "hackios-gles"
WORKFLOW = "build-gles.yml"
ARTIFACT = "annibale-gles"
HERE = os.path.dirname(os.path.abspath(__file__))

API = "https://api.github.com"


# --------------------------------------------------------------------------
# 基础设施
# --------------------------------------------------------------------------

def token():
    t = os.environ.get("GITHUB_TOKEN", "").strip()
    if t:
        return t
    try:
        p = subprocess.run(
            ["git", "credential", "fill"],
            input="protocol=https\nhost=github.com\n\n",
            capture_output=True, text=True, timeout=20,
        )
        for line in p.stdout.splitlines():
            if line.startswith("password="):
                return line.split("=", 1)[1].strip()
    except Exception:
        pass
    sys.exit("找不到 GitHub token：设置 GITHUB_TOKEN，或先让 git 记住 github.com 的凭据")


def curl(url, method="GET", data=None, out=None, auth=True, extra=None):
    """用 curl 而不是 urllib：要正确处理代理、302 到对象存储、以及大文件。"""
    cmd = ["curl", "-sS", "-L", "--max-time", "180"]
    if method != "GET":
        cmd += ["-X", method]
    if auth:
        cmd += ["-H", "Authorization: token " + token()]
    cmd += ["-H", "Accept: application/vnd.github+json"]
    if data is not None:
        cmd += ["-H", "Content-Type: application/json", "-d", json.dumps(data)]
    if out:
        cmd += ["-o", out]
    cmd += [url]
    p = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace")
    if out:
        return p.returncode, p.stdout
    return p.stdout


def api_json(path, method="GET", data=None):
    body = curl(API + path, method=method, data=data)
    if not body.strip():
        return {}
    try:
        return json.loads(body)
    except json.JSONDecodeError:
        return {"_raw": body}


def repo_path(suffix):
    return "/repos/%s/%s%s" % (OWNER, REPO, suffix)


# --------------------------------------------------------------------------
# 操作
# --------------------------------------------------------------------------

def workflow_id():
    d = api_json(repo_path("/actions/workflows"))
    for w in d.get("workflows", []):
        if w["path"].endswith(WORKFLOW):
            return w["id"]
    sys.exit("仓库里找不到 %s" % WORKFLOW)


def trigger():
    wid = workflow_id()
    body = curl(
        API + repo_path("/actions/workflows/%d/dispatches" % wid),
        method="POST", data={"ref": "main"},
    )
    print("已触发构建（workflow %d）%s" % (wid, body.strip() or ""))
    time.sleep(4)
    return latest_run()


def latest_run():
    d = api_json(repo_path("/actions/runs?per_page=1"))
    runs = d.get("workflow_runs") or []
    return runs[0] if runs else None


def run_jobs(run_id):
    return api_json(repo_path("/actions/runs/%d/jobs" % run_id)).get("jobs", [])


def show_status(run):
    if not run:
        print("没有运行记录")
        return
    print("run %s  %s / %s  %s" % (run["id"], run["status"], run["conclusion"], run["html_url"]))
    for j in run_jobs(run["id"]):
        print("  job %-6s %s %s  runner=%s" % (j["name"], j["status"], j["conclusion"], j.get("runner_name") or "-"))
        for s in j.get("steps") or []:
            mark = {"success": "OK", "failure": "FAIL", "skipped": "--"}.get(s["conclusion"] or "", "..")
            print("     [%s] %s" % (mark, s["name"]))


def wait_run(run, timeout_min=90, interval=20):
    deadline = time.time() + timeout_min * 60
    last = None
    while time.time() < deadline:
        r = api_json(repo_path("/actions/runs/%d" % run["id"]))
        key = (r.get("status"), r.get("conclusion"))
        if key != last:
            print("[%s] %s / %s" % (time.strftime("%H:%M:%S"), r.get("status"), r.get("conclusion")))
            last = key
        if r.get("status") == "completed":
            show_status(r)
            return r
        time.sleep(interval)
    print("等待超时，仍可在网页查看：%s" % run["html_url"])
    return run


def dump_logs(run_id, tail=200):
    tmp = os.path.join(HERE, "_logs.zip")
    curl(API + repo_path("/actions/runs/%d/logs" % run_id), out=tmp)
    if not os.path.exists(tmp) or os.path.getsize(tmp) < 100:
        print("拿不到日志（运行可能还没结束，或被平台取消）")
        return
    with zipfile.ZipFile(tmp) as z:
        for name in z.namelist():
            if name.endswith("/"):
                continue
            text = z.read(name).decode("utf-8", "replace")
            lines = [l for l in text.splitlines() if l.strip()]
            print("\n===== %s =====" % name)
            for l in lines[-tail:]:
                print(re.sub(r"^\S+Z ", "", l))
    os.remove(tmp)


def fetch_artifact(dest_dir=HERE):
    """下载 CI 产物（libannibale-gles.dylib + annibale-gles.bin）到 dest_dir。"""
    d = api_json(repo_path("/actions/artifacts?per_page=20"))
    arts = [a for a in d.get("artifacts", []) if a["name"] == ARTIFACT and not a.get("expired")]
    if not arts:
        sys.exit("没有可用的产物 %s" % ARTIFACT)
    art = max(arts, key=lambda a: a["created_at"])
    print("产物 id=%s  size=%d  created=%s" % (art["id"], art["size_in_bytes"], art["created_at"]))

    zp = os.path.join(dest_dir, "_artifact.zip")
    curl(API + repo_path("/actions/artifacts/%d/zip" % art["id"]), out=zp, auth=True)

    want = ("libannibale-gles.dylib", "annibale-gles.bin",
            "libEGL.dylib", "libGLESv2.dylib")
    got = {}
    with zipfile.ZipFile(zp) as z:
        for name in z.namelist():
            base = os.path.basename(name)
            if base in want:
                target = os.path.join(dest_dir, base)
                with open(target, "wb") as f:
                    f.write(z.read(name))
                got[base] = os.path.getsize(target)
                print("已保存 %-26s %8d 字节" % (base, got[base]))
    os.remove(zp)

    missing = [w for w in want if w not in got]
    if missing:
        sys.exit("压缩包里缺少 %s" % ", ".join(missing))
    total = sum(got.values())
    print("合计 %d 字节（%.2f MiB），系统盘空闲约 1.14 MiB" % (total, total / 1048576.0))
    return got


def install_system(files=None):
    """把两个产物装进系统盘目录树并重建 boot-ios.img。"""
    cmd = [sys.executable, os.path.join(HERE, "install_into_root.py"),
           "--dylib", os.path.join(HERE, "libannibale-gles.dylib"),
           "--bin", os.path.join(HERE, "annibale-gles.bin")]
    print("执行:", " ".join(cmd))
    p = subprocess.run(cmd)
    if p.returncode != 0:
        sys.exit("装机失败（退出码 %d）" % p.returncode)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("cmd", choices=["trigger", "status", "wait", "logs", "fetch", "install", "all"])
    ap.add_argument("--ipa", default="D:/k90/share/Phira-v0.6.7.ipa")
    ap.add_argument("--out", default=None)
    ap.add_argument("--timeout", type=int, default=90, help="等待分钟数")
    args = ap.parse_args()

    if args.cmd == "trigger":
        show_status(trigger())

    elif args.cmd == "status":
        show_status(latest_run())

    elif args.cmd == "wait":
        r = latest_run()
        if not r:
            sys.exit("还没有运行记录，先 python ci.py trigger")
        wait_run(r, args.timeout)

    elif args.cmd == "logs":
        r = latest_run()
        dump_logs(r["id"])

    elif args.cmd == "fetch":
        fetch_artifact()

    elif args.cmd == "install":
        install_system()

    elif args.cmd == "all":
        r = wait_run(trigger(), args.timeout)
        if r.get("conclusion") != "success":
            print("\n构建未成功，抓日志尾部：")
            dump_logs(r["id"], tail=120)
            sys.exit(1)
        install_system(fetch_artifact())


if __name__ == "__main__":
    main()
