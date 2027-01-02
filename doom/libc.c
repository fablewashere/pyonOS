// Just enough C library for doomgeneric on pyonOS.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <ctype.h>
#include "pyonos.h"

int errno;

void *memcpy(void *to, const void *from, size_t n) {
    void *d = to;
    __asm__ volatile("rep movsb" : "+D"(d), "+S"(from), "+c"(n) :: "memory");
    return to;
}
void *memset(void *to, int c, size_t n) {
    void *d = to;
    __asm__ volatile("rep stosb" : "+D"(d), "+c"(n) : "a"(c) : "memory");
    return to;
}
void *memmove(void *to, const void *from, size_t n) {
    unsigned char *d = to; const unsigned char *s = from;
    if (d <= s || d >= s + n) return memcpy(to, from, n);
    while (n--) d[n] = s[n];
    return to;
}
int memcmp(const void *a, const void *b, size_t n) {
    const unsigned char *x = a, *y = b;
    for (; n; n--, x++, y++) if (*x != *y) return *x - *y;
    return 0;
}
size_t strlen(const char *s) { size_t n = 0; while (s[n]) n++; return n; }
int strncmp(const char *a, const char *b, size_t n) {
    for (; n; n--, a++, b++)
        if (*a != *b || !*a) return (unsigned char)*a - (unsigned char)*b;
    return 0;
}
int strcmp(const char *a, const char *b) { return strncmp(a, b, SIZE_MAX); }
int strncasecmp(const char *a, const char *b, size_t n) {
    for (; n; n--, a++, b++) {
        int x = tolower((unsigned char)*a), y = tolower((unsigned char)*b);
        if (x != y || !x) return x - y;
    }
    return 0;
}
int strcasecmp(const char *a, const char *b) { return strncasecmp(a, b, SIZE_MAX); }
char *strcpy(char *to, const char *from) { memcpy(to, from, strlen(from) + 1); return to; }
char *strncpy(char *to, const char *from, size_t n) {
    size_t i = 0;
    for (; i < n && from[i]; i++) to[i] = from[i];
    for (; i < n; i++) to[i] = 0;
    return to;
}
char *strchr(const char *s, int c) {
    for (;; s++) { if (*s == (char)c) return (char *)s; if (!*s) return NULL; }
}
char *strrchr(const char *s, int c) {
    const char *found = NULL;
    for (;; s++) { if (*s == (char)c) found = s; if (!*s) return (char *)found; }
}
char *strstr(const char *s, const char *find) {
    size_t n = strlen(find);
    if (!n) return (char *)s;
    for (; *s; s++) if (!strncmp(s, find, n)) return (char *)s;
    return NULL;
}
char *strdup(const char *s) {
    char *p = malloc(strlen(s) + 1);
    return p ? strcpy(p, s) : NULL;
}

// ---- memory: first fit over a bump allocator. Doom runs its own zone. ----
typedef struct block { size_t size; struct block *next; } block;  // 16 bytes
static block *free_list;
static char *brk_at;

void *malloc(size_t n) {
    n = (n + 15) & ~(size_t)15;
    for (block **p = &free_list; *p; p = &(*p)->next)
        if ((*p)->size >= n) { block *b = *p; *p = b->next; return b + 1; }
    if (!brk_at) brk_at = heap_start;
    if (n > (size_t)(heap_end - brk_at) || (size_t)(heap_end - brk_at) - n < sizeof(block))
        return NULL;
    block *b = (block *)brk_at;
    brk_at += sizeof(block) + n;
    b->size = n;
    return b + 1;
}
void free(void *p) {
    if (!p) return;
    block *b = (block *)p - 1;
    b->next = free_list;
    free_list = b;
}
void *calloc(size_t a, size_t b) {
    if (b && a > SIZE_MAX / b) return NULL;
    void *p = malloc(a * b);
    if (p) memset(p, 0, a * b);
    return p;
}
void *realloc(void *p, size_t n) {
    if (!p) return malloc(n);
    size_t old = ((block *)p - 1)->size;
    if (old >= n) return p;
    void *q = malloc(n);
    if (q) { memcpy(q, p, old); free(p); }
    return q;
}

