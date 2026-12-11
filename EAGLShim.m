//
// EAGLShim.m — 在 HackiOS(K90) 上补出 OpenGL ES 的 EAGL 上下文层
//
// 背景
// ----
// HackiOS 的 GPU 只有 Metal 实现（/usr/lib/libannibalemetal.dylib +
// AnnibaleMetal.bundle，后端是 Adreno 830）。OpenGL ES 那一层是空的：
// /System/Library/Frameworks/OpenGLES.framework 里的实现要落到 GLDriver.bundle，
// 而这个驱动在 HackiOS 上不存在，EAGLContext 初始化直接返回 nil。
//
// Phira(org.flos.phira) 是纯 GLES 应用：链接 OpenGLES.framework，用 glow 绑定调用
// 79 个 gl* 入口，创建 EAGLContext 后走 FBO 离屏渲染，从不调用
// presentRenderbuffer / renderbufferStorage:fromDrawable:（符号计数均为 0）。
// 所以它需要的东西很少：
//
//   1. 一个能创建成功的 EAGLContext，且创建后 GL 调用立即可用；
//   2. 79 个 gl* 入口（由 ANGLE 的 libGLESv2 提供，本文件不负责）。
//
// 本文件只做第 1 件事：把 EAGLContext 映射到 ANGLE 的 EGL(Metal) 上，用 pbuffer
// 作为占位 drawable。因为 Phira 用 FBO 渲染，pbuffer 的尺寸无意义，取 1x1 即可。
//
// 关键设计
// --------
// * initWithAPI: 内部直接 eglMakeCurrent —— Phira 的二进制里 "setCurrentContext:"
//   字符串出现 0 次，说明它依赖“创建即可用”。Apple 的实现不是这样，但我们必须
//   按调用方的期望工作，否则 GL 调用会落到空上下文上。
// * 类通过 ObjC 运行时注册。把这个 dylib 换名成 OpenGLES 后，只要它被 dlopen，
//   EAGLContext 就自动可见，不需要额外注入。
// * 所有 EGL 入口用 eglGetProcAddress 动态解析，避免对 ANGLE 的 libEGL 产生
//   硬链接依赖（最终产物是单个 dylib，EGL 静态链进来）。
//

#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>   // renderbufferStorage:fromDrawable: 里要用 CALayer
#import <objc/runtime.h>
#include <dlfcn.h>
#include <string.h>

// ---------------------------------------------------------------------------
// EAGL 公开 API 的最小复刻。
//
// 不能 #import <OpenGLES/EAGL.h>：ANGLE 的构建树里没有 iOS 的 OpenGLES 框架头，
// 而且我们要替换的正是这个框架的实现，引入它的声明会让链接期出现自引用。
// 下面这些声明与 iOS SDK 里的 EAGL.h 逐字对应。
// ---------------------------------------------------------------------------

typedef NSUInteger EAGLRenderingAPI;

enum {
    kEAGLRenderingAPIOpenGLES1 = 1,
    kEAGLRenderingAPIOpenGLES2 = 2,
    kEAGLRenderingAPIOpenGLES3 = 3,
};

// EAGLDrawable 协议只声明属性，用不到具体实现；保留定义是为了让
// renderbufferStorage:fromDrawable: 的签名与系统一致。
@protocol EAGLDrawable
@property (copy) NSDictionary *drawableProperties;
@end

// EAGL 的 drawable 属性键。GLKit 和部分引擎会读这两个常量。
NSString *const kEAGLDrawablePropertyRetainedBacking = @"kEAGLDrawablePropertyRetainedBacking";
NSString *const kEAGLDrawablePropertyColorFormat = @"kEAGLDrawablePropertyColorFormat";
NSString *const kEAGLColorFormatRGBA8 = @"kEAGLColorFormatRGBA8";
NSString *const kEAGLColorFormatRGB565 = @"kEAGLColorFormatRGB565";
NSString *const kEAGLColorFormatSRGBA8 = @"kEAGLColorFormatSRGBA8";

// ---------------------------------------------------------------------------
// EGL 的最小声明。只声明我们实际用到的部分，全部经 eglGetProcAddress 解析。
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
#define EGL_PLATFORM_ANGLE_ANGLE 0x3202
#define EGL_PLATFORM_ANGLE_TYPE_ANGLE 0x3203
#define EGL_PLATFORM_ANGLE_TYPE_METAL_ANGLE 0x3489
#define EGL_PLATFORM_ANGLE_DEVICE_TYPE_ANGLE 0x3209
#define EGL_PLATFORM_ANGLE_DEVICE_TYPE_HARDWARE_ANGLE 0x320A
#define EGL_PLATFORM_ANGLE_NATIVE_PLATFORM_TYPE_ANGLE 0x348F

