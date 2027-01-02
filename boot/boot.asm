BITS 32

section .multiboot2
align 8

multiboot2_header:
    dd 0xe85250d6
    dd 0
    dd multiboot2_header_end - multiboot2_header
    dd -(0xe85250d6 + (multiboot2_header_end - multiboot2_header))

    dw 5
    dw 0
    dd 20
    dd 1920
    dd 1080
    dd 32
    dd 0

    dw 0
    dw 0
    dd 8

multiboot2_header_end:

section .text
align 16

global _start
global serial_putc
global cpu_halt
global cpu_brand
global read_cr3
global write_cr3
extern syscall_handler
extern preempt
extern after_syscall
global switch_context
global user_start_addr
global set_rsp0
global kill_take
global input_pending
global outb
global mouse_read
global serial_set_mute
global inb
global irq_init
global cpu_idle
global ticks_read
global kbd_read
global serial_read
global read_cr2
global kernel_end_addr
global trigger_page_fault
global cpu_reboot
global ata_read_data
global ata_write_data
extern kernel_end
global idt_init
global trigger_divide_error

extern kernel_main
extern exception_handler

_start:
    cli
    cld

    cmp eax, 0x36d76289
    jne halt

    mov esp, stack_top

    mov edi, pml4
    mov ecx, 6144
    xor eax, eax
    rep stosd

    mov dword [pml4], pdpt + 3
    mov dword [pdpt], page_directory + 3
    mov dword [pdpt + 8], page_directory + 0x1003
    mov dword [pdpt + 16], page_directory + 0x2003
    mov dword [pdpt + 24], page_directory + 0x3003

    mov edi, page_directory
    mov eax, 0x83
    mov ecx, 2048

.map_pages:
    mov dword [edi], eax
    mov dword [edi + 4], 0
    add eax, 0x200000
    add edi, 8
    loop .map_pages

    mov eax, stack_guard
    and eax, 0xFFE00000
    or eax, 3
    mov edi, guard_pt
    mov ecx, 512

.map_small:
    mov dword [edi], eax
    mov dword [edi + 4], 0
    add eax, 0x1000
    add edi, 8
    loop .map_small

    mov eax, stack_guard
    shr eax, 12
    and eax, 511
    mov dword [guard_pt + eax * 8], 0

    mov eax, stack_guard
    shr eax, 21
    mov dword [page_directory + eax * 8], guard_pt + 3

    ; leave page 0 unmapped so null dereferences fault
    test eax, eax
    jnz .low_table
    mov dword [guard_pt], 0
    jmp .low_done

.low_table:
    mov edi, low_pt
    mov eax, 3
    mov ecx, 512

.map_low:
    mov dword [edi], eax
    mov dword [edi + 4], 0
    add eax, 0x1000
    add edi, 8
    loop .map_low

    mov dword [low_pt], 0
    mov dword [page_directory], low_pt + 3

.low_done:

    mov eax, cr4
    or eax, 1 << 5
    mov cr4, eax

    mov ecx, 0xC0000080
    rdmsr
    or eax, (1 << 8) | (1 << 11)        ; long mode, no-execute
    wrmsr

    mov eax, pml4
    mov cr3, eax

    mov eax, cr0
    or eax, 1 << 31
    mov cr0, eax

    lgdt [gdt64_pointer]
    jmp 0x08:long_mode_start

halt:
    cli
    hlt
    jmp halt

BITS 64

long_mode_start:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    xor ax, ax
    mov fs, ax
    mov gs, ax

    mov rsp, stack_top
    and rsp, -16
    cld

    lea rax, [rel df_stack_top]
    mov [rel tss + 36], rax
    lea rax, [rel int_stack_top]
    mov [rel tss + 4], rax
    mov word [rel tss + 102], 104

    lea rax, [rel tss]
    mov word [gdt64 + 0x18], 103
    mov [gdt64 + 0x1A], ax
    shr rax, 16
    mov [gdt64 + 0x1C], al
    mov byte [gdt64 + 0x1D], 0x89
    mov byte [gdt64 + 0x1E], 0
    mov [gdt64 + 0x1F], ah
    shr rax, 16
    mov [gdt64 + 0x20], eax
    mov dword [gdt64 + 0x24], 0
    mov ax, 0x18
    ltr ax

    call serial_init
    mov edi, ebx
    call kernel_main

