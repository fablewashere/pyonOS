BITS 64

section .text.start progbits alloc exec nowrite align=16

global _start
global sys_print
global sys_call
global sys_read_key
global sys_ticks
global sys_poll_key
global sys_draw
global sys_clear
global sys_exit
global sys_jump
global cpu_halt
extern user_main
extern _writable
extern _end

_start:
    jmp near .go
    align 8
    dq _writable
    dq _end

.go:
    and rsp, -16
    call user_main
    xor edi, edi

sys_exit:
    xor eax, eax
    int 0x80
    jmp sys_exit

sys_call:
    mov rax, rdi
    mov rdi, rsi
    mov rsi, rdx
    mov rdx, rcx
    mov rcx, r8
    mov r8, r9
    int 0x80
    ret

sys_print:
    mov eax, 1
    int 0x80
    ret

sys_read_key:
    mov eax, 2
    int 0x80
    ret

sys_ticks:
    mov eax, 3
    int 0x80
    ret

sys_poll_key:
    mov eax, 4
    int 0x80
    ret

sys_draw:
    mov eax, 5
    int 0x80
    ret

sys_clear:
    mov eax, 6
    int 0x80
    ret

; sys_jump(entry, a, b): continue at entry with a and b in rdi and rsi
sys_jump:
    mov rax, rdi
    mov rdi, rsi
    mov rsi, rdx
    jmp rax

cpu_halt:
    mov edi, 2
    jmp sys_exit