// ---- numbers ----
long strtol(const char *s, char **end, int base) {
    while (isspace((unsigned char)*s)) s++;
    int neg = *s == '-';
    if (*s == '-' || *s == '+') s++;
    if ((base == 0 || base == 16) && s[0] == '0' && (s[1] | 32) == 'x') { s += 2; base = 16; }
    if (base == 0) base = *s == '0' ? 8 : 10;
    long v = 0;
    for (;; s++) {
        int d = isdigit((unsigned char)*s) ? *s - '0'
              : isalpha((unsigned char)*s) ? (*s | 32) - 'a' + 10 : 99;
        if (d >= base) break;
        v = v * base + d;
    }
    if (end) *end = (char *)s;
    return neg ? -v : v;
}
int atoi(const char *s) { return strtol(s, NULL, 10); }
int abs(int v) { return v < 0 ? -v : v; }

// Only the conversions Doom uses: %d %i %x %o %s, literals and spaces.
int sscanf(const char *s, const char *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    int count = 0;
    while (*fmt) {
        if (isspace((unsigned char)*fmt)) {
            while (isspace((unsigned char)*s)) s++;
            fmt++;
        } else if (*fmt == '%') {
            fmt++;
            while (isspace((unsigned char)*s)) s++;
            if (!*s) break;
            if (*fmt == 's') {
                char *to = va_arg(ap, char *);
                while (*s && !isspace((unsigned char)*s)) *to++ = *s++;
                *to = 0;
            } else {
                char *end;
                int base = *fmt == 'x' ? 16 : *fmt == 'o' ? 8 : *fmt == 'i' ? 0 : 10;
                long v = strtol(s, &end, base);
                if (end == s) break;
                *va_arg(ap, int *) = v;
                s = end;
            }
            fmt++;
            count++;
        } else {
            if (*s != *fmt) break;
            s++; fmt++;
        }
    }
    va_end(ap);
    return count;
}

// ---- formatting: no %f, since there is no floating point here ----
int vsnprintf(char *to, size_t n, const char *fmt, va_list ap) {
    size_t len = 0;
#define PUT(c) do { if (len + 1 < n) to[len] = (c); len++; } while (0)
    for (; *fmt; fmt++) {
        if (*fmt != '%') { PUT(*fmt); continue; }
        int left = 0, zero = 0, width = 0, prec = -1, wide = 0;
        for (fmt++; *fmt == '-' || *fmt == '0' || *fmt == '+' || *fmt == ' ' || *fmt == '#'; fmt++) {
            if (*fmt == '-') left = 1;
            if (*fmt == '0') zero = 1;
        }
        if (*fmt == '*') { width = va_arg(ap, int); fmt++; }
        else while (isdigit((unsigned char)*fmt)) width = width * 10 + *fmt++ - '0';
        if (*fmt == '.') {
            fmt++; prec = 0;
            if (*fmt == '*') { prec = va_arg(ap, int); fmt++; }
            else while (isdigit((unsigned char)*fmt)) prec = prec * 10 + *fmt++ - '0';
        }
        while (*fmt == 'l' || *fmt == 'z' || *fmt == 'h') { if (*fmt != 'h') wide = 1; fmt++; }
        char buf[32], one;
        const char *body = buf;
        const char *sign = "";
        int blen = 0, zeros = 0;
        if (*fmt == 's') {
            body = va_arg(ap, const char *);
            if (!body) body = "(null)";
            while ((prec < 0 || blen < prec) && body[blen]) blen++;
        } else if (*fmt == 'c') {
            one = va_arg(ap, int); body = &one; blen = 1;
        } else if (*fmt && strchr("diuxXp", *fmt)) {
            unsigned long v; unsigned base = 10;
            if (*fmt == 'd' || *fmt == 'i') {
                long x = wide ? va_arg(ap, long) : va_arg(ap, int);
                if (x < 0) { sign = "-"; v = -(unsigned long)x; } else v = x;
            } else if (*fmt == 'p') {
                v = (uintptr_t)va_arg(ap, void *); base = 16; sign = "0x";
            } else {
                v = wide ? va_arg(ap, unsigned long) : va_arg(ap, unsigned);
                if (*fmt != 'u') base = 16;
            }
            const char *digits = *fmt == 'X' ? "0123456789ABCDEF" : "0123456789abcdef";
            int at = sizeof(buf);
            do { buf[--at] = digits[v % base]; v /= base; } while (v);
            body = buf + at; blen = sizeof(buf) - at;
            if (prec > blen) zeros = prec - blen;
            else if (zero && !left && prec < 0) zeros = width - blen - (int)strlen(sign);
        } else {
            if (!*fmt) break;
            one = *fmt; body = &one; blen = 1;
        }
        if (zeros < 0) zeros = 0;
        int pad = width - blen - zeros - (int)strlen(sign);
        if (!left) while (pad-- > 0) PUT(' ');
        while (*sign) PUT(*sign++);
        while (zeros-- > 0) PUT('0');
        for (int i = 0; i < blen; i++) PUT(body[i]);
        while (pad-- > 0) PUT(' ');
    }
#undef PUT
    if (n) to[len < n ? len : n - 1] = 0;
    return len;
}
int snprintf(char *to, size_t n, const char *fmt, ...) {
    va_list ap; va_start(ap, fmt); int r = vsnprintf(to, n, fmt, ap); va_end(ap); return r;
}
int sprintf(char *to, const char *fmt, ...) {
    va_list ap; va_start(ap, fmt); int r = vsnprintf(to, SIZE_MAX, fmt, ap); va_end(ap); return r;
}

