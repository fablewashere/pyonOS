// prv deluser NAME [home]: removes an account, and with "home" its files too.
let path: [160]u8 = [0...];

// Removes everything inside path[..n].
fn empty(n: size) bool = {
	for (true) {
		let child: [16]u8 = [0...];
		const info = list_entry(&path: *opaque: *[*]u8, n, 0,
			&child: *opaque: *[*]u8);
		if (info == FAILED) {
			return true;
		};
		const length = (info & 0xFF): size;
		if (n + 1 + length > len(path)) {
			return false;
		};
		path[n] = '[': u8;
		for (let i = 0z; i < length; i += 1) {
			path[n + 1 + i] = child[i];
		};
		const m = n + 1 + length;
		if ((info >> 8) & 0xFF == IS_DIR && !empty(m)) {
			return false;
		};
		if (remove(&path: *opaque: *[*]u8, m) == FAILED) {
			return false;
		};
	};
};

export fn user_main() void = {
	need_sys("run it as: prv deluser NAME [home]\n");
	read_args();
	if (!word_to_name() || name_is_word("sys")) {
		print("usage: prv deluser NAME [home] (not sys)\n");
		sys_exit(1);
	};
	const at_line = find_user();
	if (at_line == DB_LEN) {
		print("no such account\n");
		sys_exit(1);
	};
	const word = next_word();
	const home = word.1 - word.0 == 4 && argv[word.0] == 'h': u8
		&& argv[word.0 + 1] == 'o': u8 && argv[word.0 + 2] == 'm': u8
		&& argv[word.0 + 3] == 'e': u8;
	if (word.0 != word.1 && !home) {
		print("usage: prv deluser NAME [home]\n");
		sys_exit(1);
	};

	// drop the line, which is name_len + 83 bytes with its newline
	for (let i = at_line + name_len + 83; i < db_len; i += 1) {
		db[i - name_len - 83] = db[i];
	};
	db_len -= name_len + 83;
	if (!set_admin(false) || !save()) {
		print("could not save\n");
		sys_exit(1);
	};

	if (home) {
		const base = "[people[";
		for (let i = 0z; i < len(base); i += 1) {
			path[i] = bytes(base)[i];
		};
		for (let i = 0z; i < name_len; i += 1) {
			path[len(base) + i] = uname[i];
		};
		const n = len(base) + name_len;
		if (!empty(n) || remove(&path: *opaque: *[*]u8, n) == FAILED) {
			print("account removed, but some files remain\n");
			sys_exit(1);
		};
	};
};
