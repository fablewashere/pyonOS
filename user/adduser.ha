// prv adduser NAME
export fn user_main() void = {
	need_sys("run it as: prv adduser NAME\n");
	read_args();
	if (!word_to_name() || !name_ok()) {
		print("usage: prv adduser NAME (lowercase letters and digits)\n");
		sys_exit(1);
	};
	if (name_is_word("sys") || find_user() != DB_LEN) {
		print("that account exists\n");
		sys_exit(1);
	};
	if (!choose_password() || !set_password()) {
		print("account not created\n");
		sys_exit(1);
	};
};