.kernel_halt:
    cli
    hlt
    jmp .kernel_halt

outb:
    mov dx, di
    mov al, sil
    out dx, al
    ret

inb:
    mov dx, di
    xor eax, eax
    in al, dx
    ret

set_gate:
    shl rdi, 4
    lea rdx, [rel idt]
    add rdi, rdx
    mov [rdi], ax
    mov word [rdi + 2], 0x08
    mov byte [rdi + 4], 0
    mov byte [rdi + 5], 0x8E
    shr rax, 16
    mov [rdi + 6], ax
    shr rax, 16
    mov [rdi + 8], eax
    mov dword [rdi + 12], 0
    ret

%macro GATE 2
    mov edi, %1
    lea rax, [rel %2]
    call set_gate
%endmacro

%macro PORT 2
    mov al, %2
    out %1, al
%endmacro

irq_init:
    GATE 32, irq_timer
    GATE 33, irq_keyboard
    GATE 36, irq_serial
    GATE 39, irq_spurious7
    GATE 44, irq_mouse
    GATE 47, irq_spurious15

    PORT 0x20, 0x11
    PORT 0xA0, 0x11
    PORT 0x21, 0x20
    PORT 0xA1, 0x28
    PORT 0x21, 0x04
    PORT 0xA1, 0x02
    PORT 0x21, 0x01
    PORT 0xA1, 0x01
    PORT 0x21, 0xE8                     ; timer, keyboard, cascade, serial
    PORT 0xA1, 0xEF                     ; mouse (IRQ 12)

    PORT 0x43, 0x36
    PORT 0x40, 0x9C
    PORT 0x40, 0x2E

    in al, 0x60
    mov dx, 0x3F9
    mov al, 1                           ; interrupt on received data
    out dx, al
    call serial_drain
    call mouse_init
    sti
    ret

; Waits until the PS/2 controller takes input. Gives up after a while.
ps2_wait_in:
    mov ecx, 100000
.next:
    in al, 0x64
    test al, 2
    jz .done
    loop .next
.done:
    ret

ps2_wait_out:
    mov ecx, 100000
.next:
    in al, 0x64
    test al, 1
    jnz .done
    loop .next
.done:
    ret

; sil = byte for the mouse. Reads back the acknowledgement.
mouse_send:
    call ps2_wait_in
    PORT 0x64, 0xD4
    call ps2_wait_in
    mov al, sil
    out 0x60, al
    call ps2_wait_out
    in al, 0x60
    ret

mouse_init:
    call ps2_wait_in
    PORT 0x64, 0xA8                     ; enable the second port
    call ps2_wait_in
    PORT 0x64, 0x20                     ; read the configuration byte
    call ps2_wait_out
    in al, 0x60
    or al, 2                            ; raise IRQ 12
    and al, 0xDF                        ; mouse clock on
    mov dl, al
    call ps2_wait_in
    PORT 0x64, 0x60
    call ps2_wait_in
    mov al, dl
    out 0x60, al
    mov sil, 0xF6                       ; defaults
    call mouse_send
    mov sil, 0xF4                       ; start reporting
    call mouse_send
    ret

irq_mouse:
    push rax
    push rcx
    push rdx
    in al, 0x60
    movzx ecx, byte [rel mouse_head]
    mov dl, cl
    inc dl
    cmp dl, [rel mouse_tail]            ; full: drop the byte
    je .eoi
    lea rdx, [rel mouse_buf]
    mov [rdx + rcx], al
    inc byte [rel mouse_head]
.eoi:
    PORT 0xA0, 0x20
    PORT 0x20, 0x20
    pop rdx
    pop rcx
    pop rax
    iretq

