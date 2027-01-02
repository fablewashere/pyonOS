// whoami: prints the account you are using.
export fn user_main() void = {
	let own: [16]u8 = [0...];
	const n = sys_call(30, at(&own: *opaque: *[*]u8), 16, 0, 0, 0);
	if (n != FAILED) {
		sys_print(&own: *opaque: *[*]const u8, n: size);
		print("\n");
	};
};
