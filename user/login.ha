// Asks who you are, then starts a session. Runs as sys, so it can read the
// password file.
fn start_session() void = {
	if (sys_call(29, at(&uname: *opaque: *[*]u8),
			name_len: u64, 0, 0, 0) == FAILED) {
		print("could not start a session\n");
	};
};

// makes an account for the name in uname, then logs straight into it
fn create_account() void = {
	if (choose_password()) {
		if (set_password()) {
			start_session();
		} else {
			print("could not save\n");
		};
	};
};

// offered when someone types a name that has no account yet
fn offer_account() void = {
	accent("no account with that name, create it? (y/n) ");
	let answer: [1]u8 = [0];
	const n = read_text(&answer: *opaque: *[*]u8, 1, false);
	if (n != 1 || answer[0] != 'y': u8) {
		return;
	};

	let wanted: [NAME_LEN]u8 = [0...];
	const wanted_len = name_len;
	for (let i = 0z; i < name_len; i += 1) {
		wanted[i] = uname[i];
	};
	set_name("sys");
	ask_pass("sys password: ");
	if (!verify()) {
		return;
	};
	for (let i = 0z; i < wanted_len; i += 1) {
		uname[i] = wanted[i];
	};
	name_len = wanted_len;
	create_account();
};

fn rekey() void = {
	ask_name("name: ");
	ask_pass("current password: ");
	if (!check_password()) {
		print("wrong name or password\n");
		penalty();
		return;
	};
	if (choose_password() && !set_password()) {
		print("could not save\n");
	};
};

fn first_start() void = {
	accent("\nwelcome! first, choose a password for sys (the admin)\n");
	set_name("sys");
	if (!choose_password()) {
		return;
	};
	if (!set_password()) {
		print("could not save\n");
		return;
	};

	accent("\nnow make your own account\n");
	for (true) {
		ask_name("name: ");
		if (name_ok() && find_user() == DB_LEN) {
			break;
		};
		print("use lowercase letters and digits, not sys\n");
	};
	create_account();
};

export fn user_main() void = {
	sys_call(15, 0, 0, 0, 0, 0); // Ctrl+C must not stop the login
	for (true) {
		if (!load()) {
			first_start();
			continue;
		};

		print("\n");
		ask_name("name: ");
		if (name_len == 0) {
			continue;
		};
		if (name_is_word("rekey")) {
			rekey();
		} else if (find_user() == DB_LEN) {
			if (name_ok()) {
				offer_account();
			} else {
				print("use lowercase letters and digits\n");
			};
		} else {
			ask_pass("password: ");
			if (verify()) {
				start_session();
			};
		};
	};
};
