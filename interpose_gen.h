// ===== 由 gen_interpose.py 生成，请勿手改 =====
// 79 个 GLES 入口：函数指针 + 转发函数 + interpose 表项

// ---- 原函数地址（链接到 OpenGLES.framework 的符号） ----
extern void glActiveTexture(GLenum);
extern void glAttachShader(GLuint, GLuint);
extern void glBeginQuery(GLenum, GLuint);
extern void glBindBuffer(GLenum, GLuint);
extern void glBindFramebuffer(GLenum, GLuint);
extern void glBindRenderbuffer(GLenum, GLuint);
extern void glBindTexture(GLenum, GLuint);
extern void glBindVertexArray(GLuint);
extern void glBlendEquationSeparate(GLenum, GLenum);
extern void glBlendFunc(GLenum, GLenum);
extern void glBlendFuncSeparate(GLenum, GLenum, GLenum, GLenum);
extern void glBlitFramebuffer(GLint, GLint, GLint, GLint, GLint, GLint, GLint, GLint, GLbitfield, GLenum);
extern void glBufferData(GLenum, GLsizeiptr, const void *, GLenum);
extern void glBufferSubData(GLenum, GLintptr, GLsizeiptr, const void *);
extern void glClear(GLbitfield);
extern void glClearColor(GLfloat, GLfloat, GLfloat, GLfloat);
extern void glClearDepthf(GLfloat);
extern void glClearStencil(GLint);
extern void glColorMask(GLboolean, GLboolean, GLboolean, GLboolean);
extern void glCompileShader(GLuint);
extern void glCopyTexImage2D(GLenum, GLint, GLenum, GLint, GLint, GLsizei, GLsizei, GLint);
extern GLuint glCreateProgram(void);
extern GLuint glCreateShader(GLenum);
extern void glCullFace(GLenum);
extern void glDeleteFramebuffers(GLsizei, const GLuint *);
extern void glDeleteRenderbuffers(GLsizei, const GLuint *);
extern void glDeleteTextures(GLsizei, const GLuint *);
extern void glDepthFunc(GLenum);
extern void glDisable(GLenum);
extern void glDisableVertexAttribArray(GLuint);
extern void glDrawElements(GLenum, GLsizei, GLenum, const void *);
extern void glDrawElementsInstanced(GLenum, GLsizei, GLenum, const void *, GLsizei);
extern void glEnable(GLenum);
extern void glEnableVertexAttribArray(GLuint);
extern void glEndQuery(GLenum);
extern void glFramebufferRenderbuffer(GLenum, GLenum, GLenum, GLuint);
extern void glFramebufferTexture2D(GLenum, GLenum, GLenum, GLuint, GLint);
extern void glFrontFace(GLenum);
extern void glGenBuffers(GLsizei, GLuint *);
extern void glGenFramebuffers(GLsizei, GLuint *);
extern void glGenQueries(GLsizei, GLuint *);
extern void glGenRenderbuffers(GLsizei, GLuint *);
extern void glGenTextures(GLsizei, GLuint *);
extern void glGenVertexArrays(GLsizei, GLuint *);
extern void glGenerateMipmap(GLenum);
extern GLint glGetAttribLocation(GLuint, const GLchar *);
extern GLenum glGetError(void);
extern void glGetIntegerv(GLenum, GLint *);
extern void glGetProgramInfoLog(GLuint, GLsizei, GLsizei *, GLchar *);
extern void glGetProgramiv(GLuint, GLenum, GLint *);
extern void glGetShaderInfoLog(GLuint, GLsizei, GLsizei *, GLchar *);
extern void glGetShaderiv(GLuint, GLenum, GLint *);
extern GLint glGetUniformLocation(GLuint, const GLchar *);
extern void glLinkProgram(GLuint);
extern void glPixelStorei(GLenum, GLint);
extern void glReadPixels(GLint, GLint, GLsizei, GLsizei, GLenum, GLenum, void *);
extern void glRenderbufferStorageMultisample(GLenum, GLsizei, GLenum, GLsizei, GLsizei);
extern void glScissor(GLint, GLint, GLsizei, GLsizei);
extern void glShaderSource(GLuint, GLsizei, const GLchar *const*, const GLint *);
extern void glStencilFuncSeparate(GLenum, GLenum, GLint, GLuint);
extern void glStencilMaskSeparate(GLenum, GLuint);
extern void glStencilOpSeparate(GLenum, GLenum, GLenum, GLenum);
extern void glTexImage2D(GLenum, GLint, GLint, GLsizei, GLsizei, GLint, GLenum, GLenum, const void *);
extern void glTexParameteri(GLenum, GLenum, GLint);
extern void glTexSubImage2D(GLenum, GLint, GLint, GLint, GLsizei, GLsizei, GLenum, GLenum, const void *);
extern void glUniform1fv(GLint, GLsizei, const GLfloat *);
extern void glUniform1i(GLint, GLint);
extern void glUniform1iv(GLint, GLsizei, const GLint *);
extern void glUniform2fv(GLint, GLsizei, const GLfloat *);
extern void glUniform2iv(GLint, GLsizei, const GLint *);
extern void glUniform3fv(GLint, GLsizei, const GLfloat *);
extern void glUniform3iv(GLint, GLsizei, const GLint *);
extern void glUniform4fv(GLint, GLsizei, const GLfloat *);
extern void glUniform4iv(GLint, GLsizei, const GLint *);
extern void glUniformMatrix4fv(GLint, GLsizei, GLboolean, const GLfloat *);
extern void glUseProgram(GLuint);
extern void glVertexAttribDivisor(GLuint, GLuint);
extern void glVertexAttribPointer(GLuint, GLint, GLenum, GLboolean, GLsizei, const void *);
extern void glViewport(GLint, GLint, GLsizei, GLsizei);

