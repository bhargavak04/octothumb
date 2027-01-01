// Stops grass and other plants from blinking black in Free Fire's Standard and Ultra graphics.
//
// The game draws each plant twice: first in solid black, to mark how far away it is, then in colour. The colour only
// shows where both land at exactly the same distance. Both do the same sum, but the colour one also works out where the
// shadow falls, and Apple's graphics compiler then regroups the sum and rounds it differently. There the black stays.
// "invariant" is the graphics language's own word for "always round this the same way". The emulator loads this file
// next to itself, and it adds that word to each program that places shapes. Nothing in Android or in the game changes.
#define GL_SILENCE_DEPRECATION
#include <OpenGL/gl3.h>
#include <stdlib.h>
#include <string.h>

static void steady_glShaderSource(GLuint shader, GLsizei count, const GLchar *const *parts, const GLint *lengths) {
    GLint type = 0;
    glGetShaderiv(shader, GL_SHADER_TYPE, &type);
    if (type != GL_VERTEX_SHADER || count < 1 || !parts) { glShaderSource(shader, count, parts, lengths); return; }

    static const char word[] = "invariant gl_Position;\n";
    size_t size = 0;
    for (GLsizei i = 0; i < count; i++) size += lengths && lengths[i] >= 0 ? (size_t)lengths[i] : strlen(parts[i]);
    char *text = malloc(size + sizeof word), *end = text;
    if (!text) { glShaderSource(shader, count, parts, lengths); return; }
    for (GLsizei i = 0; i < count; i++) {
        size_t n = lengths && lengths[i] >= 0 ? (size_t)lengths[i] : strlen(parts[i]);
        memcpy(end, parts[i], n); end += n;
    }
    *end = 0;

    // The word goes after the lines that start with #, which must come first. Programs that already say it, or that
    // describe gl_Position in their own way, stay as they are.
    if (!strncmp(text, "#version", 8) && strstr(text, "gl_Position") && !strstr(text, "invariant") && !strstr(text, "gl_PerVertex")) {
        char *at = text;
        while (*at == '#' || *at == '\n') { char *line = strchr(at, '\n'); if (!line) break; at = line + 1; }
        memmove(at + sizeof word - 1, at, strlen(at) + 1);
        memcpy(at, word, sizeof word - 1);
    }
    const GLchar *whole = text;
    glShaderSource(shader, 1, &whole, NULL);
    free(text);
}

__attribute__((used, section("__DATA,__interpose"))) static const struct { const void *ours, *theirs; } swap = { (const void *)steady_glShaderSource, (const void *)glShaderSource };
