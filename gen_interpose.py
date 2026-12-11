#!/usr/bin/env python3
"""从 Phira 的未定义符号表生成 __interpose 转发层。

每个 GL 入口生成三样东西：
  1. 一个函数指针 p_glX
  2. 一个同名替换函数 shim_glX，内部转发到 p_glX
  3. interpose 表里的一行 {shim_glX, glX}

参数名统一用 a0/a1/...，因为签名只影响调用约定，不影响转发正确性。
"""
import sys
import os

# GLES 2.0/3.0 标准签名：(返回类型, 函数名, [(参数类型, 参数名), ...])
SIGS = [
    ("void", "glActiveTexture", [("GLenum", "texture")]),
    ("void", "glAttachShader", [("GLuint", "program"), ("GLuint", "shader")]),
    ("void", "glBeginQuery", [("GLenum", "target"), ("GLuint", "id")]),
    ("void", "glBindBuffer", [("GLenum", "target"), ("GLuint", "buffer")]),
    ("void", "glBindFramebuffer", [("GLenum", "target"), ("GLuint", "framebuffer")]),
    ("void", "glBindRenderbuffer", [("GLenum", "target"), ("GLuint", "renderbuffer")]),
    ("void", "glBindTexture", [("GLenum", "target"), ("GLuint", "texture")]),
    ("void", "glBindVertexArray", [("GLuint", "array")]),
    ("void", "glBlendEquationSeparate", [("GLenum", "modeRGB"), ("GLenum", "modeAlpha")]),
    ("void", "glBlendFunc", [("GLenum", "sfactor"), ("GLenum", "dfactor")]),
    ("void", "glBlendFuncSeparate", [("GLenum", "srcRGB"), ("GLenum", "dstRGB"),
                                     ("GLenum", "srcAlpha"), ("GLenum", "dstAlpha")]),
    ("void", "glBlitFramebuffer", [("GLint", "srcX0"), ("GLint", "srcY0"), ("GLint", "srcX1"),
                                   ("GLint", "srcY1"), ("GLint", "dstX0"), ("GLint", "dstY0"),
                                   ("GLint", "dstX1"), ("GLint", "dstY1"), ("GLbitfield", "mask"),
                                   ("GLenum", "filter")]),
    ("void", "glBufferData", [("GLenum", "target"), ("GLsizeiptr", "size"),
                              ("const void *", "data"), ("GLenum", "usage")]),
    ("void", "glBufferSubData", [("GLenum", "target"), ("GLintptr", "offset"),
                                 ("GLsizeiptr", "size"), ("const void *", "data")]),
    ("void", "glClear", [("GLbitfield", "mask")]),
    ("void", "glClearColor", [("GLfloat", "red"), ("GLfloat", "green"),
                              ("GLfloat", "blue"), ("GLfloat", "alpha")]),
    ("void", "glClearDepthf", [("GLfloat", "d")]),
    ("void", "glClearStencil", [("GLint", "s")]),
    ("void", "glColorMask", [("GLboolean", "red"), ("GLboolean", "green"),
                             ("GLboolean", "blue"), ("GLboolean", "alpha")]),
    ("void", "glCompileShader", [("GLuint", "shader")]),
    ("void", "glCopyTexImage2D", [("GLenum", "target"), ("GLint", "level"),
                                  ("GLenum", "internalformat"), ("GLint", "x"), ("GLint", "y"),
                                  ("GLsizei", "width"), ("GLsizei", "height"), ("GLint", "border")]),
    ("GLuint", "glCreateProgram", []),
    ("GLuint", "glCreateShader", [("GLenum", "type")]),
    ("void", "glCullFace", [("GLenum", "mode")]),
    ("void", "glDeleteFramebuffers", [("GLsizei", "n"), ("const GLuint *", "framebuffers")]),
    ("void", "glDeleteRenderbuffers", [("GLsizei", "n"), ("const GLuint *", "renderbuffers")]),
    ("void", "glDeleteTextures", [("GLsizei", "n"), ("const GLuint *", "textures")]),
    ("void", "glDepthFunc", [("GLenum", "func")]),
    ("void", "glDisable", [("GLenum", "cap")]),
    ("void", "glDisableVertexAttribArray", [("GLuint", "index")]),
    ("void", "glDrawElements", [("GLenum", "mode"), ("GLsizei", "count"),
                                ("GLenum", "type"), ("const void *", "indices")]),
    ("void", "glDrawElementsInstanced", [("GLenum", "mode"), ("GLsizei", "count"),
                                         ("GLenum", "type"), ("const void *", "indices"),
                                         ("GLsizei", "instancecount")]),
    ("void", "glEnable", [("GLenum", "cap")]),
    ("void", "glEnableVertexAttribArray", [("GLuint", "index")]),
    ("void", "glEndQuery", [("GLenum", "target")]),
    ("void", "glFramebufferRenderbuffer", [("GLenum", "target"), ("GLenum", "attachment"),
                                          ("GLenum", "renderbuffertarget"), ("GLuint", "renderbuffer")]),
    ("void", "glFramebufferTexture2D", [("GLenum", "target"), ("GLenum", "attachment"),
                                       ("GLenum", "textarget"), ("GLuint", "texture"),
                                       ("GLint", "level")]),
    ("void", "glFrontFace", [("GLenum", "mode")]),
    ("void", "glGenBuffers", [("GLsizei", "n"), ("GLuint *", "buffers")]),
    ("void", "glGenFramebuffers", [("GLsizei", "n"), ("GLuint *", "framebuffers")]),
    ("void", "glGenQueries", [("GLsizei", "n"), ("GLuint *", "ids")]),
    ("void", "glGenRenderbuffers", [("GLsizei", "n"), ("GLuint *", "renderbuffers")]),
    ("void", "glGenTextures", [("GLsizei", "n"), ("GLuint *", "textures")]),
    ("void", "glGenVertexArrays", [("GLsizei", "n"), ("GLuint *", "arrays")]),
    ("void", "glGenerateMipmap", [("GLenum", "target")]),
    ("GLint", "glGetAttribLocation", [("GLuint", "program"), ("const GLchar *", "name")]),
    ("GLenum", "glGetError", []),
    ("void", "glGetIntegerv", [("GLenum", "pname"), ("GLint *", "data")]),
    ("void", "glGetProgramInfoLog", [("GLuint", "program"), ("GLsizei", "bufSize"),
                                     ("GLsizei *", "length"), ("GLchar *", "infoLog")]),
    ("void", "glGetProgramiv", [("GLuint", "program"), ("GLenum", "pname"), ("GLint *", "params")]),
    ("void", "glGetShaderInfoLog", [("GLuint", "shader"), ("GLsizei", "bufSize"),
                                    ("GLsizei *", "length"), ("GLchar *", "infoLog")]),
    ("void", "glGetShaderiv", [("GLuint", "shader"), ("GLenum", "pname"), ("GLint *", "params")]),
    ("GLint", "glGetUniformLocation", [("GLuint", "program"), ("const GLchar *", "name")]),
    ("void", "glLinkProgram", [("GLuint", "program")]),
    ("void", "glPixelStorei", [("GLenum", "pname"), ("GLint", "param")]),
    ("void", "glReadPixels", [("GLint", "x"), ("GLint", "y"), ("GLsizei", "width"),
                              ("GLsizei", "height"), ("GLenum", "format"),
                              ("GLenum", "type"), ("void *", "pixels")]),
    ("void", "glRenderbufferStorageMultisample", [("GLenum", "target"), ("GLsizei", "samples"),
                                                  ("GLenum", "internalformat"),
                                                  ("GLsizei", "width"), ("GLsizei", "height")]),
    ("void", "glScissor", [("GLint", "x"), ("GLint", "y"),
                           ("GLsizei", "width"), ("GLsizei", "height")]),
    ("void", "glShaderSource", [("GLuint", "shader"), ("GLsizei", "count"),
                                ("const GLchar *const*", "string"), ("const GLint *", "length")]),
    ("void", "glStencilFuncSeparate", [("GLenum", "face"), ("GLenum", "func"),
                                       ("GLint", "ref"), ("GLuint", "mask")]),
    ("void", "glStencilMaskSeparate", [("GLenum", "face"), ("GLuint", "mask")]),
    ("void", "glStencilOpSeparate", [("GLenum", "face"), ("GLenum", "sfail"),
                                     ("GLenum", "dpfail"), ("GLenum", "dppass")]),
    ("void", "glTexImage2D", [("GLenum", "target"), ("GLint", "level"),
                              ("GLint", "internalformat"), ("GLsizei", "width"),
                              ("GLsizei", "height"), ("GLint", "border"),
                              ("GLenum", "format"), ("GLenum", "type"),
                              ("const void *", "pixels")]),
    ("void", "glTexParameteri", [("GLenum", "target"), ("GLenum", "pname"), ("GLint", "param")]),
    ("void", "glTexSubImage2D", [("GLenum", "target"), ("GLint", "level"), ("GLint", "xoffset"),
                                 ("GLint", "yoffset"), ("GLsizei", "width"), ("GLsizei", "height"),
                                 ("GLenum", "format"), ("GLenum", "type"),
                                 ("const void *", "pixels")]),
    ("void", "glUniform1fv", [("GLint", "location"), ("GLsizei", "count"), ("const GLfloat *", "value")]),
    ("void", "glUniform1i", [("GLint", "location"), ("GLint", "x")]),
    ("void", "glUniform1iv", [("GLint", "location"), ("GLsizei", "count"), ("const GLint *", "value")]),
    ("void", "glUniform2fv", [("GLint", "location"), ("GLsizei", "count"), ("const GLfloat *", "value")]),
    ("void", "glUniform2iv", [("GLint", "location"), ("GLsizei", "count"), ("const GLint *", "value")]),
    ("void", "glUniform3fv", [("GLint", "location"), ("GLsizei", "count"), ("const GLfloat *", "value")]),
    ("void", "glUniform3iv", [("GLint", "location"), ("GLsizei", "count"), ("const GLint *", "value")]),
    ("void", "glUniform4fv", [("GLint", "location"), ("GLsizei", "count"), ("const GLfloat *", "value")]),
    ("void", "glUniform4iv", [("GLint", "location"), ("GLsizei", "count"), ("const GLint *", "value")]),
    ("void", "glUniformMatrix4fv", [("GLint", "location"), ("GLsizei", "count"),
                                    ("GLboolean", "transpose"), ("const GLfloat *", "value")]),
    ("void", "glUseProgram", [("GLuint", "program")]),
    ("void", "glVertexAttribDivisor", [("GLuint", "index"), ("GLuint", "divisor")]),
    ("void", "glVertexAttribPointer", [("GLuint", "index"), ("GLint", "size"), ("GLenum", "type"),
                                       ("GLboolean", "normalized"), ("GLsizei", "stride"),
                                       ("const void *", "pointer")]),
    ("void", "glViewport", [("GLint", "x"), ("GLint", "y"),
                            ("GLsizei", "width"), ("GLsizei", "height")]),
]


