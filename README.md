# gles-shim —— 给 HackiOS(K90) 补 OpenGL ES

让 Phira 这类纯 GLES 应用在这台只有 Metal 后端的 HackiOS 上跑起来。

## 问题

HackiOS 的 GPU 只有 Metal 实现：

```
root/lib/libannibalemetal.dylib
root/lib/AnnibaleMetal.bundle/AnnibaleMetal     → Adreno 830 (SM8750)
```

`/System/Library/Frameworks/OpenGLES.framework` 的实现要落到 `GLDriver.bundle`，
而这个驱动不存在，所以 `EAGLContext` 初始化直接返回 nil。Phira 拿不到上下文、
没有 renderbuffer、画面全黑，且**不会报错**（日志里 EAGL/GLES 报错 0 条）。

Phira 的二进制特征（`phira-main`，19,772,352 字节，`cryptid 0`）：

| 符号 | 次数 | 含义 |
|---|---|---|
| `MTLCreateSystemDefaultDevice` / `CAMetalLayer` / `MTLCommandQueue` | 0 | 完全不用 Metal |
| `EAGLContext` | 1（`initWithAPI:`） | 只用 ObjC 运行时创建上下文 |
| `setCurrentContext:` / `presentRenderbuffer:` / `renderbufferStorage:fromDrawable:` | 0 | **不用 EAGL 的显示链路** |
| `glGenFramebuffers` / `glFramebufferRenderbuffer` / `glReadPixels` | 有 | FBO 离屏渲染 + 回读 |
| 静态导入的 `gl*` 入口 | **79 个** | 链接 `OpenGLES.framework/OpenGLES` |

结论：它需要的东西很少——一个能创建成功的 `EAGLContext`，加 79 个 `gl*` 入口。

## 方案

```
Phira (glow, 79 个 gl*)
   ↓
OpenGLES.dylib  ← 本工程产物（单个文件）
   ├─ ANGLE libGLESv2 (静态链入)   GLSL ES → MSL
   ├─ ANGLE libEGL    (静态链入)
   └─ EAGLShim.m                   EAGLContext → EGL(pbuffer, Metal)
   ↓
libannibalemetal.dylib (MTLDevice / MTLCommandQueue / MTLRenderPipelineState …)
   ↓
Adreno 830
```

选 ANGLE 而不是自己写 GLSL 翻译：Phira 的 shader 是 GLSL ES 3.0，翻译到 MSL
是 ANGLE 几十万行的核心工作，自研不现实。

选 pbuffer 而不是 `CAEAGLLayer`：Phira 的 `presentRenderbuffer:` 计数为 0，
它用 FBO + `glReadPixels`，pbuffer 只是让 EGL 有个合法 drawable。这让 shim
完全不需要碰 `CAEAGLLayer` 和交换链。

**不改系统盘**：系统盘是 `boot-ios.img` 里的 ramdisk（= `root.apfs`），每次开机
从 `boot_a` 重新加载，改它要重建镜像（需要 Linux 的 symlink/chmod，本机 WSL 被
安全策略挡着）。所以改成动 App：把 Phira 的

```
/System/Library/Frameworks/OpenGLES.framework/OpenGLES     (54 字符)
```

改写成

```
@executable_path/Frameworks/OpenGLES                       (36 字符)
```

新路径更短，原地覆盖 + 补 `\0` 即可，不新增 load command、不动 `__LINKEDIT`。
`patch_phira.py` 已在 Windows 上验证：改完 `ncmds 34`、load command 遍历偏移
`3168 = 32 + sizeofcmds` 精确对齐、文件大小不变。

## 步骤

### 1. 编译（必须 macOS）

ANGLE 只能用 Xcode 编，本机 Windows 做不了。仓库已经建好：
**https://github.com/wangluo1403/hackios-gles**

**A. 一条命令跑完（推荐）**

```bash
python ci.py all            # 触发 → 等 → 下载 → 打包 IPA
python ci.py status         # 看跑到哪一步
python ci.py logs           # 失败时拉日志
```

