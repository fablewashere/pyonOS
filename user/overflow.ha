fn dive(depth: u64) u64 = {
	let pad: [64]u8 = [1...];
	return dive(depth + 1) + pad[(depth % 64): size]: u64;
};

export fn user_main() void = {
	print("using up the stack...\n");
	print_num(dive(0));
};
