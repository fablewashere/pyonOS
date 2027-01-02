// passwd: change your own password. "prv passwd NAME" resets someone else's.
// Started with sys rights so it can write [sec[users.
export fn user_main() void = {
	read_args();
	name_from(32);
	const admin = name_is_word("sys");
	if (word_to_name()) {
		if (!admin) {
			print("only sys can do that: prv passwd NAME\n");
			sys_exit(1);
		};
		if (!load() || find_user() == DB_LEN) {
			print("no such account\n");
			sys_exit(1);
		};
	} else {
		name_from(32);
		ask_pass("current password: ");
		if (!load() || !verify()) {
			sys_exit(1);
		};
	};
	if (choose_password() && !set_password()) {
		print("could not save\n");
		sys_exit(1);
	};
};