// ---- 转发指针（由 +load 从 ANGLE 填充） ----
static void (*p_glActiveTexture)(GLenum);
static void (*p_glAttachShader)(GLuint, GLuint);
static void (*p_glBeginQuery)(GLenum, GLuint);
static void (*p_glBindBuffer)(GLenum, GLuint);
static void (*p_glBindFramebuffer)(GLenum, GLuint);
static void (*p_glBindRenderbuffer)(GLenum, GLuint);
static void (*p_glBindTexture)(GLenum, GLuint);
static void (*p_glBindVertexArray)(GLuint);
static void (*p_glBlendEquationSeparate)(GLenum, GLenum);
static void (*p_glBlendFunc)(GLenum, GLenum);
static void (*p_glBlendFuncSeparate)(GLenum, GLenum, GLenum, GLenum);
static void (*p_glBlitFramebuffer)(GLint, GLint, GLint, GLint, GLint, GLint, GLint, GLint, GLbitfield, GLenum);
static void (*p_glBufferData)(GLenum, GLsizeiptr, const void *, GLenum);
static void (*p_glBufferSubData)(GLenum, GLintptr, GLsizeiptr, const void *);
static void (*p_glClear)(GLbitfield);
static void (*p_glClearColor)(GLfloat, GLfloat, GLfloat, GLfloat);
static void (*p_glClearDepthf)(GLfloat);
static void (*p_glClearStencil)(GLint);
static void (*p_glColorMask)(GLboolean, GLboolean, GLboolean, GLboolean);
static void (*p_glCompileShader)(GLuint);
static void (*p_glCopyTexImage2D)(GLenum, GLint, GLenum, GLint, GLint, GLsizei, GLsizei, GLint);
static GLuint (*p_glCreateProgram)(void);
static GLuint (*p_glCreateShader)(GLenum);
static void (*p_glCullFace)(GLenum);
static void (*p_glDeleteFramebuffers)(GLsizei, const GLuint *);
static void (*p_glDeleteRenderbuffers)(GLsizei, const GLuint *);
static void (*p_glDeleteTextures)(GLsizei, const GLuint *);
static void (*p_glDepthFunc)(GLenum);
static void (*p_glDisable)(GLenum);
static void (*p_glDisableVertexAttribArray)(GLuint);
static void (*p_glDrawElements)(GLenum, GLsizei, GLenum, const void *);
static void (*p_glDrawElementsInstanced)(GLenum, GLsizei, GLenum, const void *, GLsizei);
static void (*p_glEnable)(GLenum);
static void (*p_glEnableVertexAttribArray)(GLuint);
static void (*p_glEndQuery)(GLenum);
static void (*p_glFramebufferRenderbuffer)(GLenum, GLenum, GLenum, GLuint);
static void (*p_glFramebufferTexture2D)(GLenum, GLenum, GLenum, GLuint, GLint);
static void (*p_glFrontFace)(GLenum);
static void (*p_glGenBuffers)(GLsizei, GLuint *);
static void (*p_glGenFramebuffers)(GLsizei, GLuint *);
static void (*p_glGenQueries)(GLsizei, GLuint *);
static void (*p_glGenRenderbuffers)(GLsizei, GLuint *);
static void (*p_glGenTextures)(GLsizei, GLuint *);
static void (*p_glGenVertexArrays)(GLsizei, GLuint *);
static void (*p_glGenerateMipmap)(GLenum);
static GLint (*p_glGetAttribLocation)(GLuint, const GLchar *);
static GLenum (*p_glGetError)(void);
static void (*p_glGetIntegerv)(GLenum, GLint *);
static void (*p_glGetProgramInfoLog)(GLuint, GLsizei, GLsizei *, GLchar *);
static void (*p_glGetProgramiv)(GLuint, GLenum, GLint *);
static void (*p_glGetShaderInfoLog)(GLuint, GLsizei, GLsizei *, GLchar *);
static void (*p_glGetShaderiv)(GLuint, GLenum, GLint *);
static GLint (*p_glGetUniformLocation)(GLuint, const GLchar *);
static void (*p_glLinkProgram)(GLuint);
static void (*p_glPixelStorei)(GLenum, GLint);
static void (*p_glReadPixels)(GLint, GLint, GLsizei, GLsizei, GLenum, GLenum, void *);
static void (*p_glRenderbufferStorageMultisample)(GLenum, GLsizei, GLenum, GLsizei, GLsizei);
static void (*p_glScissor)(GLint, GLint, GLsizei, GLsizei);
static void (*p_glShaderSource)(GLuint, GLsizei, const GLchar *const*, const GLint *);
static void (*p_glStencilFuncSeparate)(GLenum, GLenum, GLint, GLuint);
static void (*p_glStencilMaskSeparate)(GLenum, GLuint);
static void (*p_glStencilOpSeparate)(GLenum, GLenum, GLenum, GLenum);
static void (*p_glTexImage2D)(GLenum, GLint, GLint, GLsizei, GLsizei, GLint, GLenum, GLenum, const void *);
static void (*p_glTexParameteri)(GLenum, GLenum, GLint);
static void (*p_glTexSubImage2D)(GLenum, GLint, GLint, GLint, GLsizei, GLsizei, GLenum, GLenum, const void *);
static void (*p_glUniform1fv)(GLint, GLsizei, const GLfloat *);
static void (*p_glUniform1i)(GLint, GLint);
static void (*p_glUniform1iv)(GLint, GLsizei, const GLint *);
static void (*p_glUniform2fv)(GLint, GLsizei, const GLfloat *);
static void (*p_glUniform2iv)(GLint, GLsizei, const GLint *);
static void (*p_glUniform3fv)(GLint, GLsizei, const GLfloat *);
static void (*p_glUniform3iv)(GLint, GLsizei, const GLint *);
static void (*p_glUniform4fv)(GLint, GLsizei, const GLfloat *);
static void (*p_glUniform4iv)(GLint, GLsizei, const GLint *);
static void (*p_glUniformMatrix4fv)(GLint, GLsizei, GLboolean, const GLfloat *);
static void (*p_glUseProgram)(GLuint);
static void (*p_glVertexAttribDivisor)(GLuint, GLuint);
static void (*p_glVertexAttribPointer)(GLuint, GLint, GLenum, GLboolean, GLsizei, const void *);
static void (*p_glViewport)(GLint, GLint, GLsizei, GLsizei);