def main():
    if len(sys.argv) > 1 and sys.argv[1] == "--check":
        # 校验符号表与 Phira 的未定义符号一致
        want = set()
        with open(os.environ.get("GLSYMS", "glsyms.txt")) as f:
            for line in f:
                s = line.strip()
                if s.startswith("_gl"):
                    want.add(s[1:])
        have = {n for _, n, _ in SIGS}
        print("签名表 %d 个，Phira 需要 %d 个" % (len(have), len(want)))
        print("缺:", sorted(want - have) or "无")
        print("多:", sorted(have - want) or "无")
        return

    out = []
    out.append("// ===== 由 gen_interpose.py 生成，请勿手改 =====")
    out.append("// %d 个 GLES 入口：函数指针 + 转发函数 + interpose 表项\n" % len(SIGS))

    out.append("// ---- 原函数地址（链接到 OpenGLES.framework 的符号） ----")
    for ret, name, args in SIGS:
        params = ", ".join(t for t, _ in args) or "void"
        out.append("extern %s %s(%s);" % (ret, name, params))

    out.append("\n// ---- 转发指针（由 +load 从 ANGLE 填充） ----")
    for ret, name, args in SIGS:
        params = ", ".join(t for t, _ in args) or "void"
        out.append("static %s (*p_%s)(%s);" % (ret, name, params))

    out.append("\n// ---- 转发函数 ----")
    for ret, name, args in SIGS:
        params = ", ".join("%s a%d" % (t, i) for i, (t, _) in enumerate(args)) or "void"
        call = ", ".join("a%d" % i for i in range(len(args)))
        if ret == "void":
            out.append("static void shim_%s(%s) { if (p_%s) p_%s(%s); }"
                       % (name, params, name, name, call))
        else:
            out.append("static %s shim_%s(%s) { return p_%s ? p_%s(%s) : (%s)0; }"
                       % (ret, name, params, name, name, call, ret))

    out.append("\n// ---- interpose 表 ----")
    out.append("__attribute__((used))")
    out.append("static const struct { const void *repl; const void *orig; }")
    out.append("gInterposers[] __attribute__((section(\"__DATA,__interpose\"))) = {")
    for ret, name, args in SIGS:
        out.append("    { (const void *)shim_%s, (const void *)%s }," % (name, name))
    out.append("};")

    text = "\n".join(out) + "\n"
    path = sys.argv[1] if len(sys.argv) > 1 else "interpose_gen.h"
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    print("已生成 %s：%d 行，%d 个入口" % (path, text.count("\n"), len(SIGS)))


if __name__ == "__main__":
    main()
