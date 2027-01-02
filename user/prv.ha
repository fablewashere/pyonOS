// prv COMMAND: runs one command as sys. sys needs no password; anyone listed
// in [sec[admins gives their own. Every attempt goes into [sec[log.
// The kernel starts this program with sys rights (see create_process).
def TRIES: size = 3;
def LOG_LEN: size = 4096;

let args: [160]u8 = [0...];
let history: [LOG_LEN]u8 = [0...];
let entry: [200]u8 = [0...];
let entry_len: size = 0;

fn add(s: *[*]u8, n: size) void = {
	for (let i = 0z; i < n && entry_len < len(entry) - 1; i += 1) {
		entry[entry_len] = s[i];
		entry_len += 1;
	};
};

// Appends "NAME ok|denied COMMAND", dropping the oldest lines when full.
fn record(ok: bool, command: *[*]u8, n: size) void = {
	entry_len = 0;
	let now: [19]u8 = [0...];
	if (sys_call(34, at(&now: *opaque: *[*]u8), 19, 0, 0, 0) != FAILED) {
		add(&now: *opaque: *[*]u8, 19);
		add(bytes(" "), 1);
	};
	add(&uname: *opaque: *[*]u8, name_len);
	if (ok) {
		add(bytes(" ok "), 4);
	} else {
		add(bytes(" denied "), 8);
	};
	add(command, n);
	entry[entry_len] = '\n': u8;
	entry_len += 1;

	const got = read_file(bytes("[sec[log"), len("[sec[log"), 0,
		&history: *opaque: *[*]u8, LOG_LEN);
	let used = 0z;
	if (got != FAILED) {
		used = got: size;
	};
	let drop = 0z;
	for (used - drop + entry_len > LOG_LEN) {
		for (drop < used && history[drop] != '\n': u8) {
			drop += 1;
		};
		if (drop < used) {
			drop += 1;
		};
	};
	for (let i = drop; i < used; i += 1) {
		history[i - drop] = history[i];
	};
	used -= drop;
	for (let i = 0z; i < entry_len; i += 1) {
		history[used + i] = entry[i];
	};
	write_file(bytes("[sec[log"), len("[sec[log"),
		&history: *opaque: *[*]u8, used + entry_len);
};

fn authorised() bool = {
	name_from(32); // whoever typed prv
	if (name_is_word("sys")) {
		return true;
	};
	load_admins();
	if (!load() || find_admin() == ADMINS_LEN) {
		print("you are not an admin\n");
		return false;
	};
	for (let i = 0z; i < TRIES; i += 1) {
		ask_pass("your password: ");
		if (pass_len == 0) {
			return false;
		};
		if (verify()) {
			return true;
		};
	};
	return false;
};

export fn user_main() void = {
	const used = arguments(&args: *opaque: *[*]u8, len(args));
	let start = 0z;
	for (start < used && args[start] == ' ': u8) {
		start += 1;
	};
	if (start == used) {
		print("usage: prv COMMAND [ARGS]\n");
		sys_exit(1);
	};
	const ok = authorised();
	record(ok, (&args[start]): *opaque: *[*]u8, used - start);
	if (!ok) {
		sys_exit(1);
	};

	let end = start;
	for (end < used && args[end] != ' ': u8) {
		end += 1;
	};
	let rest = end;
	for (rest < used && args[rest] == ' ': u8) {
		rest += 1;
	};

	// a program first, otherwise one of the kernel's commands
	const base = at(&args: *opaque: *[*]u8);
	const status = sys_call(14, base + start: u64, (end - start): u64,
		base + rest: u64, (used - rest): u64, 0);
	if (status == FAILED) {
		sys_call(17, base + start: u64, (used - start): u64, 0, 0, 0);
	} else if (status != 0) {
		sys_exit(status);
	};
};
