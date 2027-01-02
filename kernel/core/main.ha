@symbol("serial_putc") fn serial_putc(c: u8) void;
@symbol("outb") fn outb(port: u16, val: u8) void;
@symbol("inb") fn inb(port: u16) u8;
@symbol("idt_init") fn idt_init() void;
@symbol("irq_init") fn irq_init() void;
@symbol("cpu_idle") fn cpu_idle() void;
@symbol("cpu_halt") fn cpu_halt() never;
@symbol("cpu_reboot") fn cpu_reboot() void;
@symbol("ticks_read") fn ticks_read() u64;
@symbol("kbd_read") fn kbd_read() u32;
@symbol("serial_read") fn serial_read() u32;
@symbol("read_cr2") fn read_cr2() u64;
@symbol("kernel_end_addr") fn kernel_end_addr() u64;
@symbol("trigger_divide_error") fn trigger_divide_error() void;
@symbol("trigger_page_fault") fn trigger_page_fault() void;

export fn kernel_main(mbinfo: u64) void = {
	console_clear();
	idt_init();
	mem_init(mbinfo);
	big_reserve();
	procs_init();
	video_init();
	disk_load();
	shell_init();
	users_init();
	theme_load();
	load_programs();
	disk_save();
	irq_init();

	ink = 0x0E00;
	print("Welcome to pyonOS!\n");
	ink = COLOR;
	print("Type 'guide' for a list of commands.\n\n");
	start_login();
	shell_run();
};
