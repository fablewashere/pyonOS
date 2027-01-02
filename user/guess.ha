fn read_number() u64 = {
	let value = 0u64;
	let digits = 0;
	for (true) {
		const c = read_key();
		if (c == CTRL_Q) {
			print("\nbye!\n");
			sys_exit(0);
		} else if (c == '\n': u8 && digits > 0) {
			print("\n");
			return value;
		} else if (c == 0x08 && digits > 0) {
			value /= 10;
			digits -= 1;
			print_char(c);
			print_char(' ': u8);
			print_char(c);
		} else if (c >= '0': u8 && c <= '9': u8 && digits < 3) {
			value = value * 10 + (c - '0': u8): u64;
			digits += 1;
			print_char(c);
		};
	};
};

export fn user_main() void = {
	print("Yuki wants to play! Press any key (Ctrl+Q quits).\n");
	if (read_key() == CTRL_Q) {
		return;
	};

	const secret = sys_ticks() % 100 + 1;
	let tries = 0u64;
	print("Yuki is thinking of a number from 1 to 100.\n");
	for (true) {
		print("your guess: ");
		const guess = read_number();
		tries += 1;
		if (guess < secret) {
			print("higher!\n");
		} else if (guess > secret) {
			print("lower!\n");
		} else {
			break;
		};
	};
	print("you got it! tries: ");
	print_num(tries);
	print("\n");
};
