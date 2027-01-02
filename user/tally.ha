// Counts lines and characters.
export fn user_main() void = {
	if (sys_call(27, 0, 0, 0, 0, 0) == 0) {
		print("usage: view FILE | tally\n");
		return;
	};
	let lines = 0u64;
	let chars = 0u64;
	for (true) {
		const c = read_key();
		if (c == 0) {
			break;
		};
		chars += 1;
		if (c == '\n': u8) {
			lines += 1;
		};
	};
	print_num(lines);
	print(" lines, ");
	print_num(chars);
	print(" characters\n");
};
