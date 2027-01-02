export fn user_main() void = {
	print("looping forever, press Ctrl+C to stop me\n");
	let count = 0u64;
	for (true) {
		count += 1;
	};
};
