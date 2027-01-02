#pragma once
#include <stddef.h>
#include <stdint.h>
extern char heap_start[];
#define heap_end ((char *)0x42700000)   // the 1 MiB above this is the stack
extern const unsigned char *wad_data;
extern size_t wad_size;
void console_write(const void *text, size_t n);
_Noreturn void sys_quit(int status);