typedef EGLDisplay (*PFN_eglGetPlatformDisplay)(EGLenum, void *, const EGLint *);
typedef EGLDisplay (*PFN_eglGetDisplay)(void *);
typedef EGLBoolean (*PFN_eglInitialize)(EGLDisplay, EGLint *, EGLint *);
typedef EGLBoolean (*PFN_eglChooseConfig)(EGLDisplay, const EGLint *, EGLConfig *, EGLint, EGLint *);
typedef EGLContext (*PFN_eglCreateContext)(EGLDisplay, EGLConfig, EGLContext, const EGLint *);
typedef EGLSurface (*PFN_eglCreatePbufferSurface)(EGLDisplay, EGLConfig, const EGLint *);
typedef EGLBoolean (*PFN_eglMakeCurrent)(EGLDisplay, EGLSurface, EGLSurface, EGLContext);
typedef EGLBoolean (*PFN_eglSwapBuffers)(EGLDisplay, EGLSurface);
typedef EGLBoolean (*PFN_eglDestroySurface)(EGLDisplay, EGLSurface);
typedef EGLBoolean (*PFN_eglDestroyContext)(EGLDisplay, EGLContext);
typedef EGLBoolean (*PFN_eglTerminate)(EGLDisplay);
typedef EGLint (*PFN_eglGetError)(void);
typedef EGLBoolean (*PFN_eglBindAPI)(EGLenum);
typedef void *(*PFN_eglGetProcAddress)(const char *);

#define EGL_OPENGL_ES_API 0x30A0

static struct {
    PFN_eglGetPlatformDisplay eglGetPlatformDisplay;
    PFN_eglGetDisplay eglGetDisplay;
    PFN_eglInitialize eglInitialize;
    PFN_eglChooseConfig eglChooseConfig;
    PFN_eglCreateContext eglCreateContext;
    PFN_eglCreatePbufferSurface eglCreatePbufferSurface;
    PFN_eglMakeCurrent eglMakeCurrent;
    PFN_eglSwapBuffers eglSwapBuffers;
    PFN_eglDestroySurface eglDestroySurface;
    PFN_eglDestroyContext eglDestroyContext;
    PFN_eglTerminate eglTerminate;
    PFN_eglGetError eglGetError;
    PFN_eglBindAPI eglBindAPI;
    PFN_eglGetProcAddress eglGetProcAddress;
    int ready;
} gEGL;

static void *angleHandle(void) {
    // ANGLE 静态链进同一个 dylib 时，符号就在本 image 里（RTLD_DEFAULT 可查到）。
    // 若构建成动态库，则回退到 Frameworks 目录下的 libEGL.dylib。
    static void *h = NULL;
    if (h == NULL) {
        h = dlopen(NULL, RTLD_NOW);
        if (h == NULL) {
            h = dlopen("@executable_path/Frameworks/libEGL.dylib", RTLD_NOW);
        }
    }
    return h;
}

static void *eglSym(const char *name) {
    void *p = NULL;
    if (gEGL.eglGetProcAddress) {
        p = gEGL.eglGetProcAddress(name);
    }
    if (p == NULL) {
        p = dlsym(angleHandle(), name);
    }
    if (p == NULL) {
        p = dlsym(RTLD_DEFAULT, name);
    }
    return p;
}

