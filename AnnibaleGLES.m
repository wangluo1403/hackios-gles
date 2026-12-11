//
// AnnibaleGLES.m — 给 HackiOS(K90) 全局补出 OpenGL ES
//
// 为什么是这个形态
// ----------------
// HackiOS 的 GPU 只有 Metal 后端（libannibalemetal.dylib + AnnibaleMetal.bundle
// → Adreno 830）。/System/Library/Frameworks/OpenGLES.framework 的二进制能加载，
// 但它依赖的 GLDriver.bundle 不存在，所以 EAGLContext 初始化拿不到渲染器，
// 纯 GLES 应用（Phira 等）表现为「窗口建出来了但全黑」。
//
// /System 是真 iOS 的签名只读卷，且 Frameworks 被 dyld shared cache 预映射，
// 往那里 bind mount 会被 cache 绕过。所以本方案不动 /System，而是利用 init 的
// 注入机制：
//
//   /etc/inject.conf  →  init 把换行换成 ';'  →  sysctlbyname("kern.exec_inject")
//                     →  内核在 execve 时把本 dylib 塞进目标进程的镜像列表
//
// 进了进程之后，两件事让 GLES 真正可用：
//
//   1. __interpose 表（interpose_gen.h，79 个入口）
//      dyld 在 bind 阶段把所有对 OpenGLES.framework 里 gl* 的引用重定向到
//      shim_gl*，后者转发到 ANGLE。这是唯一能覆盖「按 library ordinal 两段式
//      绑定」的手段，dlsym/DYLD_INSERT_LIBRARIES 都做不到。
//
//   2. EAGLContext 的方法替换
//      EAGLContext 是 ObjC 类，Phira 通过 objc_getClass + sel_registerName 动态
//      调用，不走符号绑定，所以 interpose 管不到。这里用 class_replaceMethod
//      把 initWithAPI: / setCurrentContext: / presentRenderbuffer: 换成基于
//      ANGLE EGL(pbuffer) 的实现。因为不能给已有类加 ivar，状态放关联对象。
//
// 空间约束
// --------
// boot 分区固定 96 MiB（原厂 boot_a-stock.img 正好 100,663,296 字节），
// root.apfs 只剩约 1.14 MiB 空闲，而 ANGLE 两个 dylib 有 2–3 MB。
// 所以 ANGLE 以 zlib 压缩形式存放（/annibale/lib/annibale-gles.bin），
// 本文件在 constructor 里解压到 /private/var/tmp/annibale-gles/ 再 dlopen。
// 用 /private/var/tmp 而不是 /tmp：install_name 必须和真实路径逐字一致，
// 否则 dyld 会把同一个库当成两个不同镜像。
//

#import <Foundation/Foundation.h>
#include <objc/runtime.h>
#include <objc/message.h>
#include <dlfcn.h>
#include <zlib.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <stdarg.h>
#include <sys/stat.h>
#include <sys/errno.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>

// ---------------------------------------------------------------------------
// GL 类型。不能 #import <OpenGLES/ES3/gl.h>：我们替换的正是那个框架，
// 引入它的头会和 __interpose 的符号声明撞车。
// ---------------------------------------------------------------------------

typedef unsigned int   GLenum;
typedef unsigned char  GLboolean;
typedef unsigned int   GLbitfield;
typedef void           GLvoid;
typedef signed char    GLbyte;
typedef short          GLshort;
typedef int            GLint;
typedef int            GLsizei;
typedef unsigned char  GLubyte;
typedef unsigned short GLushort;
typedef unsigned int   GLuint;
typedef float          GLfloat;
typedef float          GLclampf;
typedef char           GLchar;
typedef long           GLintptr;
typedef long           GLsizeiptr;

// ---------------------------------------------------------------------------
// EAGL 公开 API 的最小复刻（与 iOS SDK 的 EAGL.h 逐字对应）
// ---------------------------------------------------------------------------

typedef NSUInteger EAGLRenderingAPI;

enum {
    kEAGLRenderingAPIOpenGLES1 = 1,
    kEAGLRenderingAPIOpenGLES2 = 2,
    kEAGLRenderingAPIOpenGLES3 = 3,
};

@protocol EAGLDrawable
@property (copy) NSDictionary *drawableProperties;
@end

// 系统 OpenGLES.framework 已经导出这几个常量，我们不能再定义（重复符号），
// 只在需要时用字面量比较。

// ---------------------------------------------------------------------------
// EGL 声明。全部经 dlsym 从 ANGLE 的 libEGL 解析，不产生硬链接依赖。
// ---------------------------------------------------------------------------

typedef void *EGLDisplay;
typedef void *EGLConfig;
typedef void *EGLSurface;
typedef void *EGLContext;
typedef int32_t EGLint;
typedef unsigned int EGLBoolean;
typedef unsigned int EGLenum;

#define EGL_DEFAULT_DISPLAY ((void *)0)
#define EGL_NO_DISPLAY ((EGLDisplay)0)
#define EGL_NO_SURFACE ((EGLSurface)0)
#define EGL_NO_CONTEXT ((EGLContext)0)
#define EGL_TRUE 1
#define EGL_FALSE 0

#define EGL_NONE 0x3038
#define EGL_SUCCESS 0x3000
#define EGL_WIDTH 0x3057
#define EGL_HEIGHT 0x3056
#define EGL_SURFACE_TYPE 0x3033
#define EGL_PBUFFER_BIT 0x0001
#define EGL_RENDERABLE_TYPE 0x3040
#define EGL_OPENGL_ES2_BIT 0x0004
#define EGL_OPENGL_ES3_BIT 0x0040
#define EGL_RED_SIZE 0x3024
#define EGL_GREEN_SIZE 0x3023
#define EGL_BLUE_SIZE 0x3022
#define EGL_ALPHA_SIZE 0x3021
#define EGL_DEPTH_SIZE 0x3025
#define EGL_STENCIL_SIZE 0x3026
#define EGL_CONTEXT_CLIENT_VERSION 0x3098
#define EGL_OPENGL_ES_API 0x30A0
#define EGL_PLATFORM_ANGLE_ANGLE 0x3202
#define EGL_PLATFORM_ANGLE_TYPE_ANGLE 0x3203
#define EGL_PLATFORM_ANGLE_TYPE_METAL_ANGLE 0x3489
#define EGL_PLATFORM_ANGLE_DEVICE_TYPE_ANGLE 0x3209
#define EGL_PLATFORM_ANGLE_DEVICE_TYPE_HARDWARE_ANGLE 0x320A
#define EGL_IOSURFACE_ANGLE 0x3454
#define EGL_IOSURFACE_PLANE_ANGLE 0x345A
#define EGL_TEXTURE_TYPE_ANGLE 0x345B
#define EGL_TEXTURE_INTERNAL_FORMAT_ANGLE 0x345C

typedef EGLDisplay (*PFN_eglGetPlatformDisplay)(EGLenum, void *, const EGLint *);
typedef EGLDisplay (*PFN_eglGetDisplay)(void *);
typedef EGLBoolean (*PFN_eglInitialize)(EGLDisplay, EGLint *, EGLint *);
typedef EGLBoolean (*PFN_eglChooseConfig)(EGLDisplay, const EGLint *, EGLConfig *, EGLint, EGLint *);
typedef EGLContext (*PFN_eglCreateContext)(EGLDisplay, EGLConfig, EGLContext, const EGLint *);
typedef EGLSurface (*PFN_eglCreatePbufferSurface)(EGLDisplay, EGLConfig, const EGLint *);
typedef EGLSurface (*PFN_eglCreatePbufferFromClientBuffer)(EGLDisplay, EGLenum, void *, EGLConfig, const EGLint *);
typedef EGLBoolean (*PFN_eglMakeCurrent)(EGLDisplay, EGLSurface, EGLSurface, EGLContext);
typedef EGLBoolean (*PFN_eglSwapBuffers)(EGLDisplay, EGLSurface);
typedef EGLBoolean (*PFN_eglDestroySurface)(EGLDisplay, EGLSurface);
typedef EGLBoolean (*PFN_eglDestroyContext)(EGLDisplay, EGLContext);
typedef EGLint (*PFN_eglGetError)(void);
typedef EGLBoolean (*PFN_eglBindAPI)(EGLenum);
typedef void *(*PFN_eglGetProcAddress)(const char *);

