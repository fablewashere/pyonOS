// today: the date and time
export fn user_main() void = {
	let now: [19]u8 = [0...];
	if (sys_call(34, at(&now: *opaque: *[*]u8), 19, 0, 0, 0) == FAILED) {
		print("cannot read the clock\n");
		sys_exit(1);
	};
	sys_print(&now: *opaque: *[*]const u8, 19);
	print(" UTC\n");
};