`ci.py` 自动从 git credential store 取 token，不需要手工填。

**B. 本地 macOS**

```bash
git clone https://chromium.googlesource.com/chromium/tools/depot_tools.git ~/depot_tools
export PATH="$HOME/depot_tools:$PATH"
bash build-local.sh
```

首次 `gclient sync` 会拉几 GB，编译约 10–20 分钟。

> **踩过的坑**：workflow 原本写 `runs-on: macos-14`，结果是**任务 3 秒内被
> cancelled、一个步骤都不跑**（`conclusion: cancelled`、`steps: 0`、`runner_name: ""`）。
> 原因不是账号权限，而是 **`macos-14` 镜像已被 GitHub 下线**。改 `macos-latest`
> 后立刻正常（当前映射到 `macos-26-arm64`，macOS 26.7.2）。判断方法：
> 同一份 workflow 里 ubuntu 和 macos-latest 都成功、只有 macos-14 被取消，
> 就是标签问题而不是额度问题。

### 2. 打进 IPA（Windows 原生）

```bash
python patch_phira.py \
  --ipa  D:/k90/share/Phira-v0.6.7.ipa \
  --dylib ./OpenGLES.dylib \
  --out  D:/k90/share/Phira-gles.ipa
```

### 3. 安装

拷到手机 `/private/var/tmp/ipa/`（`trollstorehelper watch` 会自动装），
或用 TrollStore 打开。签名由 trollstorehelper 做 ad-hoc 重签。

## 验证

装好后看日志：

```bash
fastboot -s xnuloader oem log
fastboot -s xnuloader get_staged D:/k90/out/gl.log
grep -a "EAGLShim" D:/k90/out/gl.log
```

期望看到：

```
EAGLShim: 用 ANGLE Metal 平台拿到 display
EAGLShim: EGL 1.5 就绪
EAGLShim: 上下文就绪 api=3 ctx=0x… surf=0x…
```

再确认 GPU 真的在干活（`AnnibaleGPU client opened` 后应该出现 Phira 的管线编译）：

```bash
grep -a "annibalemetal\[phira" D:/k90/out/gl.log
```

## 已知风险

1. **ANGLE 要的 Metal 特性可能超出 annibalemetal**。替身声称 `feature profile 4`
   （Apple3 + Common2），而 ANGLE 的 Metal 后端在较新版本里期望 argument buffers
   tier 2。若 `eglCreateContext` 失败，日志会打 `eglCreateContext 失败（err 0x…）`。
   退路：在 `gn args` 里加 `angle_enable_metal=true` 的同时把 ANGLE pin 到较老的
   提交（见 `angle-pin.txt`）。

2. **GLKit 仍指向系统 OpenGLES**。Phira 同时链接了 `GLKit.framework`，它内部若调用
   GL 会走系统的坏实现。Phira 的 GL 调用都是直接 `gl*`（不走 GLKit），所以预期
   无影响；若发现 GLKit 相关崩溃，可把 `GLKit` 的引用也改成我们的库。

3. **性能**。Phira 用 `glReadPixels` 每帧回读，ANGLE 又多一层 GLSL→MSL 翻译，
   帧率不会高。这条链路是"能跑"而非"跑得好"。

## 回退

IPA 是独立文件，装坏了直接装回原版 `Phira-v0.6.7.ipa` 即可，系统盘零改动。

## 文件

| 文件 | 作用 |
|---|---|
| `EAGLShim.m` | EAGLContext / EAGLSharegroup 实现，映射到 ANGLE EGL(pbuffer) |
| `ci.py` | 驱动 GitHub Actions：触发 / 等待 / 下载产物 / 打包 IPA |
| `build-local.sh` | macOS 本地构建 |
| `.github/workflows/build-gles.yml` | CI 构建，含 79 个符号的自检 |
| `patch_phira.py` | Windows 原生改写 Mach-O dylib 引用 + 注入 + 重打包 |
| `angle-pin.txt` | 可选的 ANGLE 提交固定值 |
