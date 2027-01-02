// users: lists the accounts. Started with sys rights so it can read [sec.
export fn user_main() void = {
	if (!load()) {
		return;
	};
	load_admins();
	let start = 0z;
	for (let i = 0z; i < db_len; i += 1) {
		if (db[i] != '\n': u8) {
			continue;
		};
		name_len = 0;
		for (start + name_len < i && db[start + name_len] != ':': u8
				&& name_len < NAME_LEN) {
			uname[name_len] = db[start + name_len];
			name_len += 1;
		};
		sys_print(&uname: *opaque: *[*]const u8, name_len);
		if (find_admin() != ADMINS_LEN) {
			print("  (admin)");
		};
		print("\n");
		start = i + 1;
	};
};