mouse_read:
    mov al, [rel mouse_tail]
    cmp al, [rel mouse_head]
    je .empty
    movzx ecx, al
    lea rdx, [rel mouse_buf]
    movzx eax, byte [rdx + rcx]
    inc byte [rel mouse_tail]
    ret
.empty:
    mov eax, 256
    ret

serial_set_mute:
    mov [rel serial_muted], dil
    ret

irq_timer:
    push rax
    inc qword [rel ticks]
    PORT 0x20, 0x20
    test byte [rsp + 16], 3             ; only user code is preempted
    jz .done
    push rcx
    push rdx
    push rsi
    push rdi
    push r8
    push r9
    push r10
    push r11
    cld
    call preempt
    pop r11
    pop r10
    pop r9
    pop r8
    pop rdi
    pop rsi
    pop rdx
    pop rcx

.done:
    pop rax
    iretq

irq_keyboard:
    push rax
    push rbx
    push rcx
    in al, 0x60
    cmp al, 0x1D
    jne .not_down
    mov byte [rel ctrl_down], 1

.not_down:
    cmp al, 0x9D
    jne .not_up
    mov byte [rel ctrl_down], 0

.not_up:
    cmp al, 0x2E
    jne .store
    cmp byte [rel ctrl_down], 0
    je .store
    mov byte [rel kill_requested], 1

.store:
    movzx ebx, byte [rel kbd_head]
    lea rcx, [rel kbd_buf]
    mov [rcx + rbx], al
    inc byte [rel kbd_head]
    PORT 0x20, 0x20
    pop rcx
    pop rbx
    pop rax
    iretq

irq_serial:
    push rax
    push rcx
    push rdx
    call serial_drain
    PORT 0x20, 0x20
    pop rdx
    pop rcx
    pop rax
    iretq

; move received bytes into the ring; clobbers rax, rcx, rdx
serial_drain:
    mov dx, 0x3FD
    in al, dx
    test al, 1
    jz .done
    mov dx, 0x3F8
    in al, dx
    cmp al, 3                           ; Ctrl+C
    jne .store
    mov byte [rel kill_requested], 1

.store:
    movzx ecx, byte [rel ser_head]
    mov dl, cl
    inc dl
    cmp dl, [rel ser_tail]              ; full: drop the byte
    je serial_drain
    lea rdx, [rel ser_buf]
    mov [rdx + rcx], al
    inc byte [rel ser_head]
    jmp serial_drain

.done:
    ret

serial_read:
    mov al, [rel ser_tail]
    cmp al, [rel ser_head]
    je .empty
    movzx ecx, al
    lea rdx, [rel ser_buf]
    movzx eax, byte [rdx + rcx]
    inc byte [rel ser_tail]
    ret
.empty:
    mov eax, 256
    ret

irq_spurious7:
    iretq

irq_spurious15:
    push rax
    PORT 0x20, 0x20
    pop rax
    iretq

kbd_read:
    mov al, [rel kbd_tail]
    cmp al, [rel kbd_head]
    je .empty
    movzx ecx, al
    lea rdx, [rel kbd_buf]
    movzx eax, byte [rdx + rcx]
    inc byte [rel kbd_tail]
    ret
.empty:
    mov eax, 256
    ret

cpu_idle:
    sti
    hlt
    ret

ticks_read:
    mov rax, [rel ticks]
    ret

read_cr2:
    mov rax, cr2
    ret

kernel_end_addr:
    lea rax, [rel kernel_end]
    ret

trigger_page_fault:
    mov rax, 0x100000000
    mov rax, [rax]
    ret

cpu_reboot:
    mov al, 0xFE
    out 0x64, al
    jmp cpu_halt

ata_read_data:
    mov dx, 0x1F0
    mov ecx, 256
    cld
    rep insw
    ret

ata_write_data:
    mov rsi, rdi
    mov dx, 0x1F0
    mov ecx, 256
    cld
.next:
    lodsw
    out dx, ax
    loop .next
    ret

cpu_halt:
    cli
    hlt
    jmp cpu_halt

