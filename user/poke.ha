export fn user_main() void = {
	print("writing to my own code...\n");
	let code = 0x40000000u64: uintptr: *u8;
	*code = 0;
	print("that should not have worked\n");
};