static int eglLoad(void) {
    if (gEGL.ready) {
        return 1;
    }

    // eglGetProcAddress 自身必须先拿到，后面所有入口都靠它解析。
    gEGL.eglGetProcAddress = (PFN_eglGetProcAddress)dlsym(angleHandle(), "eglGetProcAddress");
    if (gEGL.eglGetProcAddress == NULL) {
        gEGL.eglGetProcAddress = (PFN_eglGetProcAddress)dlsym(RTLD_DEFAULT, "eglGetProcAddress");
    }
    if (gEGL.eglGetProcAddress == NULL) {
        NSLog(@"EAGLShim: 找不到 eglGetProcAddress，ANGLE 未链接进来");
        return 0;
    }

    gEGL.eglGetPlatformDisplay = (PFN_eglGetPlatformDisplay)eglSym("eglGetPlatformDisplay");
    gEGL.eglGetDisplay = (PFN_eglGetDisplay)eglSym("eglGetDisplay");
    gEGL.eglInitialize = (PFN_eglInitialize)eglSym("eglInitialize");
    gEGL.eglChooseConfig = (PFN_eglChooseConfig)eglSym("eglChooseConfig");
    gEGL.eglCreateContext = (PFN_eglCreateContext)eglSym("eglCreateContext");
    gEGL.eglCreatePbufferSurface = (PFN_eglCreatePbufferSurface)eglSym("eglCreatePbufferSurface");
    gEGL.eglMakeCurrent = (PFN_eglMakeCurrent)eglSym("eglMakeCurrent");
    gEGL.eglSwapBuffers = (PFN_eglSwapBuffers)eglSym("eglSwapBuffers");
    gEGL.eglDestroySurface = (PFN_eglDestroySurface)eglSym("eglDestroySurface");
    gEGL.eglDestroyContext = (PFN_eglDestroyContext)eglSym("eglDestroyContext");
    gEGL.eglTerminate = (PFN_eglTerminate)eglSym("eglTerminate");
    gEGL.eglGetError = (PFN_eglGetError)eglSym("eglGetError");
    gEGL.eglBindAPI = (PFN_eglBindAPI)eglSym("eglBindAPI");

    if (gEGL.eglInitialize == NULL || gEGL.eglChooseConfig == NULL ||
        gEGL.eglCreateContext == NULL || gEGL.eglMakeCurrent == NULL) {
        NSLog(@"EAGLShim: EGL 入口不齐（init=%p cfg=%p ctx=%p cur=%p）",
              gEGL.eglInitialize, gEGL.eglChooseConfig, gEGL.eglCreateContext, gEGL.eglMakeCurrent);
        return 0;
    }

    gEGL.ready = 1;
    return 1;
}

// 全局 display 只初始化一次；EGLDisplay 在一个进程里是单例。
static EGLDisplay gDisplay = EGL_NO_DISPLAY;
static EGLConfig gConfig = NULL;

static EGLDisplay angleDisplay(void) {
    if (gDisplay != EGL_NO_DISPLAY) {
        return gDisplay;
    }
    if (!eglLoad()) {
        return EGL_NO_DISPLAY;
    }

    // 首选 ANGLE 的 Metal 平台。annibalemetal 实现了 MTLDevice/MTLCommandQueue/
    // MTLRenderPipelineState/MTLComputePipelineState 等，ANGLE 的 Metal 后端能跑在上面。
    if (gEGL.eglGetPlatformDisplay) {
        EGLint attrs[] = {
            EGL_PLATFORM_ANGLE_TYPE_ANGLE, EGL_PLATFORM_ANGLE_TYPE_METAL_ANGLE,
            EGL_PLATFORM_ANGLE_DEVICE_TYPE_ANGLE, EGL_PLATFORM_ANGLE_DEVICE_TYPE_HARDWARE_ANGLE,
            EGL_NONE
        };
        gDisplay = gEGL.eglGetPlatformDisplay(EGL_PLATFORM_ANGLE_ANGLE, EGL_DEFAULT_DISPLAY, attrs);
        if (gDisplay != EGL_NO_DISPLAY) {
            NSLog(@"EAGLShim: 用 ANGLE Metal 平台拿到 display");
        }
    }

    // 回退：普通 eglGetDisplay（ANGLE 在 iOS 上也能自己选到 Metal）。
    if (gDisplay == EGL_NO_DISPLAY && gEGL.eglGetDisplay) {
        gDisplay = gEGL.eglGetDisplay(EGL_DEFAULT_DISPLAY);
        if (gDisplay != EGL_NO_DISPLAY) {
            NSLog(@"EAGLShim: 回退到 eglGetDisplay");
        }
    }

    if (gDisplay == EGL_NO_DISPLAY) {
        NSLog(@"EAGLShim: 拿不到 EGLDisplay（err 0x%x）", gEGL.eglGetError ? gEGL.eglGetError() : 0);
        return EGL_NO_DISPLAY;
    }

    EGLint major = 0, minor = 0;
    if (!gEGL.eglInitialize(gDisplay, &major, &minor)) {
        NSLog(@"EAGLShim: eglInitialize 失败（err 0x%x）", gEGL.eglGetError ? gEGL.eglGetError() : 0);
        gDisplay = EGL_NO_DISPLAY;
        return EGL_NO_DISPLAY;
    }
    NSLog(@"EAGLShim: EGL %d.%d 就绪", major, minor);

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
        // 有些配置不接受 ES3 位，退回 ES2 再试一次。
        cfgAttrs[3] = EGL_OPENGL_ES2_BIT;
        if (!gEGL.eglChooseConfig(gDisplay, cfgAttrs, &gConfig, 1, &n) || n < 1) {
            NSLog(@"EAGLShim: eglChooseConfig 没有可用配置（err 0x%x）",
                  gEGL.eglGetError ? gEGL.eglGetError() : 0);
            gConfig = NULL;
        }
    }
    return gDisplay;
}

