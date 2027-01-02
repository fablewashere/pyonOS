export fn user_main() void = {
	let name: [160]u8 = [0...];
	const path = &name: *opaque: *[*]u8;
	let n = arguments(path, len(name));
	if (n == 0) {
		let hello: [5]u8 = ['h': u8, 'e': u8, 'l': u8, 'l': u8, 'o': u8];
		for (let i = 0z; i < len(hello); i += 1) {
			name[i] = hello[i];
		};
		n = len(hello);
	};

	for (let i = 0; i < 2; i += 1) {
		const status = spawn(path, n, path, 0);
		if (status == FAILED) {
			print("could not start it\n");
			return;
		};
		print("child ended with code ");
		print_num(status);
		print("\n");
	};
	print("parent is still here\n");
};
