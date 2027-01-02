// doomgeneric's platform layer for pyonOS, plus the program's entry point.
#include <stdlib.h>
#include "doomgeneric.h"
#include "doomkeys.h"
#include "pyonos.h"

const unsigned char *wad_data;
size_t wad_size;

static uint64_t syscall3(uint64_t number, uint64_t a, uint64_t b) {
    uint64_t result;
    __asm__ volatile("int $0x80" : "=a"(result) : "a"(number), "D"(a), "S"(b)
                     : "memory", "cc");
    return result;
}
void console_write(const void *text, size_t n) { syscall3(1, (uintptr_t)text, n); }
void sys_quit(int status) { for (;;) syscall3(0, status, 0); }

void DG_Init(void) {}
void DG_SetWindowTitle(const char *title) { (void)title; }
void DG_DrawFrame(void) { syscall3(46, (uintptr_t)DG_ScreenBuffer, 0); }
uint32_t DG_GetTicksMs(void) { return syscall3(3, 0, 0) * 10; }   // 100 Hz
void DG_SleepMs(uint32_t ms) { syscall3(33, (ms + 9) / 10, 0); }

// PS/2 set 1 scancodes 0x00-0x58 to Doom keys
static const unsigned char keys[0x59] = {
    0, KEY_ESCAPE, '1','2','3','4','5','6','7','8','9','0', KEY_MINUS, KEY_EQUALS,
    KEY_BACKSPACE, KEY_TAB, 'q','w','e','r','t','y','u','i','o','p','[',']',
    KEY_ENTER, KEY_FIRE, 'a','s','d','f','g','h','j','k','l',';','\'','`',
    KEY_RSHIFT, '\\', 'z','x','c','v','b','n','m', KEY_STRAFE_L, KEY_STRAFE_R,
    '/', KEY_RSHIFT, '*', KEY_LALT, KEY_USE, KEY_CAPSLOCK,
    KEY_F1, KEY_F2, KEY_F3, KEY_F4, KEY_F5, KEY_F6, KEY_F7, KEY_F8, KEY_F9,
    KEY_F10, [0x57] = KEY_F11, [0x58] = KEY_F12,
};

int DG_GetKey(int *pressed, unsigned char *key) {
    static int extended, releasing;
    static unsigned char held[256];
    uint64_t code;
    for (;;) {
        // the window lost focus, so let go of everything, one key per call
        if (releasing) {
            for (int k = 0; k < 256; k++)
                if (held[k]) {
                    held[k] = 0;
                    *pressed = 0;
                    *key = k;
                    return 1;
                }
            releasing = 0;
        }
        code = syscall3(47, 0, 0);
        if (code == 257) { releasing = 1; extended = 0; continue; }
        if (code >= 256) break;
        if (code == 0xE0) { extended = 1; continue; }
        int e = extended, make = code & 0x7F;
        extended = 0;
        unsigned char k = 0;
        if (e && make == 0x48) k = KEY_UPARROW;
        else if (e && make == 0x50) k = KEY_DOWNARROW;
        else if (e && make == 0x4B) k = KEY_LEFTARROW;
        else if (e && make == 0x4D) k = KEY_RIGHTARROW;
        else if (e && make == 0x2A) continue;   // fake shift around arrows
        else if (make < (int)sizeof(keys)) k = keys[make];
        if (!k) continue;
        *pressed = !(code & 0x80);
        *key = k;
        held[k] = *pressed;
        return 1;
    }
    return 0;
}

__attribute__((used, noreturn)) static void doom_main(const unsigned char *wad, size_t n) {
    static char *argv[] = { "doom", "-iwad", "doom1.wad", "-nogui", NULL };
    wad_data = wad;
    wad_size = n;
    doomgeneric_Create(4, argv);
    for (;;) doomgeneric_Tick();
}

// the launcher jumps here with the WAD in rdi and its length in rsi
__asm__(".section .text.start,\"ax\"\n"
        ".globl _start\n"
        "_start:\n"
        "    mov $0x42800000, %rsp\n"
        "    call doom_main\n"
        ".text\n");