static struct {
    PFN_eglGetPlatformDisplay eglGetPlatformDisplay;
    PFN_eglGetDisplay eglGetDisplay;
    PFN_eglInitialize eglInitialize;
    PFN_eglChooseConfig eglChooseConfig;
    PFN_eglCreateContext eglCreateContext;
    PFN_eglCreatePbufferSurface eglCreatePbufferSurface;
    PFN_eglCreatePbufferFromClientBuffer eglCreatePbufferFromClientBuffer;
    PFN_eglMakeCurrent eglMakeCurrent;
    PFN_eglSwapBuffers eglSwapBuffers;
    PFN_eglDestroySurface eglDestroySurface;
    PFN_eglDestroyContext eglDestroyContext;
    PFN_eglGetError eglGetError;
    PFN_eglBindAPI eglBindAPI;
    int ready;
} gEGL;

static void *gAngleGLES = NULL;   // libGLESv2 handle
static void *gAngleEGL = NULL;    // libEGL handle

#define GLES_BIN      "/annibale/lib/annibale-gles.bin"

// ---------------------------------------------------------------------------
// 落盘位置必须是本进程能写的地方
//
// /private/var/tmp 是 1777，看上去人人可写，但第三方 App 跑在容器沙盒里，
// file-write* 只放行自己的容器（$HOME）—— 上一轮 status.log 一个字节都没写出来
// 就是这个原因，而不是注入失败。所以目录改成 $HOME/Library/Caches/annibale-gles，
// 沙盒必然放行；取不到 HOME 才退回 /private/var/tmp（对 SpringBoard 这类
// 非沙盒进程仍然有效）。
//
// ANGLE 的两个 dylib 也必须解到这个目录再 dlopen：dlopen 读文件同样受沙盒约束。
// ---------------------------------------------------------------------------
static char gGlesDir[512];
static char gGlesEGL[1152];
static char gGlesGLESv2[1152];
static char gGlesLog[576];
// 日志目录多路：沙盒 App 只有 $HOME 可写，平台进程几条路都行。
// 每条可写的都写一份，任意一条能读回来就够了。
static char gLogDirs[4][512];
static int  gLogDirCount = 0;
// 1 = libEGL/libGLESv2 直接从 app bundle 的 Frameworks 加载（沙盒 App 走这条，
// 因为 /annibale/lib 在容器外，读不到也不需要读）。
static int  gBundleMode = 0;

// 逐级 mkdir（父目录不存在时 mkdir 会 ENOENT）
static void mkdirP(const char *path) {
    char tmp[512];
    size_t n = strlen(path);
    if (n == 0 || n >= sizeof(tmp)) {
        return;
    }
    memcpy(tmp, path, n + 1);
    for (size_t i = 1; i < n; i++) {
        if (tmp[i] == '/') {
            tmp[i] = '\0';
            (void)mkdir(tmp, 0755);
            tmp[i] = '/';
        }
    }
    (void)mkdir(tmp, 0755);
}

static int dirWritable(const char *dir) {
    char probe[576];
    int m = snprintf(probe, sizeof(probe), "%s/.wtest", dir);
    if (m <= 0 || (size_t)m >= sizeof(probe)) {
        return 0;
    }
    int fd = open(probe, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) {
        return 0;
    }
    close(fd);
    unlink(probe);
    return 1;
}

static void glesPaths(void) {
    if (gGlesDir[0] != '\0') {
        return;
    }
    const char *home = getenv("HOME");
    const char *tmp  = getenv("TMPDIR");
    char cand[512];
    for (int i = 0; i < 4 && gLogDirCount < 4; i++) {
        int m = -1;
        if (i == 0 && home != NULL && home[0] == '/') {
            m = snprintf(cand, sizeof(cand), "%s/Library/Caches/annibale-gles", home);
        } else if (i == 1 && tmp != NULL && tmp[0] == '/') {
            m = snprintf(cand, sizeof(cand), "%s/annibale-gles", tmp);
        } else if (i == 2) {
            m = snprintf(cand, sizeof(cand), "/private/var/tmp/annibale-gles");
        } else if (i == 3) {
            m = snprintf(cand, sizeof(cand), "/private/var/tmp/ipa/annibale-gles");
        }
        if (m <= 0 || (size_t)m >= sizeof(cand)) {
            continue;
        }
        mkdirP(cand);
        if (!dirWritable(cand)) {
            continue;
        }
        memcpy(gLogDirs[gLogDirCount], cand, (size_t)m + 1);
        gLogDirCount++;
        if (gGlesDir[0] == '\0') {
            memcpy(gGlesDir, cand, (size_t)m + 1);
        }
    }
    if (gGlesDir[0] == '\0') {
        const char *fb = "/private/var/tmp/annibale-gles";
        memcpy(gGlesDir, fb, strlen(fb) + 1);
    }
    snprintf(gGlesLog, sizeof(gGlesLog), "%s/status.log", gGlesDir);

    // 库的来源分两种进程：
    //   平台进程（SpringBoard 等）—— 非沙盒，直接读 /annibale/lib 下的压缩包解压；
    //   沙盒 App（Phira 等）—— 容器外一律读不到，所以 ANGLE 两个 dylib 预先
    //   放在 App.app/Frameworks 里，这里按可执行文件位置拼绝对路径直接用。
    //   这也是唯一可靠的办法：dlopen 的路径解析同样受沙盒约束。
    char exe[1024];
    uint32_t exeLen = (uint32_t)sizeof(exe);
    if (_NSGetExecutablePath(exe, &exeLen) == 0) {
        char *slash = strrchr(exe, '/');
        if (slash != NULL) {
            *slash = '\0';
            char cand[1152];
            int m = snprintf(cand, sizeof(cand), "%s/Frameworks/libGLESv2.dylib", exe);
            if (m > 0 && (size_t)m < sizeof(cand) && access(cand, R_OK) == 0) {
                snprintf(gGlesEGL, sizeof(gGlesEGL), "%s/Frameworks/libEGL.dylib", exe);
                snprintf(gGlesGLESv2, sizeof(gGlesGLESv2), "%s/Frameworks/libGLESv2.dylib", exe);
                gBundleMode = 1;
                return;
            }
        }
    }

    snprintf(gGlesEGL, sizeof(gGlesEGL), "%s/libEGL.dylib", gGlesDir);
    snprintf(gGlesGLESv2, sizeof(gGlesGLESv2), "%s/libGLESv2.dylib", gGlesDir);
}

// 三条通道一起打：
//   stderr —— 内核日志会以 "say <pid> <name>: ..." 收进 log，主机直接能看，
//             MeloX 这类第三方 App 的日志就是这么出来的，不依赖沙盒；
//   NSLog  —— 平台进程（SpringBoard）走这条；
//   文件   —— 细节多、行数多的时候留给主机拉取。
static void aglog_write(const char *fmt, ...) {
    char buf[1024];
    va_list ap;
    va_start(ap, fmt);
    int n = vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);
    if (n < 0) return;
    if (n > (int)sizeof(buf) - 1) n = (int)sizeof(buf) - 1;
    fprintf(stderr, "[AGLES %d] %s\n", (int)getpid(), buf);
    fflush(stderr);
    NSLog(@"[AGLES] %s", buf);
    glesPaths();
    static int fds[4] = { -2, -2, -2, -2 };
    char line[1152];
    int m = snprintf(line, sizeof(line), "[AGLES %d] %s\n", (int)getpid(), buf);
    if (m <= 0) {
        return;
    }
    for (int i = 0; i < gLogDirCount && i < 4; i++) {
        if (fds[i] == -2) {
            char p[576];
            int k = snprintf(p, sizeof(p), "%s/status.log", gLogDirs[i]);
            fds[i] = (k > 0 && (size_t)k < sizeof(p))
                     ? open(p, O_WRONLY | O_APPEND | O_CREAT, 0644) : -1;
        }
        if (fds[i] >= 0) {
            (void)write(fds[i], line, (size_t)m);
        }
    }
}
#define AGLOG(fmt, ...) aglog_write(fmt, ##__VA_ARGS__)

