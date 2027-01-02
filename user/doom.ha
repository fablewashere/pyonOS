// Starts Doom. The game itself is a C program (doom/), which the kernel maps
// into this process.

@symbol("sys_jump") fn sys_jump(entry: u64, a: u64, b: u64) never;

export fn user_main() void = {
	let info: [2]u64 = [0...];
	const entry = sys_call(45, (&info: *opaque: uintptr): u64, 0, 0, 0, 0);
	if (entry == FAILED) {
		return;
	};
	sys_jump(entry, info[0], info[1]);
};
