export fn user_main() void = {
	print("reading kernel memory...\n");
	const kernel = 0x100000u64: uintptr: *u64;
	if (*kernel == 0) {
		print("read zero\n");
	} else {
		print("that should not have worked\n");
	};
};
