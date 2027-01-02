export fn user_main() void = {
	let args: [160]u8 = [0...];
	const path = &args: *opaque: *[*]u8;
	const n = arguments(path, len(args));
	let split = 0z;
	for (split < n && args[split] != ' ': u8) {
		split += 1;
	};
	let text_start = split;
	if (text_start < n) {
		text_start += 1;
	};
	const text = (&args[0]: uintptr + text_start: uintptr): *[*]u8;
	if (split == 0 || write_file(path, split, text, n - text_start) == FAILED) {
		print("usage: run note FILE TEXT\n");
	};
};