cpu_brand:
    push rbx
    mov eax, 0x80000000
    cpuid
    cmp eax, 0x80000004
    jb .done
    mov esi, 0x80000002

.leaf:
    mov eax, esi
    cpuid
    mov [rdi], eax
    mov [rdi + 4], ebx
    mov [rdi + 8], ecx
    mov [rdi + 12], edx
    add rdi, 16
    inc esi
    cmp esi, 0x80000004
    jbe .leaf

.done:
    pop rbx
    ret

kill_take:
    xor eax, eax
    xchg al, [rel kill_requested]
    ret

input_pending:
    xor eax, eax
    mov cl, [rel kbd_tail]
    cmp cl, [rel kbd_head]
    jne .yes
    mov cl, [rel ser_tail]
    cmp cl, [rel ser_head]
    je .done
.yes:
    mov eax, 1
.done:
    ret

set_rsp0:
    mov [rel tss + 4], rdi
    ret

; switch_context(address to save rsp in, rsp to load)
switch_context:
    push rbp
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov [rdi], rsp
    mov rsp, rsi
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; first thing a new process runs; its stack holds an iretq frame
user_start:
    xor eax, eax
    xor ebx, ebx
    xor ecx, ecx
    xor edx, edx
    xor esi, esi
    xor edi, edi
    xor ebp, ebp
    xor r8d, r8d
    xor r9d, r9d
    xor r10d, r10d
    xor r11d, r11d
    xor r12d, r12d
    xor r13d, r13d
    xor r14d, r14d
    xor r15d, r15d
    iretq

user_start_addr:
    lea rax, [rel user_start]
    ret

read_cr3:
    mov rax, cr3
    ret

write_cr3:
    mov cr3, rdi
    ret

syscall_entry:
    cld
    push rcx
    push rdx
    push rsi
    push rdi
    push r8
    push r9
    push r10
    push r11
    sub rsp, 8

    mov r9, r8
    mov r8, rcx
    mov rcx, rdx
    mov rdx, rsi
    mov rsi, rdi
    mov rdi, rax
    call syscall_handler
    mov [rsp], rax
    call after_syscall
    mov rax, [rsp]

    add rsp, 8
    pop r11
    pop r10
    pop r9
    pop r8
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    iretq

serial_init:
    mov dx, 0x3F9
    xor al, al
    out dx, al

    mov dx, 0x3FB
    mov al, 0x80
    out dx, al

    mov dx, 0x3F8
    mov al, 0x03
    out dx, al

    mov dx, 0x3F9
    xor al, al
    out dx, al

    mov dx, 0x3FB
    mov al, 0x03
    out dx, al

    mov dx, 0x3FA
    mov al, 0xC7
    out dx, al

    mov dx, 0x3FC
    mov al, 0x0B
    out dx, al

    ret

serial_putc:
    cmp byte [rel serial_muted], 0
    je .wait
    ret
.wait:
    mov dx, 0x3FD
    in al, dx
    test al, 0x20
    jz .wait

    mov dx, 0x3F8
    mov al, dil
    out dx, al

    ret

trigger_divide_error:
    xor rdx, rdx
    mov rax, 1
    xor rcx, rcx
    div rcx
    ret

idt_init:
    lea r8, [rel idt]
    lea r9, [rel isr_default]
    mov ecx, 256

.idt_fill:
    mov rax, r9
    mov word [r8], ax
    mov word [r8 + 2], 0x08
    mov byte [r8 + 4], 0
    mov byte [r8 + 5], 0x8E
    shr rax, 16
    mov word [r8 + 6], ax
    shr rax, 16
    mov dword [r8 + 8], eax
    mov dword [r8 + 12], 0
    add r8, 16
    loop .idt_fill

    lea rsi, [rel isr_stub_table]
    lea rdi, [rel idt]
    mov ecx, 32