// ---------------------------------------------------------------------------
// EAGLSharegroup —— 只是 context 共享组的句柄，Phira 不直接用，但属性要存在。
// ---------------------------------------------------------------------------

@interface EAGLSharegroup : NSObject
@property (copy) NSString *debugLabel;
@end

@implementation EAGLSharegroup
@end

// ---------------------------------------------------------------------------
// EAGLContext
// ---------------------------------------------------------------------------

@interface EAGLContext : NSObject

@property (readonly) EAGLRenderingAPI API;
@property (readonly) EAGLSharegroup *sharegroup;
@property (copy) NSString *debugLabel;

+ (EAGLContext *)currentContext;
+ (BOOL)setCurrentContext:(EAGLContext *)context;

- (instancetype)initWithAPI:(EAGLRenderingAPI)api;
- (instancetype)initWithAPI:(EAGLRenderingAPI)api sharegroup:(EAGLSharegroup *)sharegroup;
- (BOOL)presentRenderbuffer:(NSUInteger)target;
- (BOOL)renderbufferStorage:(NSUInteger)target fromDrawable:(id<EAGLDrawable>)drawable;

@end

@implementation EAGLContext {
    EGLContext _ctx;
    EGLSurface _surf;
    EAGLSharegroup *_group;
    EAGLRenderingAPI _api;
    int _width;
    int _height;
    BOOL _valid;
}

static __thread EAGLContext *tCurrent = nil;

+ (EAGLContext *)currentContext {
    return tCurrent;
}