// ---------------------------------------------------------------------------
// ANGLE 的落盘位置与压缩包布局
//
// bin 格式（小端）：
//   'A''G''L''S'  u32 version
//   u32 len0      zlib(libEGL.dylib)
//   u32 len1      zlib(libGLESv2.dylib)
// 两个流按固定顺序排列，不存文件名 —— 名字由本文件决定，省一点空间。
// ---------------------------------------------------------------------------


static int readWholeFile(const char *path, unsigned char **out, size_t *outLen) {
    FILE *f = fopen(path, "rb");
    if (f == NULL) {
        return 0;
    }
    fseek(f, 0, SEEK_END);
    long n = ftell(f);
    fseek(f, 0, SEEK_SET);
    if (n <= 0) {
        fclose(f);
        return 0;
    }
    unsigned char *buf = malloc((size_t)n);
    if (buf == NULL) {
        fclose(f);
        return 0;
    }
    size_t got = fread(buf, 1, (size_t)n, f);
    fclose(f);
    if (got != (size_t)n) {
        free(buf);
        return 0;
    }
    *out = buf;
    *outLen = (size_t)n;
    return 1;
}

static uint32_t le32(const unsigned char *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

// 解压一段 zlib 流到 destPath。返回 1 成功。
static int inflateTo(const unsigned char *src, size_t srcLen, const char *destPath) {
    z_stream zs;
    memset(&zs, 0, sizeof(zs));
    if (inflateInit(&zs) != Z_OK) {
        return 0;
    }
    zs.next_in = (Bytef *)src;
    zs.avail_in = (uInt)srcLen;

    // 先解到内存（ANGLE 两个库解压后合计几 MB，iOS 进程堆足够）
    size_t cap = 1 << 20;
    unsigned char *buf = malloc(cap);
    if (buf == NULL) {
        inflateEnd(&zs);
        return 0;
    }

    int ok = 0;
    for (;;) {
        if (zs.total_out >= cap) {
            size_t ncap = cap * 2;
            unsigned char *nb = realloc(buf, ncap);
            if (nb == NULL) {
                break;
            }
            buf = nb;
            cap = ncap;
        }
        zs.next_out = buf + zs.total_out;
        zs.avail_out = (uInt)(cap - zs.total_out);
        int r = inflate(&zs, Z_NO_FLUSH);
        if (r == Z_STREAM_END) {
            ok = 1;
            break;
        }
        if (r != Z_OK && r != Z_BUF_ERROR) {
            break;
        }
        if (r == Z_BUF_ERROR && zs.avail_in == 0) {
            break;
        }
    }
    size_t outLen = zs.total_out;
    inflateEnd(&zs);

    if (ok) {
        FILE *f = fopen(destPath, "wb");
        if (f != NULL) {
            size_t w = fwrite(buf, 1, outLen, f);
            fclose(f);
            if (w != outLen) {
                ok = 0;
            } else {
                chmod(destPath, 0755);
            }
        } else {
            ok = 0;
        }
    }
    free(buf);
    return ok;
}

// 把 annibale-gles.bin 解到 /private/var/tmp/annibale-gles/。
// 已存在且大小匹配就跳过（同一次开机里多个进程注入时不重复解压）。
static int unpackAngle(void) {
    // bundle 模式：两个 dylib 已经是实体文件，没有解压这一步
    if (gBundleMode) {
        return 1;
    }
    unsigned char *blob = NULL;
    size_t blobLen = 0;
    if (!readWholeFile(GLES_BIN, &blob, &blobLen)) {
        AGLOG("读不到 %s（errno %d）", GLES_BIN, errno);
        return 0;
    }
    if (blobLen < 12 || memcmp(blob, "AGLS", 4) != 0) {
        AGLOG("压缩包头部不对（%zu 字节）", blobLen);
        free(blob);
        return 0;
    }
    uint32_t ver = le32(blob + 4);
    uint32_t len0 = le32(blob + 8);
    if (ver != 1 || 12 + (size_t)len0 > blobLen) {
        AGLOG("压缩包版本或长度不对 ver=%u len0=%u total=%zu", ver, len0, blobLen);
        free(blob);
        return 0;
    }
    size_t off1 = 12 + (size_t)len0;
    if (off1 + 4 > blobLen) {
        AGLOG("第二个流越界");
        free(blob);
        return 0;
    }
    uint32_t len1 = le32(blob + off1);
    const unsigned char *p0 = blob + 12;
    const unsigned char *p1 = blob + off1 + 4;
    if (off1 + 4 + (size_t)len1 > blobLen) {
        AGLOG("第二个流长度越界 len1=%u", len1);
        free(blob);
        return 0;
    }

    mkdirP(gGlesDir);

    // 快速路径：两个文件都已存在且非空就认为解压过了
    struct stat st;
    if (stat(gGlesEGL, &st) == 0 && st.st_size > 0 &&
        stat(gGlesGLESv2, &st) == 0 && st.st_size > 0) {
        free(blob);
        return 1;
    }

    int ok = inflateTo(p0, len0, gGlesEGL) && inflateTo(p1, len1, gGlesGLESv2);
    free(blob);
    if (!ok) {
        AGLOG("解压失败");
    }
    return ok;
}

// 打开 ANGLE 的两个库并填 EGL 入口。
// RTLD_GLOBAL 是必需的：libGLESv2 依赖 libEGL 里的符号，局部作用域下解析不到。
// ---------------------------------------------------------------------------
// 拦 dlopen：ANGLE 的 libEGL 在运行时自己去 dlopen libGLESv2
//
// 反汇编 libEGL 的入口看得很清楚：
//     eglGetPlatformDisplay:
//         bl   <LoadLib("libGLESv2")>      ; 只在第一次执行，成功才置标志位
//         ldr  x3, [__common + 0x140]      ; 入口函数表
//         br   x3                          ; 尾调用
// 而 LoadLib 自己拼路径（<exedir>/Frameworks/…），拼不中或 dlopen 被拒就返回
// NULL，此时它只往 stderr 打一行 "Error loading EGL entry points" 并把入口表
// 留成全零 —— 接下来每个 egl* 入口都是 "br 0"。因为是尾调用，崩溃栈里连
// libEGL 的帧都不会出现，只看到我们 angleDisplay 的返回地址（已用崩溃日志
// 与反汇编对上）。
//
// 我们自己的 dlopen 明明成功，它自己拼的路径却失败，所以直接把所有提到
// libGLESv2 的请求改写成已验证可用的绝对路径，绕开它的路径推导。
// ---------------------------------------------------------------------------
static void *(*gRealDlopen)(const char *, int) = NULL;

static void *repl_dlopen(const char *path, int mode) {
    if (gRealDlopen == NULL) {
        gRealDlopen = (void *(*)(const char *, int))dlsym(RTLD_NEXT, "dlopen");
    }
    if (gRealDlopen == NULL) {
        return NULL;
    }
    if (path != NULL && gGlesGLESv2[0] != '\0' && strstr(path, "libGLESv2") != NULL) {
        void *h = gRealDlopen(gGlesGLESv2, mode);
        AGLOG("[DLOPEN] \"%s\" -> 改用 %s (h=%p)", path, gGlesGLESv2, h);
        if (h != NULL) {
            return h;
        }
    }
    void *h = gRealDlopen(path, mode);
    if (path != NULL && strstr(path, "libGLES") != NULL) {
        AGLOG("[DLOPEN] \"%s\" mode=%d -> %p", path, mode, h);
    }
    return h;
}

__attribute__((used)) static struct {
    const void *replacement;
    const void *replacee;
} _interpose_dlopen __attribute__((section("__DATA,__interpose"))) = {
    (const void *)repl_dlopen, (const void *)dlopen
};

static int loadAngle(void) {
    if (gAngleGLES != NULL) {
        return 1;
    }
    if (!unpackAngle()) {
        return 0;
    }

    // 顺序很重要：先把 libGLESv2 装进全局命名空间，libEGL 内部再去
    // dlopen 同一个文件时 dyld 直接返回已有 handle，不必重走它的路径推导。
    gAngleGLES = dlopen(gGlesGLESv2, RTLD_NOW | RTLD_GLOBAL);
    if (gAngleGLES == NULL) {
        AGLOG("dlopen libGLESv2 失败: %s", dlerror());
        return 0;
    }
    gAngleEGL = dlopen(gGlesEGL, RTLD_NOW | RTLD_GLOBAL);
    if (gAngleEGL == NULL) {
        AGLOG("dlopen libEGL 失败: %s", dlerror());
        return 0;
    }

    gEGL.eglGetPlatformDisplay = (PFN_eglGetPlatformDisplay)dlsym(gAngleEGL, "eglGetPlatformDisplay");
    gEGL.eglGetDisplay = (PFN_eglGetDisplay)dlsym(gAngleEGL, "eglGetDisplay");
    gEGL.eglInitialize = (PFN_eglInitialize)dlsym(gAngleEGL, "eglInitialize");
    gEGL.eglChooseConfig = (PFN_eglChooseConfig)dlsym(gAngleEGL, "eglChooseConfig");
    gEGL.eglCreateContext = (PFN_eglCreateContext)dlsym(gAngleEGL, "eglCreateContext");
    gEGL.eglCreatePbufferSurface = (PFN_eglCreatePbufferSurface)dlsym(gAngleEGL, "eglCreatePbufferSurface");
    gEGL.eglMakeCurrent = (PFN_eglMakeCurrent)dlsym(gAngleEGL, "eglMakeCurrent");
    gEGL.eglSwapBuffers = (PFN_eglSwapBuffers)dlsym(gAngleEGL, "eglSwapBuffers");
    gEGL.eglDestroySurface = (PFN_eglDestroySurface)dlsym(gAngleEGL, "eglDestroySurface");
    gEGL.eglDestroyContext = (PFN_eglDestroyContext)dlsym(gAngleEGL, "eglDestroyContext");
    gEGL.eglGetError = (PFN_eglGetError)dlsym(gAngleEGL, "eglGetError");
    gEGL.eglBindAPI = (PFN_eglBindAPI)dlsym(gAngleEGL, "eglBindAPI");
    gEGL.eglCreatePbufferFromClientBuffer =
        (PFN_eglCreatePbufferFromClientBuffer)dlsym(gAngleEGL, "eglCreatePbufferFromClientBuffer");

    if (gEGL.eglInitialize == NULL || gEGL.eglChooseConfig == NULL ||
        gEGL.eglCreateContext == NULL || gEGL.eglMakeCurrent == NULL) {
        AGLOG("EGL 入口不齐（init=%p cfg=%p ctx=%p cur=%p）",
              gEGL.eglInitialize, gEGL.eglChooseConfig, gEGL.eglCreateContext, gEGL.eglMakeCurrent);
        return 0;
    }
    // 这一行不能少：angleDisplay() 的第一句就是 if (!gEGL.ready) return。
    // 漏了它会让所有 EGL 路径直接短路，且日志只说"拿不到 display"，
    // 极难定位。
    gEGL.ready = 1;
    AGLOG("ANGLE 已加载（%s）", gGlesGLESv2);
    return 1;
}

// 79 个 GL 入口的转发层与 interpose 表（生成文件）
#include "interpose_gen.h"

// 不在 interpose 表里的两个入口（见 bindGL 注释）
static void   (*p_glRenderbufferStorage)(GLenum, GLenum, GLsizei, GLsizei) = NULL;
static GLenum (*p_glCheckFramebufferStatus)(GLenum) = NULL;

// ---------------------------------------------------------------------------
// IOSurface：把 ANGLE 的画面送到屏幕上的唯一通路
//
// 系统 GLES 在这个移植里是空壳，CAEAGLLayer 拿不到真正的 drawable，所以
// renderbufferStorage:fromDrawable: 无论怎么做都不会有画面。ANGLE 的 Metal
// 后端实现了 EGL_ANGLE_iosurface_client_buffer（已在产物里确认
// IOSurfaceSurfaceMtl.mm 被编进去），于是可以：
//
//   IOSurface( BGRA8 )  →  eglCreatePbufferFromClientBuffer(EGL_IOSURFACE_ANGLE)
//                       →  eglMakeCurrent 的 drawable = framebuffer 0
//                       →  CALayer.contents = IOSurface 直接合成上屏
//
// IOSurface.framework 是私有框架，公共 SDK 里没有 .tbd，只能 dlopen + dlsym。
// ---------------------------------------------------------------------------
typedef struct __IOSurface *IOSurfaceRef;
static IOSurfaceRef (*pIOSurfaceCreate)(CFDictionaryRef) = NULL;
static int (*pIOSurfaceLock)(IOSurfaceRef, uint32_t, uint32_t *) = NULL;
static int (*pIOSurfaceUnlock)(IOSurfaceRef, uint32_t, uint32_t *) = NULL;

static void loadIOSurface(void) {
    if (pIOSurfaceCreate != NULL) {
        return;
    }
    void *h = dlopen("/System/Library/Frameworks/IOSurface.framework/IOSurface",
                     RTLD_NOW | RTLD_GLOBAL);
    if (h == NULL) {
        AGLOG("IOSurface.framework 打不开: %s", dlerror());
        return;
    }
    pIOSurfaceCreate = (IOSurfaceRef (*)(CFDictionaryRef))dlsym(h, "IOSurfaceCreate");
    pIOSurfaceLock = (int (*)(IOSurfaceRef, uint32_t, uint32_t *))dlsym(h, "IOSurfaceLock");
    pIOSurfaceUnlock = (int (*)(IOSurfaceRef, uint32_t, uint32_t *))dlsym(h, "IOSurfaceUnlock");
    AGLOG("IOSurface 入口 create=%p lock=%p", pIOSurfaceCreate, pIOSurfaceLock);
}

static IOSurfaceRef makeSurface(int w, int h) {
    loadIOSurface();
    if (pIOSurfaceCreate == NULL) {
        return NULL;
    }
    CFMutableDictionaryRef d = CFDictionaryCreateMutable(NULL, 0,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    if (d == NULL) {
        return NULL;
    }
#define PUTNUM(key, val)                                                        \
    do {                                                                        \
        CFStringRef k = CFStringCreateWithCString(NULL, key, kCFStringEncodingUTF8); \
        CFNumberRef v = CFNumberCreate(NULL, kCFNumberIntType, &(int){val});     \
        if (k && v) CFDictionarySetValue(d, k, v);                              \
        if (k) CFRelease(k);                                                    \
        if (v) CFRelease(v);                                                    \
    } while (0)
    PUTNUM("IOSurfaceWidth", w);
    PUTNUM("IOSurfaceHeight", h);
    PUTNUM("IOSurfaceBytesPerElement", 4);
    PUTNUM("IOSurfaceBytesPerRow", w * 4);
    PUTNUM("IOSurfacePixelFormat", 0x42475241);   // 'BGRA'
#undef PUTNUM
    IOSurfaceRef s = pIOSurfaceCreate(d);
    CFRelease(d);
    return s;
}

// 填 p_gl* 指针。必须在 app 代码跑之前完成。
static int bindGL(void) {
    if (gAngleGLES == NULL) {
        return 0;
    }
#define BIND(name) p_##name = (__typeof__(p_##name))dlsym(gAngleGLES, #name)
    BIND(glActiveTexture);
    BIND(glAttachShader);
    BIND(glBeginQuery);
    BIND(glBindBuffer);
    BIND(glBindFramebuffer);
    BIND(glBindRenderbuffer);
    BIND(glBindTexture);
    BIND(glBindVertexArray);
    BIND(glBlendEquationSeparate);
    BIND(glBlendFunc);
    BIND(glBlendFuncSeparate);
    BIND(glBlitFramebuffer);
    BIND(glBufferData);
    BIND(glBufferSubData);
    BIND(glClear);
    BIND(glClearColor);
    BIND(glClearDepthf);
    BIND(glClearStencil);
    BIND(glColorMask);
    BIND(glCompileShader);
    BIND(glCopyTexImage2D);
    BIND(glCreateProgram);
    BIND(glCreateShader);
    BIND(glCullFace);
    BIND(glDeleteFramebuffers);
    BIND(glDeleteRenderbuffers);
    BIND(glDeleteTextures);
    BIND(glDepthFunc);
    BIND(glDisable);
    BIND(glDisableVertexAttribArray);
    BIND(glDrawElements);
    BIND(glDrawElementsInstanced);
    BIND(glEnable);
    BIND(glEnableVertexAttribArray);
    BIND(glEndQuery);
    BIND(glFramebufferRenderbuffer);
    BIND(glFramebufferTexture2D);
    BIND(glFrontFace);
    BIND(glGenBuffers);
    BIND(glGenFramebuffers);
    BIND(glGenQueries);
    BIND(glGenRenderbuffers);
    BIND(glGenTextures);
    BIND(glGenVertexArrays);
    BIND(glGenerateMipmap);
    BIND(glGetAttribLocation);
    BIND(glGetError);
    BIND(glGetIntegerv);
    BIND(glGetProgramInfoLog);
    BIND(glGetProgramiv);
    BIND(glGetShaderInfoLog);
    BIND(glGetShaderiv);
    BIND(glGetUniformLocation);
    BIND(glLinkProgram);
    BIND(glPixelStorei);
    BIND(glReadPixels);
    BIND(glRenderbufferStorageMultisample);
    BIND(glScissor);
    BIND(glShaderSource);
    BIND(glStencilFuncSeparate);
    BIND(glStencilMaskSeparate);
    BIND(glStencilOpSeparate);
    BIND(glTexImage2D);
    BIND(glTexParameteri);
    BIND(glTexSubImage2D);
    BIND(glUniform1fv);
    BIND(glUniform1i);
    BIND(glUniform1iv);
    BIND(glUniform2fv);
    BIND(glUniform2iv);
    BIND(glUniform3fv);
    BIND(glUniform3iv);
    BIND(glUniform4fv);
    BIND(glUniform4iv);
    BIND(glUniformMatrix4fv);
    BIND(glUseProgram);
    BIND(glVertexAttribDivisor);
    BIND(glVertexAttribPointer);
    BIND(glViewport);
#undef BIND

    // 这两个不在 __interpose 表里（Phira 没有直接导入 glRenderbufferStorage，
    // 它靠 renderbufferStorage:fromDrawable: 给颜色缓冲分配存储 —— 正是我们要
    // 补上的那一步）。直接从 ANGLE 取地址，不经过 interpose。
    p_glRenderbufferStorage = (void (*)(GLenum, GLenum, GLsizei, GLsizei))
        dlsym(gAngleGLES, "glRenderbufferStorage");
    p_glCheckFramebufferStatus = (GLenum (*)(GLenum))
        dlsym(gAngleGLES, "glCheckFramebufferStatus");
    AGLOG("补入口 rbStorage=%p fbStatus=%p", p_glRenderbufferStorage, p_glCheckFramebufferStatus);

    int missing = 0;
#define COUNT(name) if (p_##name == NULL) { missing++; }
    COUNT(glCreateShader);
    COUNT(glCreateProgram);
    COUNT(glViewport);
    COUNT(glDrawElements);
    COUNT(glTexImage2D);
#undef COUNT
    if (missing) {
        AGLOG("libGLESv2 缺 %d 个关键入口", missing);
        return 0;
    }
    return 1;
}

// ---------------------------------------------------------------------------
// EAGL 上下文
//
// 状态放在关联对象里：系统 EAGLContext 已经有实例变量布局，class_addIvar 在
// 类已注册后不生效，所以不能用 ivar。
// ---------------------------------------------------------------------------

typedef struct {
    EGLContext ctx;
    EGLSurface surf;
    EGLint     api;
    int        width;
    int        height;
    int        valid;
    // 上屏链路（见 IOSurface 段注释）
    void      *ioSurface;      // IOSurfaceRef，__bridge_retained
    void      *displayLayer;   // CALayer 子层，__bridge_retained
    int        onScreen;       // 1 = surf 是 IOSurface 后备的，能上屏
    int        rbLogged;
    int        blitLogged;
    int        presentLogged;
} GLESState;

static const void *kStateKey = &kStateKey;
// __thread 不能持有 __strong（ARC 非平凡所有权）；上下文生命周期由调用方
// 管理，这里只是借来的当前指针，用 __unsafe_unretained。
static __thread __unsafe_unretained id tCurrent = nil;

static GLESState *stateOf(id self) {
    if (self == nil) {
        return NULL;
    }
    NSValue *v = objc_getAssociatedObject(self, kStateKey);
    return (GLESState *)[v pointerValue];
}

static void setStateOf(id self, GLESState *st) {
    if (self == nil) {
        return;
    }
    objc_setAssociatedObject(self, kStateKey,
                             [NSValue valueWithPointer:st],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static EGLDisplay gDisplay = EGL_NO_DISPLAY;
static EGLConfig  gConfig  = NULL;

static EGLDisplay angleDisplay(void) {
    if (gDisplay != EGL_NO_DISPLAY) {
        return gDisplay;
    }
    if (!gEGL.ready) {
        return EGL_NO_DISPLAY;
    }

    if (gEGL.eglGetPlatformDisplay) {
        EGLint attrs[] = {
            EGL_PLATFORM_ANGLE_TYPE_ANGLE, EGL_PLATFORM_ANGLE_TYPE_METAL_ANGLE,
            EGL_PLATFORM_ANGLE_DEVICE_TYPE_ANGLE, EGL_PLATFORM_ANGLE_DEVICE_TYPE_HARDWARE_ANGLE,
            EGL_NONE
        };
        gDisplay = gEGL.eglGetPlatformDisplay(EGL_PLATFORM_ANGLE_ANGLE, EGL_DEFAULT_DISPLAY, attrs);
        if (gDisplay != EGL_NO_DISPLAY) {
            AGLOG("用 ANGLE Metal 平台拿到 display");
        }
    }
    if (gDisplay == EGL_NO_DISPLAY && gEGL.eglGetDisplay) {
        gDisplay = gEGL.eglGetDisplay(EGL_DEFAULT_DISPLAY);
        if (gDisplay != EGL_NO_DISPLAY) {
            AGLOG("回退到 eglGetDisplay");
        }
    }
    if (gDisplay == EGL_NO_DISPLAY) {
        AGLOG("拿不到 EGLDisplay（err 0x%x）", gEGL.eglGetError ? gEGL.eglGetError() : 0);
        return EGL_NO_DISPLAY;
    }

    EGLint major = 0, minor = 0;
    if (!gEGL.eglInitialize(gDisplay, &major, &minor)) {
        AGLOG("eglInitialize 失败（err 0x%x）", gEGL.eglGetError ? gEGL.eglGetError() : 0);
        gDisplay = EGL_NO_DISPLAY;
        return EGL_NO_DISPLAY;
    }
    AGLOG("EGL %d.%d 就绪", major, minor);

    if (gEGL.eglBindAPI) {
        gEGL.eglBindAPI(EGL_OPENGL_ES_API);
    }

    EGLint cfgAttrs[] = {
        EGL_SURFACE_TYPE, EGL_PBUFFER_BIT,
        EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT,
        EGL_RED_SIZE, 8,
        EGL_GREEN_SIZE, 8,
        EGL_BLUE_SIZE, 8,
        EGL_ALPHA_SIZE, 8,
        EGL_DEPTH_SIZE, 24,
        EGL_STENCIL_SIZE, 8,
        EGL_NONE
    };
    EGLint n = 0;
    if (!gEGL.eglChooseConfig(gDisplay, cfgAttrs, &gConfig, 1, &n) || n < 1) {
        cfgAttrs[3] = EGL_OPENGL_ES2_BIT;   // 有些配置不接受 ES3 位
        if (!gEGL.eglChooseConfig(gDisplay, cfgAttrs, &gConfig, 1, &n) || n < 1) {
            AGLOG("eglChooseConfig 无可用配置（err 0x%x）", gEGL.eglGetError ? gEGL.eglGetError() : 0);
            gConfig = NULL;
        }
    }
    return gDisplay;
}

// 建一个 1x1 pbuffer。Phira 走 FBO + glReadPixels，pbuffer 只是 EGL 要求的
// 合法 drawable，尺寸无意义。
static int makeCurrentOn(id self, GLESState *st) {
    if (st == NULL || !st->valid) {
        return 0;
    }
    EGLDisplay dpy = angleDisplay();
    if (dpy == EGL_NO_DISPLAY) {
        return 0;
    }
    if (!gEGL.eglMakeCurrent(dpy, st->surf, st->surf, st->ctx)) {
        AGLOG("eglMakeCurrent 失败（err 0x%x）", gEGL.eglGetError ? gEGL.eglGetError() : 0);
        return 0;
    }
    tCurrent = self;
    return 1;
}

// ---- 替换掉的方法 ----

static id repl_initWithAPI_sharegroup(id self, SEL _cmd, EAGLRenderingAPI api, id group);

static id repl_initWithAPI(id self, SEL _cmd, EAGLRenderingAPI api) {
    // 不调原实现：系统那个会返回 nil（GLDriver 缺失）。改成走 NSObject 的 init，
    // 只完成对象本身的状态初始化，EGL 由我们挂上去。
    // 注意不要再单独调一次 NSObject init —— sharegroup 版本里已经做了，
    // 重复调用在 NSObject 上虽然无害，但对别的父类可能是灾难。
    return repl_initWithAPI_sharegroup(self, _cmd, api, nil);
}

static id repl_initWithAPI_sharegroup(id self, SEL _cmd, EAGLRenderingAPI api, id group) {
    IMP nsoInit = class_getMethodImplementation([NSObject class], @selector(init));
    if (nsoInit) {
        ((id (*)(id, SEL))nsoInit)(self, @selector(init));
    }

    GLESState *st = calloc(1, sizeof(GLESState));
    if (st == NULL) {
        return self;
    }
    st->api = (EGLint)api;
    st->width = 1;
    st->height = 1;
    setStateOf(self, st);

    if (!loadAngle() || !bindGL()) {
        AGLOG("initWithAPI:%lu ANGLE 不可用", (unsigned long)api);
        return self;   // valid=0：调用方检查则能发现，不检查就是黑屏（与改造前一致）
    }

    EGLDisplay dpy = angleDisplay();
    if (dpy == EGL_NO_DISPLAY || gConfig == NULL) {
        AGLOG("initWithAPI:%lu 拿不到 display/config", (unsigned long)api);
        return self;
    }

    EGLint want = (api >= kEAGLRenderingAPIOpenGLES3) ? 3 : 2;
    for (int attempt = 0; attempt < 2 && st->ctx == EGL_NO_CONTEXT; attempt++) {
        EGLint ver = (attempt == 0) ? want : (want == 3 ? 2 : 3);
        EGLint ctxAttrs[] = {
            EGL_CONTEXT_CLIENT_VERSION, ver,
            EGL_NONE
        };
        st->ctx = gEGL.eglCreateContext(dpy, gConfig, EGL_NO_CONTEXT, ctxAttrs);
        if (st->ctx == EGL_NO_CONTEXT) {
            AGLOG("eglCreateContext v%d 失败（err 0x%x）", ver,
                  gEGL.eglGetError ? gEGL.eglGetError() : 0);
        } else {
            AGLOG("上下文就绪 api=%d ctx=%p", ver, st->ctx);
        }
    }
    if (st->ctx == EGL_NO_CONTEXT) {
        return self;
    }

    EGLint pbAttrs[] = { EGL_WIDTH, 1, EGL_HEIGHT, 1, EGL_NONE };
    st->surf = gEGL.eglCreatePbufferSurface(dpy, gConfig, pbAttrs);
    if (st->surf == EGL_NO_SURFACE) {
        AGLOG("eglCreatePbufferSurface 失败（err 0x%x）", gEGL.eglGetError ? gEGL.eglGetError() : 0);
        return self;
    }

    st->valid = 1;

    // 立刻 makeCurrent：Phira 的二进制里 "setCurrentContext:" 出现 0 次，
    // 它假设 initWithAPI: 之后 GL 调用就可用。
    if (!makeCurrentOn(self, st)) {
        st->valid = 0;
        return self;
    }
    AGLOG("上下文就绪 api=%lu ctx=%p", (unsigned long)api, st->ctx);
    return self;
}

static id repl_currentContext(id self, SEL _cmd) {
    return tCurrent;
}

static BOOL repl_setCurrentContext(id self, SEL _cmd, id context) {
    if (context == nil) {
        if (gEGL.eglMakeCurrent && gDisplay != EGL_NO_DISPLAY) {
            gEGL.eglMakeCurrent(gDisplay, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        }
        tCurrent = nil;
        return YES;
    }
    GLESState *st = stateOf(context);
    return makeCurrentOn(context, st) ? YES : NO;
}

// 把 IOSurface 挂到 drawable 上显示。
//
// 不能直接给 CAEAGLLayer 设 contents（它自己管 drawable，会盖掉），所以在它
// 上面加一个等大的子层，contents 就是 IOSurface —— CoreAnimation 支持直接拿
// IOSurface 当 contents，合成器每帧重新采样，不需要每帧拷贝。
//
// QuartzCore 用 NSClassFromString + objc_msgSend 访问，避免为了一个 CALayer
// 去链 -framework QuartzCore（这个 shim 只需要这一个类）。
static void attachDisplayLayer(GLESState *st, id drawable, id surface,
                               int w, int h, CGFloat scale) {
    if (st == NULL || drawable == nil || surface == NULL) {
        return;
    }
    Class CALayerCls = NSClassFromString(@"CALayer");
    if (CALayerCls == nil) {
        AGLOG("没有 CALayer 类，无法上屏");
        return;
    }

    id layer = nil;
    if (st->displayLayer != NULL) {
        layer = (__bridge id)st->displayLayer;
    } else {
        layer = ((id (*)(id, SEL))objc_msgSend)((id)CALayerCls, sel_registerName("layer"));
        if (layer == nil) {
            return;
        }
        st->displayLayer = (void *)CFBridgingRetain(layer);
        // 尺寸用点（frame），contents 是像素，靠 contentsScale 对齐
        CGRect frame;
        frame.origin.x = 0;
        frame.origin.y = 0;
        frame.size.width = (CGFloat)w;
        frame.size.height = (CGFloat)h;
        ((void (*)(id, SEL, CGRect))objc_msgSend)(layer, sel_registerName("setFrame:"), frame);
        ((void (*)(id, SEL, CGFloat))objc_msgSend)(layer, sel_registerName("setContentsScale:"), scale);
        // resize：IOSurface 的像素尺寸 = bounds * scale，和层严丝合缝
        id gravity = @"resize";
        ((void (*)(id, SEL, id))objc_msgSend)(layer, sel_registerName("setContentsGravity:"), gravity);
        ((void (*)(id, SEL, BOOL))objc_msgSend)(layer, sel_registerName("setOpaque:"), YES);
        ((void (*)(id, SEL, id))objc_msgSend)(drawable, sel_registerName("addSublayer:"), layer);
        AGLOG("已挂上显示层 %dx%d @%.1fx（子层数见下一条日志）", w, h, (double)scale);
    }
    ((void (*)(id, SEL, id))objc_msgSend)(layer, sel_registerName("setContents:"), surface);
}

static BOOL repl_presentRenderbuffer(id self, SEL _cmd, NSUInteger target) {
    GLESState *st = stateOf(self);
    if (st == NULL || !st->valid) {
        return NO;
    }
    EGLDisplay dpy = angleDisplay();
    if (dpy == EGL_NO_DISPLAY || st->surf == EGL_NO_SURFACE) {
        return NO;
    }
    // 确保当前上下文就是这个 context（GLKView 每帧都会 present，但 GL 调用
    // 可能来自别的线程/别的 context）
    if (tCurrent != self) {
        (void)makeCurrentOn(self, st);
    }

    // app 通常画在自己的 FBO 里（GLKView 的 color renderbuffer 由我们分配了
    // 普通存储），present 时把它 blit 到 framebuffer 0 —— 也就是 IOSurface
    // 后备的那个 EGLSurface —— 再 swap 上屏。
    if (st->onScreen && p_glGetIntegerv && p_glBlitFramebuffer) {
        GLint cur = 0;
        p_glGetIntegerv(0x8CA6 /* GL_DRAW_FRAMEBUFFER_BINDING */, &cur);
        if (cur != 0) {
            p_glBindFramebuffer(0x8CA8 /* GL_READ_FRAMEBUFFER */, (GLuint)cur);
            p_glBindFramebuffer(0x8CA9 /* GL_DRAW_FRAMEBUFFER */, 0);
            p_glBlitFramebuffer(0, 0, st->width, st->height,
                                0, 0, st->width, st->height,
                                0x4000 /* GL_COLOR_BUFFER_BIT */, 0x2600 /* GL_NEAREST */);
            p_glBindFramebuffer(0x8D40 /* GL_FRAMEBUFFER */, (GLuint)cur);
            if (!st->blitLogged) {
                st->blitLogged = 1;
                AGLOG("present: 从 FBO %d blit 到 IOSurface %dx%d", cur, st->width, st->height);
            }
        }
    }
    if (gEGL.eglSwapBuffers) {
        gEGL.eglSwapBuffers(dpy, st->surf);
    }
    if (st->displayLayer != NULL) {
        // 内容是 IOSurface，合成器每帧都会重新采样；重新赋值一次让
        // CoreAnimation 提交新事务，否则画面会停在第一帧。
        id layer = (__bridge id)st->displayLayer;
        ((void (*)(id, SEL, id))objc_msgSend)(layer, sel_registerName("setContents:"),
                                              (__bridge id)st->ioSurface);
    }
    if (!st->presentLogged) {
        st->presentLogged = 1;
        AGLOG("present 首次完成 onScreen=%d", st->onScreen);
    }
    return YES;
}

static BOOL repl_renderbufferStorage(id self, SEL _cmd, NSUInteger target, id drawable) {
    GLESState *st = stateOf(self);
    if (st == NULL || !st->valid) {
        return NO;
    }

    int w = 1, h = 1;
    CGFloat scale = 1.0;
    // 用 respondsToSelector 取 bounds，避免硬依赖 QuartzCore 的 CALayer 类型
    if ([drawable respondsToSelector:@selector(bounds)]) {
        CGRect b = ((CGRect (*)(id, SEL))objc_msgSend)(drawable, @selector(bounds));
        if (b.size.width >= 1 && b.size.height >= 1) {
            w = (int)b.size.width;
            h = (int)b.size.height;
        }
    }
    if ([drawable respondsToSelector:@selector(contentsScale)]) {
        CGFloat s = ((CGFloat (*)(id, SEL))objc_msgSend)(drawable, @selector(contentsScale));
        if (s >= 1.0 && s <= 4.0) {
            scale = s;
        }
    }
    int pw = (int)(w * scale + 0.5), ph = (int)(h * scale + 0.5);

    EGLDisplay dpy = angleDisplay();
    if (dpy == EGL_NO_DISPLAY || gConfig == NULL) {
        AGLOG("renderbufferStorage: 没有 display/config");
        return NO;
    }
    // 下一步要给「当前绑定的 renderbuffer」分配存储，必须先让本 context 当前，
    // 否则 glRenderbufferStorage 会落到别人的 context 上。
    if (tCurrent != self && !makeCurrentOn(self, st)) {
        AGLOG("renderbufferStorage: makeCurrent 失败");
        return NO;
    }

    // ---- 1. 先把 app 当前绑定的 renderbuffer 变成真的有存储 ----
    // EAGL 的语义：这个调用是给「当前绑定的 renderbuffer」分配 drawable 存储。
    // 系统 GLES 是空壳，我们自己补：按 drawable 尺寸分配一张 RGBA8。
    // 少了这一步，GLKView 的 FBO 就是 incomplete，所有 draw 被丢弃 → 黑屏。
    if (p_glRenderbufferStorage != NULL) {
        p_glRenderbufferStorage(0x8D41 /* GL_RENDERBUFFER */, 0x8058 /* GL_RGBA8 */,
                                (GLsizei)pw, (GLsizei)ph);
        if (p_glCheckFramebufferStatus != NULL) {
            GLenum s = p_glCheckFramebufferStatus(0x8D40 /* GL_FRAMEBUFFER */);
            if (!st->rbLogged) {
                st->rbLogged = 1;
                AGLOG("renderbufferStorage: 分配 %dx%d（scale %.1f），FBO 状态 0x%x",
                      pw, ph, (double)scale, s);
            }
        }
    }

    // ---- 2. 换一个能上屏的 drawable ----
    EGLSurface fresh = EGL_NO_SURFACE;
    void *ios = NULL;
    if (gEGL.eglCreatePbufferFromClientBuffer != NULL) {
        ios = makeSurface(pw, ph);
        if (ios != NULL) {
            EGLint attrs[] = {
                EGL_WIDTH, pw,
                EGL_HEIGHT, ph,
                EGL_IOSURFACE_PLANE_ANGLE, 0,
                EGL_TEXTURE_TYPE_ANGLE, 0x0DE1 /* GL_TEXTURE_2D */,
                EGL_TEXTURE_INTERNAL_FORMAT_ANGLE, 0x93A1 /* GL_BGRA8_EXT */,
                EGL_NONE
            };
            fresh = gEGL.eglCreatePbufferFromClientBuffer(
                dpy, EGL_IOSURFACE_ANGLE, ios, gConfig, attrs);
            if (fresh == EGL_NO_SURFACE) {
                AGLOG("IOSurface 表面创建失败（err 0x%x），回退普通 pbuffer",
                      gEGL.eglGetError ? gEGL.eglGetError() : 0);
                CFRelease((CFTypeRef)ios);
                ios = NULL;
            }
        }
    }
    if (fresh == EGL_NO_SURFACE) {
        EGLint pbAttrs[] = { EGL_WIDTH, pw, EGL_HEIGHT, ph, EGL_NONE };
        fresh = gEGL.eglCreatePbufferSurface(dpy, gConfig, pbAttrs);
        if (fresh == EGL_NO_SURFACE) {
            AGLOG("pbuffer 也建不出来（err 0x%x）",
                  gEGL.eglGetError ? gEGL.eglGetError() : 0);
            return NO;
        }
    }
    if (!gEGL.eglMakeCurrent(dpy, fresh, fresh, st->ctx)) {
        AGLOG("新表面 makeCurrent 失败（err 0x%x）",
              gEGL.eglGetError ? gEGL.eglGetError() : 0);
        if (gEGL.eglDestroySurface) {
            gEGL.eglDestroySurface(dpy, fresh);
        }
        if (ios != NULL) {
            CFRelease((CFTypeRef)ios);
        }
        return NO;
    }
    if (st->surf != EGL_NO_SURFACE && gEGL.eglDestroySurface) {
        gEGL.eglDestroySurface(dpy, st->surf);
    }
    st->surf = fresh;
    st->width = pw;
    st->height = ph;
    st->onScreen = (ios != NULL);

    if (ios != NULL) {
        if (st->ioSurface != NULL) {
            CFRelease((CFTypeRef)st->ioSurface);
        }
        st->ioSurface = (void *)ios;      // 持有这份 +1 引用，resize/dealloc 时 CFRelease
        attachDisplayLayer(st, drawable, (__bridge id)ios, w, h, scale);
    }
    AGLOG("drawable 尺寸更新为 %dx%d onScreen=%d", pw, ph, st->onScreen);
    return YES;
}

static void repl_dealloc(id self, SEL _cmd) {
    GLESState *st = stateOf(self);
    if (st != NULL) {
        if (tCurrent == self) {
            tCurrent = nil;
        }
        if (gDisplay != EGL_NO_DISPLAY) {
            if (st->surf != EGL_NO_SURFACE && gEGL.eglDestroySurface) {
                gEGL.eglDestroySurface(gDisplay, st->surf);
            }
            if (st->ctx != EGL_NO_CONTEXT && gEGL.eglDestroyContext) {
                gEGL.eglDestroyContext(gDisplay, st->ctx);
            }
        }
        if (st->ioSurface != NULL) {
            CFRelease((CFTypeRef)st->ioSurface);
        }
        if (st->displayLayer != NULL) {
            // __bridge_transfer 把 +1 的所有权交给 ARC，出作用域即释放
            id l = (__bridge_transfer id)st->displayLayer;
            (void)l;
        }
        free(st);
        setStateOf(self, NULL);
    }
    // 交回系统实现，让它完成真正的对象销毁
    struct objc_super sup = { self, class_getSuperclass(object_getClass(self)) };
    ((void (*)(struct objc_super *, SEL))objc_msgSendSuper)(&sup, _cmd);
}

static void swizzleEAGL(void) {
    Class cls = objc_getClass("EAGLContext");
    if (cls == NULL) {
        AGLOG("系统里没有 EAGLContext 类，跳过 swizzle");
        return;
    }

    int n = 0;
#define SWAP(selName, fn)                                                    \
    do {                                                                     \
        Method m = class_getInstanceMethod(cls, sel_registerName(selName));  \
        if (m != NULL) { method_setImplementation(m, (IMP)fn); n++; }         \
    } while (0)

    SWAP("initWithAPI:", repl_initWithAPI);
    SWAP("initWithAPI:sharegroup:", repl_initWithAPI_sharegroup);
    SWAP("presentRenderbuffer:", repl_presentRenderbuffer);
    SWAP("renderbufferStorage:fromDrawable:", repl_renderbufferStorage);
    SWAP("dealloc", repl_dealloc);
#undef SWAP

    // 类方法单独处理
    Method cur = class_getClassMethod(cls, sel_registerName("currentContext"));
    if (cur != NULL) {
        method_setImplementation(cur, (IMP)repl_currentContext);
        n++;
    }
    Method setCur = class_getClassMethod(cls, sel_registerName("setCurrentContext:"));
    if (setCur != NULL) {
        method_setImplementation(setCur, (IMP)repl_setCurrentContext);
        n++;
    }

    AGLOG("EAGLContext 替换了 %d 个方法", n);
}

// ---------------------------------------------------------------------------
// 入口。用 constructor 而不是 +load：+load 需要一个类，而这里没有类。
// dyld 会在 app 的 main 之前调用它，所以 p_gl* 一定在 app 第一次调 GL 前就绪。
// ---------------------------------------------------------------------------

// 判断"本进程是否真的用 GLES"。
//
// 不能用 dlopen(OpenGLES, RTLD_NOLOAD) 判断：本 shim 自己就链了
// OpenGLES.framework（__interpose 的 orig 项需要它的符号地址），所以每个被
// 注入的进程里 OpenGLES 一定已加载，那个判断永远为真，等于没有门。
//
// 正确做法：只看主可执行文件自己的 load command。shim 的依赖不计入，因为它
// 不是主镜像。
static int mainExecutableLinksGLES(void) {
    const struct mach_header_64 *h =
        (const struct mach_header_64 *)_dyld_get_image_header(0);
    if (h == NULL || h->magic != MH_MAGIC_64) {
        return 0;
    }

    const char *p = (const char *)(h + 1);
    for (uint32_t i = 0; i < h->ncmds; i++) {
        const struct load_command *lc = (const struct load_command *)p;
        if (lc->cmdsize < sizeof(struct load_command)) {
            return 0;                       // 结构坏了，保守放弃
        }
        // LC_LOAD_DYLIB(0xC) / LC_LOAD_WEAK_DYLIB(0x80000018) / LC_REEXPORT(0x8000001F)
        if (lc->cmd == 0xC || lc->cmd == 0x80000018 || lc->cmd == 0x8000001F) {
            const char *name = p + sizeof(struct dylib_command);
            // 命中 "OpenGLES" 或 "libGLESv2" 都算
            if (strstr(name, "OpenGLES") != NULL || strstr(name, "libGLESv2") != NULL) {
                return 1;
            }
        }
        p += lc->cmdsize;
    }
    return 0;
}

__attribute__((constructor))
static void annibaleGLESInit(void) {
    // 无条件打点：先证明 dylib 被注入了（若连这行都没有，是内核注入/加载问题，
    // 与门控无关）。只注入少数命名进程时日志量可忽略。
    AGLOG("load probe in %s pid=%d", getprogname(), (int)getpid());

    // 同一个进程里只允许一份 shim 生效。
    // App 可能同时被两条路加载：inject.conf 指向系统卷的 libannibale-gles.dylib，
    // 主二进制里又链了 bundle 内的 ag.dylib —— 路径不同，dyld 不会去重，
    // 于是两套 interpose 表互相覆盖，行为随机。用 pid 标记文件把第二份挡掉。
    glesPaths();

    // 把 stderr 接到日志文件：沙盒 App 的 stderr 是 /dev/null，而 ANGLE 的
    // 加载失败、EGL 错误全靠 fprintf(stderr) 汇报，看不见就只能靠猜。
    // 必须在 loadAngle 之前做。
    if (gLogDirCount > 0) {
        char ep[576];
        int k = snprintf(ep, sizeof(ep), "%s/stderr.log", gLogDirs[0]);
        if (k > 0 && (size_t)k < sizeof(ep)) {
            int fd = open(ep, O_WRONLY | O_APPEND | O_CREAT, 0644);
            if (fd >= 0) {
                (void)dup2(fd, STDERR_FILENO);
                close(fd);
            }
        }
    }

    if (gGlesDir[0] != '\0') {
        char mark[640];
        snprintf(mark, sizeof(mark), "%s/.inst-%d", gGlesDir, (int)getpid());
        int fd = open(mark, O_CREAT | O_EXCL | O_WRONLY, 0644);
        if (fd < 0) {
            AGLOG("本进程已有 shim 实例，跳过第二份");
            return;
        }
        close(fd);
    }

    // 只有真正用 GLES 的进程才值得付解压的代价。注入是全局的（inject.conf），
    // 但绝大多数进程根本不碰 GL，不能让它为一次 50 ms 的解压买单。
    if (!mainExecutableLinksGLES()) {
        AGLOG("gate=0 skip %s", getprogname());
        return;
    }

    AGLOG("shim r8 构建于 %s %s 进程 %s bundle=%d logs=%d dir=%s", __DATE__, __TIME__,
          getprogname(), gBundleMode, gLogDirCount, gGlesDir);
    if (!loadAngle()) {
        AGLOG("ANGLE 不可用，GLES 保持原样（应用会黑屏）");
        return;
    }
    bindGL();
    swizzleEAGL();
    AGLOG("完成");
}
