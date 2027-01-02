OUTPUT_FORMAT(elf64-x86-64)
ENTRY(_start)

SECTIONS
{
    . = 0x41000000;

    .text : { KEEP(*(.text.start)) *(.text*) }
    .rodata : { *(.rodata*) }
    .data : { *(.data*) *(.got*) }
    .bss : { *(.bss*) *(COMMON) . = ALIGN(16); heap_start = .; }
    ASSERT(heap_start <= 0x41400000, "doom is larger than 4 MiB")

    /DISCARD/ : { *(.comment) *(.note*) *(.eh_frame*) }
}
