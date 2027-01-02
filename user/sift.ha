// Keeps the lines that contain the given text.
export fn user_main() void = {
	if (sys_call(27, 0, 0, 0, 0, 0) == 0) {
		print("usage: view FILE | sift TEXT\n");
		return;
	};
	let want: [160]u8 = [0...];
	const n = arguments(&want: *opaque: *[*]u8, len(want));
	let text: [256]u8 = [0...];
	let used = 0z;
	for (true) {
		const c = read_key();
		if (c != 0 && c != '\n': u8) {
			if (used < len(text)) {
				text[used] = c;
				used += 1;
			};
			continue;
		};
		let found = false;
		for (let i = 0z; used > 0 && i + n <= used; i += 1) {
			let k = 0z;
			for (k < n && text[i + k] == want[k]) {
				k += 1;
			};
			if (k == n) {
				found = true;
				break;
			};
		};
		if (found) {
			for (let i = 0z; i < used; i += 1) {
				print_char(text[i]);
			};
			print("\n");
		};
		used = 0;
		if (c == 0) {
			break;
		};
	};
};
