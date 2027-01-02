// prv admin NAME [off]: who may use prv.
export fn user_main() void = {
	need_sys("run it as: prv admin NAME [off]\n");
	read_args();
	if (!word_to_name() || find_user() == DB_LEN) {
		print("no such account\n");
		sys_exit(1);
	};
	if (name_is_word("sys")) {
		print("sys is always an admin\n");
		return;
	};
	const word = next_word();
	const off = word.1 - word.0 == 3 && argv[word.0] == 'o': u8
		&& argv[word.0 + 1] == 'f': u8 && argv[word.0 + 2] == 'f': u8;
	if (word.0 != word.1 && !off) {
		print("usage: prv admin NAME [off]\n");
		sys_exit(1);
	};
	if (!set_admin(!off)) {
		print("could not save\n");
		sys_exit(1);
	};
};
