#!/usr/bin/env bash
# 在 macOS 上本地构建 OpenGLES.dylib（等价于 .github/workflows/build-gles.yml）。
#
# 前置：Xcode 命令行工具、depot_tools 在 PATH 里。
#   git clone https://chromium.googlesource.com/chromium/tools/depot_tools.git ~/depot_tools
#   export PATH="$HOME/depot_tools:$PATH"
#
# 用法：
#   bash build-local.sh [ANGLE 源码目录，默认 ~/angle]
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ANGLE="${1:-$HOME/angle}"
OUT="$HERE/OpenGLES.dylib"

echo "=== 0. 工具链 ==="
xcodebuild -version | head -2
SDK=$(xcrun --sdk iphoneos --show-sdk-path)
echo "SDK: $SDK"
xcrun --sdk iphoneos --show-sdk-version

echo "=== 1. 同步 ANGLE ==="
if [ ! -d "$ANGLE/.git" ]; then
  git clone --depth 1 https://chromium.googlesource.com/angle/angle "$ANGLE"
fi
cd "$ANGLE"
if [ -f "$HERE/angle-pin.txt" ]; then
  PIN=$(tr -d ' \r\n' < "$HERE/angle-pin.txt")
  if [ -n "$PIN" ]; then
    git fetch --depth 1 origin "$PIN" || true
    git checkout "$PIN" || echo "pin 拉不到，用当前分支"
  fi
fi
gclient sync --no-history --shallow

echo "=== 2. gn gen ==="
gn gen out/ios --args='
  target_os="ios"
  target_cpu="arm64"
  target_environment="device"
  ios_enable_code_signing=false
  is_debug=false
  is_official_build=true
  is_component_build=false
  angle_enable_metal=true
  angle_enable_gl=false
  angle_enable_vulkan=false
  angle_enable_swiftshader=false
  angle_enable_null=false
  angle_build_all=false
  angle_enable_wgpu=false
  ios_deployment_target="15.0"
  use_xcode_clang=true
  symbol_level=1
'

echo "=== 3. 编译静态库 ==="
ninja -C out/ios libGLESv2 libEGL
ls -lh out/ios/*.a

echo "=== 4. 编译 EAGLShim ==="
clang -arch arm64 -miphoneos-version-min=15.0 \
      -isysroot "$SDK" -fobjc-arc -O2 -c \
      "$HERE/EAGLShim.m" -o "$HERE/EAGLShim.o"

echo "=== 5. 链接 ==="
clang++ -arch arm64 -miphoneos-version-min=15.0 \
        -isysroot "$SDK" -dynamiclib \
        -o "$OUT" \
        -Wl,-all_load \
        out/ios/libGLESv2.a out/ios/libEGL.a "$HERE/EAGLShim.o" \
        -framework Foundation -framework CoreFoundation \
        -framework Metal -framework MetalKit -framework QuartzCore \
        -framework CoreGraphics -framework IOSurface -framework UIKit \
        -lobjc \
        -Wl,-install_name,@executable_path/Frameworks/OpenGLES

echo "=== 6. 自检 ==="
lipo -info "$OUT"
MISSING=0
for sym in \
  _glCreateShader _glShaderSource _glCompileShader _glLinkProgram _glUseProgram \
  _glGenBuffers _glBindBuffer _glBufferData _glVertexAttribPointer _glDrawElements \
  _glGenTextures _glBindTexture _glTexImage2D _glTexParameteri _glUniformMatrix4fv \
  _glGenFramebuffers _glBindFramebuffer _glFramebufferTexture2D _glReadPixels _glViewport
do
  nm -gU "$OUT" | grep -q " ${sym}$" || { echo "  缺 $sym"; MISSING=$((MISSING+1)); }
done
nm -gU "$OUT" | grep -q '_OBJC_CLASS_\$_EAGLContext' || { echo "  缺 EAGLContext"; MISSING=$((MISSING+1)); }
echo "关键符号缺失 $MISSING 个"
test "$MISSING" -eq 0

echo
echo "完成: $OUT ($(stat -f%z "$OUT") 字节)"
echo "下一步: python3 patch_phira.py --dylib \"$OUT\""
