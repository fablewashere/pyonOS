def SYS_EXIT: u64 = 0;
def SYS_PRINT: u64 = 1;
def SYS_READ_KEY: u64 = 2;
def SYS_TICKS: u64 = 3;
def SYS_POLL_KEY: u64 = 4;
def SYS_DRAW: u64 = 5;
def SYS_CLEAR: u64 = 6;
def KILLED: u64 = 130;
def CTRL_C: u8 = 0x03;
def FAILED: u64 = 0xFFFFFFFFFFFFFFFF;

export @symbol("syscall_handler") fn syscall_handler(
	number: u64,
	addr: u64,
	length: u64,
	third: u64,
	fourth: u64,
	fifth: u64,
) u64 = {
	if (number >= SYS_ARGS) {
		return file_syscall(number, addr, length, third, fourth, fifth);
	};
	if (number == SYS_EXIT) {
		proc_exit(addr);
	};
	if (number == SYS_READ_KEY) {
		if (is_pipe(procs[current].input)) {
			return pipe_get(procs[current].input, true): u64;
		};
		const c = wait_key();
		if (c == CTRL_C && !procs[current].shielded) {
			proc_exit(KILLED);
		};
		return c: u64;
	};
	if (number == SYS_TICKS) {
		return ticks_read();
	};
	if (number == SYS_POLL_KEY) {
		screen_flush();
		if (is_pipe(procs[current].input)) {
			return pipe_get(procs[current].input, false): u64;
		};
		if (procs[current].quiet) {
			return 0;
		};
		const c = read_key();
		if (c == CTRL_C && !procs[current].shielded) {
			proc_exit(KILLED);
		};
		return c: u64;
	};
	if (number == SYS_DRAW) {
		const col = addr & 0xFFFF;
		const row = addr >> 16;
		const c = (length & 0xFF): u8;
		if (col >= cols: u64 || row >= rows: u64 || c < 0x20 || c > 0x7E) {
			return FAILED;
		};
		const at = row: size * cols + col: size;
		let screen = screen_cells();
		screen[at] = COLOR | c: u16;
		cursor = at + 1;
		if (cursor == cols * rows) {
			cursor = at;
		};
		serial_move(row: size, col: size);
		serial_putc(c);
		return 0;
	};
	if (number == SYS_CLEAR) {
		console_clear();
		serial_str("\x1b[2J\x1b[H");
		return 0;
	};
	if (number == SYS_PRINT && user_readable(addr, length)) {
		let text_bytes = addr: uintptr: *[*]u8;
		for (let i = 0z; i < length: size; i += 1) {
			emit(text_bytes[i]);
		};
		return 0;
	};
	return FAILED;
};

fn find_in(dir: size, name: *[*]u8, n: size) size = {
	for (let i = 1z; i < MAX_NODES; i += 1) {
		if (kinds[i] == FREE || parents[i] != dir || name_lens[i] != n) {
			continue;
		};
		let same = true;
		for (let k = 0z; k < n; k += 1) {
			if (names[i * NAME_MAX + k] != name[k]) {
				same = false;
			};
		};
		if (same) {
			return i;
		};
	};
	return NONE;
};

fn install(name: *[*]u8, n: size, image: *[*]u8, length: size) bool = {
	if (bin == NONE || n == 0 || length > DATA_MAX) {
		return false;
	};

	let node = find_in(bin, name, n);
	if (node != NONE) {
		return kinds[node] == PROGRAM && file_write(node, image, length);
	};

	node = new_node();
	if (node == NONE || !file_write(node, image, length)) {
		return false;
	};
	kinds[node] = PROGRAM;
	parents[node] = bin;
	for (let k = 0z; k < n; k += 1) {
		names[node * NAME_MAX + k] = name[k];
	};
	name_lens[node] = n;
	return true;
};

fn load_programs() void = {
	for (let i = 0z; i < module_count; i += 1) {
		const tag = modules[i];
		const start = read32(tag + 8): u64;
		const length = (read32(tag + 12): u64 - start): size;
		const name = (tag + 16): uintptr: *[*]u8;
		let n = 0z;
		for (n < NAME_MAX && name[n] != 0) {
			n += 1;
		};
		if (big_module(tag)) {
			continue;
		};
		if (!install(name, n, start: uintptr: *[*]u8, length)) {
			print("a program could not be installed\n");
		};
	};
	prune_programs();
};

fn shipped(node: size) bool = {
	for (let i = 0z; i < module_count; i += 1) {
		const name = (modules[i] + 16): uintptr: *[*]u8;
		let k = 0z;
		for (k < name_lens[node] && name[k] == names[node * NAME_MAX + k]) {
			k += 1;
		};
		if (k == name_lens[node] && (k == NAME_MAX || name[k] == 0)) {
			return true;
		};
	};
	return false;
};

fn prune_programs() void = {
	if (module_count == 0) {
		return;
	};
	for (let i = 1z; i < MAX_NODES; i += 1) {
		if (kinds[i] == PROGRAM && parents[i] == bin && !shipped(i)) {
			file_free(i);
			kinds[i] = FREE;
		};
	};
};

// Runs a program as a child of the current process and waits for it.
fn run_program(node: size, args: *[*]u8, length: size) u64 = {
	const id = create_process(node, args, length, false);
	if (id == 0) {
		return FAILED;
	};
	if (!procs[current].quiet) {
		kill_take(); // drop a stale Ctrl+C
	};
	return wait_child(id);
};

// Keeps the login program running. The rescue shell, which has full rights,
// is only reached if it cannot be started.
fn start_login() void = {
	const node = find_str(bin, "login");
	if (node == NONE || kinds[node] != PROGRAM) {
		print("login is missing, this is the rescue shell\n");
		return;
	};
	for (run_program(node, &line: *opaque: *[*]u8, 0) != FAILED) {
		print("\nlogin ended, starting it again\n");
	};
	print("login could not start, this is the rescue shell\n");
};

fn leak_test() void = {
	const node = find_str(bin, "nop");
	if (node == NONE || kinds[node] != PROGRAM) {
		print("nop is missing\n");
		return;
	};
	const before = pages_free();
	for (let i = 0; i < 1000; i += 1) {
		if (run_program(node, &line: *opaque: *[*]u8, 0) != 0) {
			print("a run failed\n");
			return;
		};
	};
	print("free pages before: ");
	print_dec(before);
	print(", after 1000 runs: ");
	print_dec(pages_free());
	print("\n");
};

fn cmd_run(from: size, to: size) void = {
	let node = resolve(from, to);
	if (node == NONE || kinds[node] != PROGRAM) {
		node = child(bin, from, to - from);
	};
	if (node == NONE || kinds[node] != PROGRAM) {
		print("usage: run NAME (programs are in [bin)\n");
		return;
	};

	const start = skip_spaces(to);
	const args = (&line[0]: uintptr + start: uintptr): *[*]u8;
	const status = run_program(node, args, line_len - start);
	if (status == KILLED) {
		print("\nstopped with Ctrl+C\n");
	} else if (status == FAILED) {
		print("could not load the program\n");
	} else {
		print("program ended with code ");
		print_dec(status);
		print("\n");
	};
	screen_flush();
};
