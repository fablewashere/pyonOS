fn exception_name(vector: u64) str = {
	switch (vector) {
	case 0 => return "divide error";
	case 3 => return "breakpoint";
	case 6 => return "invalid opcode";
	case 8 => return "double fault";
	case 13 => return "general protection fault";
	case 14 => return "page fault";
	case => return "other";
	};
};

fn field(label: str, value: u64) void = {
	print(label);
	print_hex(value);
	print("\n");
};

export fn exception_handler(frame: *[*]u64) void = {
	const vector = frame[15];
	if (frame[18] & 3 == 3 && vector != 2 && vector != 8 && vector != 18) {
		print("program stopped: ");
		print(exception_name(vector));
		print("\n");
		field("rip    ", frame[17]);
		if (vector == 14) {
			field("cr2    ", read_cr2());
		};
		proc_exit(1);
	};
	print("\n*** KERNEL PANIC: ");
	print(exception_name(vector));
	print(" ***\n");
	field("vector ", vector);
	field("error  ", frame[16]);
	field("rip    ", frame[17]);
	if (vector == 14) {
		field("cr2    ", read_cr2());
	};
	screen_flush();
	cpu_halt();
};