.idt_exceptions:
    mov rax, [rsi]
    mov word [rdi], ax
    mov word [rdi + 2], 0x08
    mov byte [rdi + 4], 0
    mov byte [rdi + 5], 0x8E
    shr rax, 16
    mov word [rdi + 6], ax
    shr rax, 16
    mov dword [rdi + 8], eax
    mov dword [rdi + 12], 0
    add rsi, 8
    add rdi, 16
    loop .idt_exceptions

    mov byte [rel idt + 8 * 16 + 4], 1

    mov edi, 0x80
    lea rax, [rel syscall_entry]
    call set_gate
    mov byte [rel idt + 0x80 * 16 + 5], 0xEE

    lidt [rel idt_pointer]
    ret

isr_default:
    push qword 0
    push qword 255
    jmp isr_common

%macro ISR_NOERR 1
isr%1:
    push qword 0
    push qword %1
    jmp isr_common
%endmacro

%macro ISR_ERR 1
isr%1:
    push qword %1
    jmp isr_common
%endmacro

ISR_NOERR 0
ISR_NOERR 1
ISR_NOERR 2
ISR_NOERR 3
ISR_NOERR 4
ISR_NOERR 5
ISR_NOERR 6
ISR_NOERR 7
ISR_ERR 8
ISR_NOERR 9
ISR_ERR 10
ISR_ERR 11
ISR_ERR 12
ISR_ERR 13
ISR_ERR 14
ISR_NOERR 15
ISR_NOERR 16
ISR_ERR 17
ISR_NOERR 18
ISR_NOERR 19
ISR_NOERR 20
ISR_ERR 21
ISR_NOERR 22
ISR_NOERR 23
ISR_NOERR 24
ISR_NOERR 25
ISR_NOERR 26
ISR_NOERR 27
ISR_NOERR 28
ISR_ERR 29
ISR_ERR 30
ISR_NOERR 31

isr_common:
    cld

    push rax
    push rbx
    push rcx
    push rdx
    push rbp
    push rsi
    push rdi
    push r8
    push r9
    push r10
    push r11
    push r12
    push r13
    push r14
    push r15

    mov r12, rsp
    and rsp, -16

    mov rdi, r12
    call exception_handler

.exception_halt:
    cli
    hlt
    jmp .exception_halt

section .data
align 8

gdt64:
    dq 0
    dq 0x00AF9A000000FFFF
    dq 0x00AF92000000FFFF

    dq 0, 0

    dq 0x0000F20000000000
    dq 0x0020FA0000000000

gdt64_end:

gdt64_pointer:
    dw gdt64_end - gdt64 - 1
    dd gdt64

align 8

isr_stub_table:
    dq isr0
    dq isr1
    dq isr2
    dq isr3
    dq isr4
    dq isr5
    dq isr6
    dq isr7
    dq isr8
    dq isr9
    dq isr10
    dq isr11
    dq isr12
    dq isr13
    dq isr14
    dq isr15
    dq isr16
    dq isr17
    dq isr18
    dq isr19
    dq isr20
    dq isr21
    dq isr22
    dq isr23
    dq isr24
    dq isr25
    dq isr26
    dq isr27
    dq isr28
    dq isr29
    dq isr30
    dq isr31

section .bss
align 4096

idt:
    resb 4096

align 4096

pml4:
    resb 4096

pdpt:
    resb 4096

page_directory:
    resb 16384

align 4096

guard_pt:
    resb 4096

low_pt:
    resb 4096

stack_guard:
    resb 4096

stack_bottom:
    resb 16384

stack_top:

df_stack:
    resb 4096
df_stack_top:

alignb 16
int_stack:
    resb 8192
int_stack_top:

kill_requested:
    resb 1

ctrl_down:
    resb 1

tss:
    resb 104

section .rodata
align 8

idt_pointer:
    dw 4095
    dq idt

section .bss
ticks:    resq 1
kbd_head: resb 1
kbd_tail: resb 1
kbd_buf:  resb 256
ser_head: resb 1
ser_tail: resb 1
ser_buf:  resb 256
mouse_head: resb 1
mouse_tail: resb 1
mouse_buf:  resb 256
serial_muted: resb 1

section .note.GNU-stack noalloc noexec nowrite progbits