// ---- 转发函数 ----
static void shim_glActiveTexture(GLenum a0) { if (p_glActiveTexture) p_glActiveTexture(a0); }
static void shim_glAttachShader(GLuint a0, GLuint a1) { if (p_glAttachShader) p_glAttachShader(a0, a1); }
static void shim_glBeginQuery(GLenum a0, GLuint a1) { if (p_glBeginQuery) p_glBeginQuery(a0, a1); }
static void shim_glBindBuffer(GLenum a0, GLuint a1) { if (p_glBindBuffer) p_glBindBuffer(a0, a1); }
static void shim_glBindFramebuffer(GLenum a0, GLuint a1) { if (p_glBindFramebuffer) p_glBindFramebuffer(a0, a1); }
static void shim_glBindRenderbuffer(GLenum a0, GLuint a1) { if (p_glBindRenderbuffer) p_glBindRenderbuffer(a0, a1); }
static void shim_glBindTexture(GLenum a0, GLuint a1) { if (p_glBindTexture) p_glBindTexture(a0, a1); }
static void shim_glBindVertexArray(GLuint a0) { if (p_glBindVertexArray) p_glBindVertexArray(a0); }
static void shim_glBlendEquationSeparate(GLenum a0, GLenum a1) { if (p_glBlendEquationSeparate) p_glBlendEquationSeparate(a0, a1); }
static void shim_glBlendFunc(GLenum a0, GLenum a1) { if (p_glBlendFunc) p_glBlendFunc(a0, a1); }
static void shim_glBlendFuncSeparate(GLenum a0, GLenum a1, GLenum a2, GLenum a3) { if (p_glBlendFuncSeparate) p_glBlendFuncSeparate(a0, a1, a2, a3); }
static void shim_glBlitFramebuffer(GLint a0, GLint a1, GLint a2, GLint a3, GLint a4, GLint a5, GLint a6, GLint a7, GLbitfield a8, GLenum a9) { if (p_glBlitFramebuffer) p_glBlitFramebuffer(a0, a1, a2, a3, a4, a5, a6, a7, a8, a9); }
static void shim_glBufferData(GLenum a0, GLsizeiptr a1, const void * a2, GLenum a3) { if (p_glBufferData) p_glBufferData(a0, a1, a2, a3); }
static void shim_glBufferSubData(GLenum a0, GLintptr a1, GLsizeiptr a2, const void * a3) { if (p_glBufferSubData) p_glBufferSubData(a0, a1, a2, a3); }
static void shim_glClear(GLbitfield a0) { if (p_glClear) p_glClear(a0); }
static void shim_glClearColor(GLfloat a0, GLfloat a1, GLfloat a2, GLfloat a3) { if (p_glClearColor) p_glClearColor(a0, a1, a2, a3); }
static void shim_glClearDepthf(GLfloat a0) { if (p_glClearDepthf) p_glClearDepthf(a0); }
static void shim_glClearStencil(GLint a0) { if (p_glClearStencil) p_glClearStencil(a0); }
static void shim_glColorMask(GLboolean a0, GLboolean a1, GLboolean a2, GLboolean a3) { if (p_glColorMask) p_glColorMask(a0, a1, a2, a3); }
static void shim_glCompileShader(GLuint a0) { if (p_glCompileShader) p_glCompileShader(a0); }
static void shim_glCopyTexImage2D(GLenum a0, GLint a1, GLenum a2, GLint a3, GLint a4, GLsizei a5, GLsizei a6, GLint a7) { if (p_glCopyTexImage2D) p_glCopyTexImage2D(a0, a1, a2, a3, a4, a5, a6, a7); }
static GLuint shim_glCreateProgram(void) { return p_glCreateProgram ? p_glCreateProgram() : (GLuint)0; }
static GLuint shim_glCreateShader(GLenum a0) { return p_glCreateShader ? p_glCreateShader(a0) : (GLuint)0; }
static void shim_glCullFace(GLenum a0) { if (p_glCullFace) p_glCullFace(a0); }
static void shim_glDeleteFramebuffers(GLsizei a0, const GLuint * a1) { if (p_glDeleteFramebuffers) p_glDeleteFramebuffers(a0, a1); }
static void shim_glDeleteRenderbuffers(GLsizei a0, const GLuint * a1) { if (p_glDeleteRenderbuffers) p_glDeleteRenderbuffers(a0, a1); }
static void shim_glDeleteTextures(GLsizei a0, const GLuint * a1) { if (p_glDeleteTextures) p_glDeleteTextures(a0, a1); }
static void shim_glDepthFunc(GLenum a0) { if (p_glDepthFunc) p_glDepthFunc(a0); }
static void shim_glDisable(GLenum a0) { if (p_glDisable) p_glDisable(a0); }
static void shim_glDisableVertexAttribArray(GLuint a0) { if (p_glDisableVertexAttribArray) p_glDisableVertexAttribArray(a0); }
static void shim_glDrawElements(GLenum a0, GLsizei a1, GLenum a2, const void * a3) { if (p_glDrawElements) p_glDrawElements(a0, a1, a2, a3); }
static void shim_glDrawElementsInstanced(GLenum a0, GLsizei a1, GLenum a2, const void * a3, GLsizei a4) { if (p_glDrawElementsInstanced) p_glDrawElementsInstanced(a0, a1, a2, a3, a4); }
static void shim_glEnable(GLenum a0) { if (p_glEnable) p_glEnable(a0); }
static void shim_glEnableVertexAttribArray(GLuint a0) { if (p_glEnableVertexAttribArray) p_glEnableVertexAttribArray(a0); }
static void shim_glEndQuery(GLenum a0) { if (p_glEndQuery) p_glEndQuery(a0); }
static void shim_glFramebufferRenderbuffer(GLenum a0, GLenum a1, GLenum a2, GLuint a3) { if (p_glFramebufferRenderbuffer) p_glFramebufferRenderbuffer(a0, a1, a2, a3); }
static void shim_glFramebufferTexture2D(GLenum a0, GLenum a1, GLenum a2, GLuint a3, GLint a4) { if (p_glFramebufferTexture2D) p_glFramebufferTexture2D(a0, a1, a2, a3, a4); }
static void shim_glFrontFace(GLenum a0) { if (p_glFrontFace) p_glFrontFace(a0); }
static void shim_glGenBuffers(GLsizei a0, GLuint * a1) { if (p_glGenBuffers) p_glGenBuffers(a0, a1); }
static void shim_glGenFramebuffers(GLsizei a0, GLuint * a1) { if (p_glGenFramebuffers) p_glGenFramebuffers(a0, a1); }
static void shim_glGenQueries(GLsizei a0, GLuint * a1) { if (p_glGenQueries) p_glGenQueries(a0, a1); }
static void shim_glGenRenderbuffers(GLsizei a0, GLuint * a1) { if (p_glGenRenderbuffers) p_glGenRenderbuffers(a0, a1); }
static void shim_glGenTextures(GLsizei a0, GLuint * a1) { if (p_glGenTextures) p_glGenTextures(a0, a1); }
static void shim_glGenVertexArrays(GLsizei a0, GLuint * a1) { if (p_glGenVertexArrays) p_glGenVertexArrays(a0, a1); }
static void shim_glGenerateMipmap(GLenum a0) { if (p_glGenerateMipmap) p_glGenerateMipmap(a0); }
static GLint shim_glGetAttribLocation(GLuint a0, const GLchar * a1) { return p_glGetAttribLocation ? p_glGetAttribLocation(a0, a1) : (GLint)0; }
static GLenum shim_glGetError(void) { return p_glGetError ? p_glGetError() : (GLenum)0; }
static void shim_glGetIntegerv(GLenum a0, GLint * a1) { if (p_glGetIntegerv) p_glGetIntegerv(a0, a1); }
static void shim_glGetProgramInfoLog(GLuint a0, GLsizei a1, GLsizei * a2, GLchar * a3) { if (p_glGetProgramInfoLog) p_glGetProgramInfoLog(a0, a1, a2, a3); }
static void shim_glGetProgramiv(GLuint a0, GLenum a1, GLint * a2) { if (p_glGetProgramiv) p_glGetProgramiv(a0, a1, a2); }
static void shim_glGetShaderInfoLog(GLuint a0, GLsizei a1, GLsizei * a2, GLchar * a3) { if (p_glGetShaderInfoLog) p_glGetShaderInfoLog(a0, a1, a2, a3); }
static void shim_glGetShaderiv(GLuint a0, GLenum a1, GLint * a2) { if (p_glGetShaderiv) p_glGetShaderiv(a0, a1, a2); }
static GLint shim_glGetUniformLocation(GLuint a0, const GLchar * a1) { return p_glGetUniformLocation ? p_glGetUniformLocation(a0, a1) : (GLint)0; }
static void shim_glLinkProgram(GLuint a0) { if (p_glLinkProgram) p_glLinkProgram(a0); }
static void shim_glPixelStorei(GLenum a0, GLint a1) { if (p_glPixelStorei) p_glPixelStorei(a0, a1); }
static void shim_glReadPixels(GLint a0, GLint a1, GLsizei a2, GLsizei a3, GLenum a4, GLenum a5, void * a6) { if (p_glReadPixels) p_glReadPixels(a0, a1, a2, a3, a4, a5, a6); }
static void shim_glRenderbufferStorageMultisample(GLenum a0, GLsizei a1, GLenum a2, GLsizei a3, GLsizei a4) { if (p_glRenderbufferStorageMultisample) p_glRenderbufferStorageMultisample(a0, a1, a2, a3, a4); }
static void shim_glScissor(GLint a0, GLint a1, GLsizei a2, GLsizei a3) { if (p_glScissor) p_glScissor(a0, a1, a2, a3); }
static void shim_glShaderSource(GLuint a0, GLsizei a1, const GLchar *const* a2, const GLint * a3) { if (p_glShaderSource) p_glShaderSource(a0, a1, a2, a3); }
static void shim_glStencilFuncSeparate(GLenum a0, GLenum a1, GLint a2, GLuint a3) { if (p_glStencilFuncSeparate) p_glStencilFuncSeparate(a0, a1, a2, a3); }
static void shim_glStencilMaskSeparate(GLenum a0, GLuint a1) { if (p_glStencilMaskSeparate) p_glStencilMaskSeparate(a0, a1); }
static void shim_glStencilOpSeparate(GLenum a0, GLenum a1, GLenum a2, GLenum a3) { if (p_glStencilOpSeparate) p_glStencilOpSeparate(a0, a1, a2, a3); }
static void shim_glTexImage2D(GLenum a0, GLint a1, GLint a2, GLsizei a3, GLsizei a4, GLint a5, GLenum a6, GLenum a7, const void * a8) { if (p_glTexImage2D) p_glTexImage2D(a0, a1, a2, a3, a4, a5, a6, a7, a8); }
static void shim_glTexParameteri(GLenum a0, GLenum a1, GLint a2) { if (p_glTexParameteri) p_glTexParameteri(a0, a1, a2); }
static void shim_glTexSubImage2D(GLenum a0, GLint a1, GLint a2, GLint a3, GLsizei a4, GLsizei a5, GLenum a6, GLenum a7, const void * a8) { if (p_glTexSubImage2D) p_glTexSubImage2D(a0, a1, a2, a3, a4, a5, a6, a7, a8); }
static void shim_glUniform1fv(GLint a0, GLsizei a1, const GLfloat * a2) { if (p_glUniform1fv) p_glUniform1fv(a0, a1, a2); }
static void shim_glUniform1i(GLint a0, GLint a1) { if (p_glUniform1i) p_glUniform1i(a0, a1); }
static void shim_glUniform1iv(GLint a0, GLsizei a1, const GLint * a2) { if (p_glUniform1iv) p_glUniform1iv(a0, a1, a2); }
static void shim_glUniform2fv(GLint a0, GLsizei a1, const GLfloat * a2) { if (p_glUniform2fv) p_glUniform2fv(a0, a1, a2); }
static void shim_glUniform2iv(GLint a0, GLsizei a1, const GLint * a2) { if (p_glUniform2iv) p_glUniform2iv(a0, a1, a2); }
static void shim_glUniform3fv(GLint a0, GLsizei a1, const GLfloat * a2) { if (p_glUniform3fv) p_glUniform3fv(a0, a1, a2); }
static void shim_glUniform3iv(GLint a0, GLsizei a1, const GLint * a2) { if (p_glUniform3iv) p_glUniform3iv(a0, a1, a2); }
static void shim_glUniform4fv(GLint a0, GLsizei a1, const GLfloat * a2) { if (p_glUniform4fv) p_glUniform4fv(a0, a1, a2); }
static void shim_glUniform4iv(GLint a0, GLsizei a1, const GLint * a2) { if (p_glUniform4iv) p_glUniform4iv(a0, a1, a2); }
static void shim_glUniformMatrix4fv(GLint a0, GLsizei a1, GLboolean a2, const GLfloat * a3) { if (p_glUniformMatrix4fv) p_glUniformMatrix4fv(a0, a1, a2, a3); }
static void shim_glUseProgram(GLuint a0) { if (p_glUseProgram) p_glUseProgram(a0); }
static void shim_glVertexAttribDivisor(GLuint a0, GLuint a1) { if (p_glVertexAttribDivisor) p_glVertexAttribDivisor(a0, a1); }
static void shim_glVertexAttribPointer(GLuint a0, GLint a1, GLenum a2, GLboolean a3, GLsizei a4, const void * a5) { if (p_glVertexAttribPointer) p_glVertexAttribPointer(a0, a1, a2, a3, a4, a5); }
static void shim_glViewport(GLint a0, GLint a1, GLsizei a2, GLsizei a3) { if (p_glViewport) p_glViewport(a0, a1, a2, a3); }

