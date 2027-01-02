#pragma once
#include <stddef.h>
void *malloc(size_t n);
void *calloc(size_t a, size_t b);
void *realloc(void *p, size_t n);
void free(void *p);
_Noreturn void exit(int status);
_Noreturn void abort(void);
int atoi(const char *s);
long strtol(const char *s, char **end, int base);
int abs(int v);
char *getenv(const char *name);
int system(const char *cmd);
