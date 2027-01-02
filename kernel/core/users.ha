// Who may touch what. sys (user 0) may do anything. Anyone else may change
// only their own [people[NAME, and cannot look into other homes or [sec.
let people_dir: size = 0;
let secrets: size = 0;
let shared_dir: size = MAX_NODES; // NONE until users_init

fn under(node: size, top: size) bool = {
	let n = node;
	for (n != top) {
		if (n == ROOT) {
			return false;
		};
		n = parents[n];
	};
	return true;
};

fn is_named(node: size, name: str) bool = {
	if (name_lens[node] != len(name)) {
		return false;
	};
	const bytes = str_bytes(name);
	for (let i = 0z; i < len(name); i += 1) {
		if (names[node * NAME_MAX + i] != bytes[i]) {
			return false;
		};
	};
	return true;
};

fn may_write(node: size) bool =
	procs[current].user == 0 || under(node, procs[current].user)
		|| (shared_dir != NONE && under(node, shared_dir));

fn may_see(node: size) bool = {
	const user = procs[current].user;
	if (user == 0) {
		return true;
	};
	// sys's home is [, so its history has to be hidden by name
	if (parents[node] == ROOT && is_named(node, "history")) {
		return false;
	};
	for (let n = node; n != ROOT; n = parents[n]) {
		if (n == secrets || (parents[n] == people_dir && n != user
				&& kinds[n] == DIR)) {
			return false;
		};
	};
	return true;
};

// what ~ means in a path
fn own_home() size = {
	if (procs[current].user == 0) {
		return ROOT;
	};
	return procs[current].user;
};

// Runs psh as the user named in line, and returns when they log out. Only sys
// may do this: the login program checks the password first.
fn session() u64 = {
	if (procs[current].user != 0 || line_len == 0 || line_len > NAME_MAX) {
		return FAILED;
	};
	for (let i = 0z; i < line_len; i += 1) {
		const c = line[i];
		if (!(c >= 'a': u8 && c <= 'z': u8)
				&& !(c >= '0': u8 && c <= '9': u8)) {
			return FAILED;
		};
	};

	// sys lives at [, everyone else in [people[NAME
	const admin = line_len == 3 && line[0] == 's': u8
		&& line[1] == 'y': u8 && line[2] == 's': u8;
	let home = ROOT;
	if (!admin) {
		home = child(people_dir, 0, line_len);
	};
	if (home == NONE) {
		home = new_node();
		if (home == NONE) {
			return FAILED;
		};
		file_free(home);
		kinds[home] = DIR;
		parents[home] = people_dir;
		for (let i = 0z; i < line_len; i += 1) {
			names[home * NAME_MAX + i] = line[i];
		};
		name_lens[home] = line_len;
		commit();
	};
	if (kinds[home] != DIR) {
		return FAILED;
	};

	const shell = find_str(bin, "psh");
	if (shell == NONE || kinds[shell] != PROGRAM) {
		return FAILED;
	};

	const old_cwd = procs[current].cwd;
	if (!admin) {
		procs[current].user = home;
	};
	procs[current].cwd = home;
	const status = run_program(shell, &line: *opaque: *[*]u8, 0);

	// nothing from this session outlives it
	for (let i = 1z; i < MAX_PROCS; i += 1) {
		if (i != current && procs[i].state != S_FREE
				&& procs[i].parent != current && procs[i].background) {
			procs[i].killed = true;
		};
	};
	procs[current].user = 0;
	procs[current].cwd = old_cwd;
	return status;
};

// says why a path could not be found
fn complain_missing(s: str) void = {
	if (procs[current].denied) {
		complain("permission denied\n");
	} else {
		complain(s);
	};
};

// [ has no name, so sys's is spelled out
fn print_user() void = {
	if (procs[current].user == 0) {
		print("sys");
	} else {
		print_name(procs[current].user);
	};
};

// the first line of [sys[hostname, or pyonOS if there is nothing usable
fn print_host() void = {
	const dir = find_str(ROOT, "sys");
	let printed = 0z;
	if (dir != NONE) {
		const file = find_str(dir, "hostname");
		if (file != NONE && kinds[file] == FILE) {
			for (let i = 0z; i < content_lens[file] && i < 32; i += 1) {
				const c = file_byte(file, i);
				if (c <= 0x20 || c > 0x7E) {
					break;
				};
				putc(c);
				printed += 1;
			};
		};
	};
	if (printed == 0) {
		print("pyonOS");
	};
};

// the account name for a user number, copied to a program
fn copy_name(user: size, addr: u64, capacity: u64) u64 = {
	let n = name_lens[user];
	if (user == 0) {
		n = 3;
	};
	if (n: u64 > capacity || !user_writable(addr, n: u64)) {
		return FAILED;
	};
	let to = addr: uintptr: *[*]u8;
	for (let i = 0z; i < n; i += 1) {
		if (user == 0) {
			to[i] = str_bytes("sys")[i];
		} else {
			to[i] = names[user * NAME_MAX + i];
		};
	};
	return n: u64;
};

fn copy_user(addr: u64, capacity: u64) u64 =
	copy_name(procs[current].user, addr, capacity);
