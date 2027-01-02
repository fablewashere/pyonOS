let panicking: bool = false;

export @symbol("kernel_panic") fn kernel_panic(
	path: *str,
	line: u64,
	col: u64,
	msg: str,
	code: u64,
) never = {
	if (!panicking) {
		panicking = true;
		print("\n*** KERNEL PANIC: ");
		print(msg);
		print(" ***\nat ");
		print(*path);
		print(":");
		print_dec(line);
		print(":");
		print_dec(col);
		print("\ncode ");
		print_dec(code);
		print("\n");
	};
	screen_flush();
	cpu_halt();
};