// ---- interpose 表 ----
__attribute__((used))
static const struct { const void *repl; const void *orig; }
gInterposers[] __attribute__((section("__DATA,__interpose"))) = {
    { (const void *)shim_glActiveTexture, (const void *)glActiveTexture },
    { (const void *)shim_glAttachShader, (const void *)glAttachShader },
    { (const void *)shim_glBeginQuery, (const void *)glBeginQuery },
    { (const void *)shim_glBindBuffer, (const void *)glBindBuffer },
    { (const void *)shim_glBindFramebuffer, (const void *)glBindFramebuffer },
    { (const void *)shim_glBindRenderbuffer, (const void *)glBindRenderbuffer },
    { (const void *)shim_glBindTexture, (const void *)glBindTexture },
    { (const void *)shim_glBindVertexArray, (const void *)glBindVertexArray },
    { (const void *)shim_glBlendEquationSeparate, (const void *)glBlendEquationSeparate },
    { (const void *)shim_glBlendFunc, (const void *)glBlendFunc },
    { (const void *)shim_glBlendFuncSeparate, (const void *)glBlendFuncSeparate },
    { (const void *)shim_glBlitFramebuffer, (const void *)glBlitFramebuffer },
    { (const void *)shim_glBufferData, (const void *)glBufferData },
    { (const void *)shim_glBufferSubData, (const void *)glBufferSubData },
    { (const void *)shim_glClear, (const void *)glClear },
    { (const void *)shim_glClearColor, (const void *)glClearColor },
    { (const void *)shim_glClearDepthf, (const void *)glClearDepthf },
    { (const void *)shim_glClearStencil, (const void *)glClearStencil },
    { (const void *)shim_glColorMask, (const void *)glColorMask },
    { (const void *)shim_glCompileShader, (const void *)glCompileShader },
    { (const void *)shim_glCopyTexImage2D, (const void *)glCopyTexImage2D },
    { (const void *)shim_glCreateProgram, (const void *)glCreateProgram },
    { (const void *)shim_glCreateShader, (const void *)glCreateShader },
    { (const void *)shim_glCullFace, (const void *)glCullFace },
    { (const void *)shim_glDeleteFramebuffers, (const void *)glDeleteFramebuffers },
    { (const void *)shim_glDeleteRenderbuffers, (const void *)glDeleteRenderbuffers },
    { (const void *)shim_glDeleteTextures, (const void *)glDeleteTextures },
    { (const void *)shim_glDepthFunc, (const void *)glDepthFunc },
    { (const void *)shim_glDisable, (const void *)glDisable },
    { (const void *)shim_glDisableVertexAttribArray, (const void *)glDisableVertexAttribArray },
    { (const void *)shim_glDrawElements, (const void *)glDrawElements },
    { (const void *)shim_glDrawElementsInstanced, (const void *)glDrawElementsInstanced },
    { (const void *)shim_glEnable, (const void *)glEnable },
    { (const void *)shim_glEnableVertexAttribArray, (const void *)glEnableVertexAttribArray },
    { (const void *)shim_glEndQuery, (const void *)glEndQuery },
    { (const void *)shim_glFramebufferRenderbuffer, (const void *)glFramebufferRenderbuffer },
    { (const void *)shim_glFramebufferTexture2D, (const void *)glFramebufferTexture2D },
    { (const void *)shim_glFrontFace, (const void *)glFrontFace },
    { (const void *)shim_glGenBuffers, (const void *)glGenBuffers },
    { (const void *)shim_glGenFramebuffers, (const void *)glGenFramebuffers },
    { (const void *)shim_glGenQueries, (const void *)glGenQueries },
    { (const void *)shim_glGenRenderbuffers, (const void *)glGenRenderbuffers },
    { (const void *)shim_glGenTextures, (const void *)glGenTextures },
    { (const void *)shim_glGenVertexArrays, (const void *)glGenVertexArrays },
    { (const void *)shim_glGenerateMipmap, (const void *)glGenerateMipmap },
    { (const void *)shim_glGetAttribLocation, (const void *)glGetAttribLocation },
    { (const void *)shim_glGetError, (const void *)glGetError },
    { (const void *)shim_glGetIntegerv, (const void *)glGetIntegerv },
    { (const void *)shim_glGetProgramInfoLog, (const void *)glGetProgramInfoLog },
    { (const void *)shim_glGetProgramiv, (const void *)glGetProgramiv },
    { (const void *)shim_glGetShaderInfoLog, (const void *)glGetShaderInfoLog },
    { (const void *)shim_glGetShaderiv, (const void *)glGetShaderiv },
    { (const void *)shim_glGetUniformLocation, (const void *)glGetUniformLocation },
    { (const void *)shim_glLinkProgram, (const void *)glLinkProgram },
    { (const void *)shim_glPixelStorei, (const void *)glPixelStorei },
    { (const void *)shim_glReadPixels, (const void *)glReadPixels },
    { (const void *)shim_glRenderbufferStorageMultisample, (const void *)glRenderbufferStorageMultisample },
    { (const void *)shim_glScissor, (const void *)glScissor },
    { (const void *)shim_glShaderSource, (const void *)glShaderSource },
    { (const void *)shim_glStencilFuncSeparate, (const void *)glStencilFuncSeparate },
    { (const void *)shim_glStencilMaskSeparate, (const void *)glStencilMaskSeparate },
    { (const void *)shim_glStencilOpSeparate, (const void *)glStencilOpSeparate },
    { (const void *)shim_glTexImage2D, (const void *)glTexImage2D },
    { (const void *)shim_glTexParameteri, (const void *)glTexParameteri },
    { (const void *)shim_glTexSubImage2D, (const void *)glTexSubImage2D },
    { (const void *)shim_glUniform1fv, (const void *)glUniform1fv },
    { (const void *)shim_glUniform1i, (const void *)glUniform1i },
    { (const void *)shim_glUniform1iv, (const void *)glUniform1iv },
    { (const void *)shim_glUniform2fv, (const void *)glUniform2fv },
    { (const void *)shim_glUniform2iv, (const void *)glUniform2iv },
    { (const void *)shim_glUniform3fv, (const void *)glUniform3fv },
    { (const void *)shim_glUniform3iv, (const void *)glUniform3iv },
    { (const void *)shim_glUniform4fv, (const void *)glUniform4fv },
    { (const void *)shim_glUniform4iv, (const void *)glUniform4iv },
    { (const void *)shim_glUniformMatrix4fv, (const void *)glUniformMatrix4fv },
    { (const void *)shim_glUseProgram, (const void *)glUseProgram },
    { (const void *)shim_glVertexAttribDivisor, (const void *)glVertexAttribDivisor },
    { (const void *)shim_glVertexAttribPointer, (const void *)glVertexAttribPointer },
    { (const void *)shim_glViewport, (const void *)glViewport },
};
