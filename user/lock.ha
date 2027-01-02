// lock: blanks the screen until your password is typed.
// Started with sys rights so it can read [sec[users.
export fn user_main() void = {
	sys_call(15, 0, 0, 0, 0, 0); // Ctrl+C must not unlock
	name_from(32);
	if (!load()) {
		sys_exit(1);
	};
	sys_clear();
	for (true) {
		ask_pass("locked. password: ");
		// nothing typed and no newline means there is no keyboard
		if (input_ended) {
			sys_exit(1);
		};
		if (pass_len > 0 && verify()) {
			break;
		};
	};
	sys_clear();
};