+ (BOOL)setCurrentContext:(EAGLContext *)context {
    if (context == nil) {
        if (gEGL.eglMakeCurrent) {
            gEGL.eglMakeCurrent(angleDisplay(), EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        }
        tCurrent = nil;
        return YES;
    }
    if (![context isKindOfClass:[EAGLContext class]] || !context->_valid) {
        return NO;
    }
    if (!gEGL.eglMakeCurrent(angleDisplay(), context->_surf, context->_surf, context->_ctx)) {
        NSLog(@"EAGLShim: eglMakeCurrent 失败（err 0x%x）", gEGL.eglGetError ? gEGL.eglGetError() : 0);
        return NO;
    }
    tCurrent = context;
    return YES;
}

- (instancetype)initWithAPI:(EAGLRenderingAPI)api {
    return [self initWithAPI:api sharegroup:nil];
}

- (instancetype)initWithAPI:(EAGLRenderingAPI)api sharegroup:(EAGLSharegroup *)sharegroup {
    self = [super init];
    if (self == nil) {
        return nil;
    }

    _api = api;
    _group = sharegroup ?: [[EAGLSharegroup alloc] init];
    _width = 1;
    _height = 1;
    _ctx = EGL_NO_CONTEXT;
    _surf = EGL_NO_SURFACE;
    _valid = NO;

    EGLDisplay dpy = angleDisplay();
    if (dpy == EGL_NO_DISPLAY || gConfig == NULL) {
        NSLog(@"EAGLShim: initWithAPI:%lu 拿不到 display/config，上下文不可用", (unsigned long)api);
        return self;  // 返回一个 _valid=NO 的对象；调用方若检查则能发现，不检查就是黑屏
    }

    EGLint ctxAttrs[] = {
        EGL_CONTEXT_CLIENT_VERSION, (api >= kEAGLRenderingAPIOpenGLES3) ? 3 : 2,
        EGL_NONE
    };
    _ctx = gEGL.eglCreateContext(dpy, gConfig, EGL_NO_CONTEXT, ctxAttrs);
    if (_ctx == EGL_NO_CONTEXT) {
        NSLog(@"EAGLShim: eglCreateContext 失败（err 0x%x）", gEGL.eglGetError ? gEGL.eglGetError() : 0);
        return self;
    }

    EGLint pbAttrs[] = { EGL_WIDTH, _width, EGL_HEIGHT, _height, EGL_NONE };
    _surf = gEGL.eglCreatePbufferSurface(dpy, gConfig, pbAttrs);
    if (_surf == EGL_NO_SURFACE) {
        NSLog(@"EAGLShim: eglCreatePbufferSurface 失败（err 0x%x）", gEGL.eglGetError ? gEGL.eglGetError() : 0);
        return self;
    }

    // 立刻 makeCurrent：Phira 的二进制里没有 "setCurrentContext:"，
    // 它假设 initWithAPI: 之后 GL 调用即可用。
    if (!gEGL.eglMakeCurrent(dpy, _surf, _surf, _ctx)) {
        NSLog(@"EAGLShim: 初始化时 eglMakeCurrent 失败（err 0x%x）", gEGL.eglGetError ? gEGL.eglGetError() : 0);
        return self;
    }

    tCurrent = self;
    _valid = YES;

    NSLog(@"EAGLShim: 上下文就绪 api=%lu ctx=%p surf=%p", (unsigned long)api, _ctx, _surf);
    return self;
}

- (EAGLRenderingAPI)API {
    return _api;
}

- (EAGLSharegroup *)sharegroup {
    return _group;
}

- (BOOL)presentRenderbuffer:(NSUInteger)target {
    // Phira 用 FBO + glReadPixels，不走这条路径。若别的引擎调用，pbuffer 上
    // eglSwapBuffers 是合法空操作，返回 YES 让它继续跑。
    if (!_valid) {
        return NO;
    }
    EGLDisplay dpy = angleDisplay();
    if (dpy != EGL_NO_DISPLAY && _surf != EGL_NO_SURFACE && gEGL.eglSwapBuffers) {
        gEGL.eglSwapBuffers(dpy, _surf);
    }
    return YES;
}

- (BOOL)renderbufferStorage:(NSUInteger)target fromDrawable:(id<EAGLDrawable>)drawable {
    // 需要按 drawable 尺寸重建 pbuffer。Phira 不调用；这里实现成“尺寸更新后重建”，
    // 让依赖 CAEAGLLayer 的引擎也能拿到合理尺寸。
    if (!_valid) {
        return NO;
    }

    int w = 1, h = 1;
    if ([drawable isKindOfClass:[CALayer class]]) {
        CALayer *layer = (CALayer *)drawable;
        CGRect b = layer.bounds;
        if (b.size.width >= 1 && b.size.height >= 1) {
            w = (int)b.size.width;
            h = (int)b.size.height;
        }
    }
    if (w == _width && h == _height) {
        return YES;
    }

    EGLDisplay dpy = angleDisplay();
    if (dpy == EGL_NO_DISPLAY || gConfig == NULL) {
        return NO;
    }

    EGLSurface old = _surf;
    EGLint pbAttrs[] = { EGL_WIDTH, w, EGL_HEIGHT, h, EGL_NONE };
    EGLSurface fresh = gEGL.eglCreatePbufferSurface(dpy, gConfig, pbAttrs);
    if (fresh == EGL_NO_SURFACE) {
        return NO;
    }
    if (!gEGL.eglMakeCurrent(dpy, fresh, fresh, _ctx)) {
        if (gEGL.eglDestroySurface) {
            gEGL.eglDestroySurface(dpy, fresh);
        }
        return NO;
    }
    if (old != EGL_NO_SURFACE && gEGL.eglDestroySurface) {
        gEGL.eglDestroySurface(dpy, old);
    }
    _surf = fresh;
    _width = w;
    _height = h;
    NSLog(@"EAGLShim: drawable 尺寸更新为 %dx%d", w, h);
    return YES;
}

- (void)dealloc {
    if (tCurrent == self) {
        tCurrent = nil;
    }
    EGLDisplay dpy = gDisplay;
    if (dpy == EGL_NO_DISPLAY) {
        return;
    }
    if (_surf != EGL_NO_SURFACE && gEGL.eglDestroySurface) {
        gEGL.eglDestroySurface(dpy, _surf);
    }
    if (_ctx != EGL_NO_CONTEXT && gEGL.eglDestroyContext) {
        gEGL.eglDestroyContext(dpy, _ctx);
    }
}

@end

// ---------------------------------------------------------------------------
// 让 GLKit 之类的框架能查到 EAGL 的辅助符号。
// 系统 OpenGLES 框架还导出这几个 C 函数，缺了会让某些引擎在初始化阶段崩。
// ---------------------------------------------------------------------------

void EAGLGetVersion(unsigned int *major, unsigned int *minor) {
    if (major) { *major = 3; }
    if (minor) { *minor = 0; }
}
