ENTRY(_start)

SECTIONS
{
    . = 0x40000000;

    .text : { *(.text.start) *(.text*) }
    .rodata : { *(.rodata*) }

    . = ALIGN(4096);
    _writable = .;
    .data : { *(.data*) *(.got*) }
    .bss : { *(.bss*) *(COMMON) }
    _end = .;

    ASSERT(_end <= 0x40010000, "program is larger than 65536 bytes")

    /DISCARD/ : { *(.comment) *(.note*) *(.eh_frame*) }
}