// ---- files: the WAD in memory, and the console. Nothing can be written. ----
struct FILE { const unsigned char *data; size_t size, at; int console, used; };
static FILE console = { .console = 1 };
FILE *stdin = &console, *stdout = &console, *stderr = &console;
static FILE open_files[8];

FILE *fopen(const char *path, const char *mode) {
    const char *slash = strrchr(path, '/');
    if (mode[0] != 'r' || strcasecmp(slash ? slash + 1 : path, "doom1.wad")) return NULL;
    for (int i = 0; i < 8; i++)
        if (!open_files[i].used) {
            open_files[i] = (FILE){ .data = wad_data, .size = wad_size, .used = 1 };
            return &open_files[i];
        }
    return NULL;
}
int fclose(FILE *f) { f->used = 0; return 0; }
size_t fread(void *to, size_t size, size_t n, FILE *f) {
    if (!size || f->console || f->at >= f->size) return 0;
    size_t whole = (f->size - f->at) / size;
    if (n > whole) n = whole;
    memcpy(to, f->data + f->at, n * size);
    f->at += n * size;
    return n;
}
size_t fwrite(const void *from, size_t size, size_t n, FILE *f) {
    if (!f->console) return 0;
    console_write(from, size * n);
    return n;
}
int fseek(FILE *f, long to, int whence) {
    long base = whence == SEEK_SET ? 0 : whence == SEEK_CUR ? (long)f->at : (long)f->size;
    if (base + to < 0) return -1;
    f->at = base + to;
    return 0;
}
long ftell(FILE *f) { return f->at; }
int feof(FILE *f) { return f->at >= f->size; }
int fflush(FILE *f) { (void)f; return 0; }
int vfprintf(FILE *f, const char *fmt, va_list ap) {
    char buf[512];
    int r = vsnprintf(buf, sizeof(buf), fmt, ap);
    fwrite(buf, 1, strlen(buf), f);
    return r;
}
int fprintf(FILE *f, const char *fmt, ...) {
    va_list ap; va_start(ap, fmt); int r = vfprintf(f, fmt, ap); va_end(ap); return r;
}
int printf(const char *fmt, ...) {
    va_list ap; va_start(ap, fmt); int r = vfprintf(stdout, fmt, ap); va_end(ap); return r;
}
int puts(const char *s) { console_write(s, strlen(s)); console_write("\n", 1); return 0; }
int putchar(int c) { char ch = c; console_write(&ch, 1); return c; }

int remove(const char *path) { (void)path; return -1; }
int rename(const char *a, const char *b) { (void)a; (void)b; return -1; }
int mkdir(const char *path, int mode) { (void)path; (void)mode; return -1; }
char *getenv(const char *name) { (void)name; return NULL; }
int system(const char *cmd) { (void)cmd; return -1; }
int isatty(int fd) { (void)fd; return 1; }
void exit(int status) { sys_quit(status); }
void abort(void) { sys_quit(134); }
