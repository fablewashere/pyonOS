// Shows the first N lines (10 if no number is given).
export fn user_main() void = {
	if (sys_call(27, 0, 0, 0, 0, 0) == 0) {
		print("usage: view FILE | first N\n");
		return;
	};
	let args: [160]u8 = [0...];
	const n = arguments(&args: *opaque: *[*]u8, len(args));
	let want = 0u64;
	for (let i = 0z; i < n && args[i] >= '0': u8 && args[i] <= '9': u8;
			i += 1) {
		want = want * 10 + (args[i] - '0': u8): u64;
	};
	if (want == 0) {
		want = 10;
	};
	for (want > 0) {
		const c = read_key();
		if (c == 0) {
			break;
		};
		print_char(c);
		if (c == '\n': u8) {
			want -= 1;
		};
	};
};
