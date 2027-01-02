// Draws the same leaf twice, black and then green, with the same sum in two different orders, the way Free Fire does.
// With steady.dylib loaded no black may be left. Run with "count" to only see how much there is without it.
#define GL_SILENCE_DEPRECATION
#include <OpenGL/OpenGL.h>
#include <OpenGL/gl3.h>
#include <dlfcn.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void (*source)(GLuint, GLsizei, const GLchar *const *, const GLint *);
static GLuint program(const char *place, const char *paint) {
    GLuint p = glCreateProgram();
    const char *text[2] = { place, paint };
    for (int i = 0; i < 2; i++) {
        GLuint s = glCreateShader(i ? GL_FRAGMENT_SHADER : GL_VERTEX_SHADER); GLint ok;
        source(s, 1, &text[i], NULL); glCompileShader(s); glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
        if (!ok) { puts("FAIL a program was refused"); exit(1); }
        glAttachShader(p, s);
    }
    glBindAttribLocation(p, 0, "spot"); glLinkProgram(p);
    return p;
}
static float some(float a, float b) { return a + (b - a) * (rand() / (float)RAND_MAX); }

// leaf to world, then world to screen
#define HEAD "#version 330\nuniform vec4 world[4], view[4], lean, wind; in vec4 spot; out vec2 shade; vec4 p, q, g; void main() { "
#define TAIL " q = view[0] * p.x + p.y * view[1]; q = view[2] * p.z + q; gl_Position = view[3] * p.w + q; }"
int main(int n, char **v) {
    (void)v;
    CGLPixelFormatAttribute want[] = { kCGLPFAOpenGLProfile, (CGLPixelFormatAttribute)kCGLOGLPVersion_GL4_Core, 0 };
    CGLPixelFormatObj format; GLint found; CGLContextObj context;
    if (CGLChoosePixelFormat(want, &format, &found) || !format || CGLCreateContext(format, NULL, &context)) { puts("ok   skipped: no graphics here"); return 0; }
    CGLSetCurrentContext(context);
    source = dlsym(dlopen("/System/Library/Frameworks/OpenGL.framework/OpenGL", RTLD_NOW), "glShaderSource"); // as the emulator does
    enum { W = 400, H = 300, N = 60 };
    static unsigned char seen[W * H * 4]; GLuint board, layer[2], box, list;
    glGenFramebuffers(1, &board); glBindFramebuffer(GL_FRAMEBUFFER, board); glGenRenderbuffers(2, layer);
    for (int i = 0; i < 2; i++) { glBindRenderbuffer(GL_RENDERBUFFER, layer[i]); glRenderbufferStorage(GL_RENDERBUFFER, i ? GL_DEPTH_COMPONENT24 : GL_RGBA8, W, H);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, i ? GL_DEPTH_ATTACHMENT : GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, layer[i]); }
    glViewport(0, 0, W, H); glEnable(GL_DEPTH_TEST); glDepthFunc(GL_LEQUAL);
    float spots[N * 4]; for (int i = 0; i < N * 4; i++) spots[i] = i % 4 == 3 ? 1 : some(-1, 1);
    glGenVertexArrays(1, &list); glBindVertexArray(list); glGenBuffers(1, &box); glBindBuffer(GL_ARRAY_BUFFER, box);
    glBufferData(GL_ARRAY_BUFFER, sizeof spots, spots, GL_STATIC_DRAW); glVertexAttribPointer(0, 4, GL_FLOAT, 0, 0, 0); glEnableVertexAttribArray(0);
    GLuint both[2] = {
        program(HEAD "p.xyz = spot.xyz * vec3(1, 0.7, 1); p.xzw = p.yyy * lean.xyz + p.xyz; p.xyz = p.yyy * wind.xyz + p.xzw;"
            " q = p.yyyy * world[1]; q = world[0] * p.xxxx + q; p = world[2] * p.zzzz + q; p = p + world[3];" TAIL, "#version 330\nout vec4 c; void main() { c = vec4(0, 0, 0, 1); }"),
        program(HEAD "p.w = 0.0; q.x = spot.y * 0.7; p.xyz = q.xxx * lean.xyz; p = spot * vec4(1, 0.7, 1, 1) + p; p.xyz = q.xxx * wind.xyz + p.xyz;"
            " q = p.yyyy * world[1]; q = world[0] * p.xxxx + q; q = world[2] * p.zzzz + q; g = q + world[3]; p.xyz = world[3].xyz * p.www + q.xyz; shade = p.xz * 0.001; p = g;" TAIL,
            "#version 330\nin vec2 shade; out vec4 c; void main() { c = vec4(0, 1 - 0.1 * fract(shade.x + shade.y), 0, 1); }") };
    long black = 0, green = 0;
    for (int i = 0; i < 100; i++) {
        float a = some(0, 6), x = some(-500, 500), z = some(-500, 500), away = some(3, 12);
        float world[16] = { cosf(a), 0, -sinf(a), 0,  0, 1, 0, 0,  sinf(a), 0, cosf(a), 0,  x, 5, z, 1 };
        float b = some(0, 6), s = sinf(b), c = cosf(b), side = -(c * x - s * z), deep = away - (s * x + c * z); // the camera looks from any side
        float view[16] = { c, 0, -1.0006f * s, -s,  0, 1.5f, 0, 0,  -s, 0, -1.0006f * c, -c,  side, -8, -1.0006f * (deep - 2 * away) - 0.6f, 2 * away - deep };
        float lean[4] = { some(-0.2f, 0.2f), some(-0.1f, 0.1f), some(-0.2f, 0.2f) }, wind[4] = { some(-0.2f, 0.2f), some(-0.1f, 0.1f), some(-0.2f, 0.2f) };
        glClearColor(1, 0, 0, 1); glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
        for (int k = 0; k < 2; k++) { glUseProgram(both[k]); glUniform4fv(glGetUniformLocation(both[k], "world"), 4, world); glUniform4fv(glGetUniformLocation(both[k], "view"), 4, view);
            glUniform4fv(glGetUniformLocation(both[k], "lean"), 1, lean); glUniform4fv(glGetUniformLocation(both[k], "wind"), 1, wind); glDrawArrays(GL_TRIANGLES, 0, N); }
        glReadPixels(0, 0, W, H, GL_RGBA, GL_UNSIGNED_BYTE, seen);
        for (int k = 0; k < W * H * 4; k += 4) if (seen[k] < 100) { if (seen[k + 1] > 100) green++; else black++; }
    }
    if (n > 1) { printf("     without the grass fix %.1f%% of the leaf is black on this Mac (%ld black, %ld green, drawn by %s)\n", 100.0 * black / (black + green + 1), black, green, glGetString(GL_RENDERER)); return 0; }
    // GitHub's test Macs draw on the processor, which rounds in its own way. Android always gets the graphics chip.
    if (strstr((const char *)glGetString(GL_RENDERER), "Software")) { puts("ok   skipped: no graphics chip here"); return 0; }
    int good = green > 100000 && black == 0;
    printf("%s no black is left on leaves drawn twice (%ld black, %ld green)\n", good ? "ok  " : "FAIL", black, green);
    return !good;
}
