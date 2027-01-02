def SYS_ARGS: u64 = 7;
def SYS_READ_FILE: u64 = 8;
def SYS_WRITE_FILE: u64 = 9;
def SYS_LIST: u64 = 10;
def SYS_MAKE_DIR: u64 = 11;
def SYS_REMOVE: u64 = 12;
def SYS_CHANGE_DIR: u64 = 13;
def SYS_SPAWN: u64 = 14;
def SYS_SHIELD: u64 = 15;
def SYS_WHERE: u64 = 16;
def SYS_KERNEL: u64 = 17;
def SYS_JOBS: u64 = 18;
def SYS_KILL: u64 = 19;
def SYS_PIPE: u64 = 20;
def SYS_SET_IO: u64 = 21;
def SYS_GO: u64 = 22;
def SYS_WAIT: u64 = 23;
def SYS_START: u64 = 24;
def SYS_CLOSE: u64 = 25;
def SYS_OPEN_OUT: u64 = 26;
def SYS_PIPED: u64 = 27;
def SYS_COLOR: u64 = 28;
def SYS_SESSION: u64 = 29;
def SYS_USER: u64 = 30;
def SYS_DENIED: u64 = 31;
def SYS_CALLER: u64 = 32;
def SYS_SLEEP: u64 = 33;
def SYS_TIME: u64 = 34;

def SPAWN_WAIT: u64 = 0;
def SPAWN_JOB: u64 = 1;
def SPAWN_HELD: u64 = 2;

fn take_path(addr: u64, length: u64) bool = {
	if (length > len(line): u64
			|| (length > 0 && !user_readable(addr, length))) {
		return false;
	};
	line_len = length: size;
	if (length > 0) {
		const source = addr: uintptr: *[*]u8;
		for (let i = 0z; i < line_len; i += 1) {
			line[i] = source[i];
		};
	};
	return true;
};

fn copy_args(addr: u64, capacity: u64) u64 = {
	let count = procs[current].args_len: u64;
	if (count > capacity) {
		count = capacity;
	};
	if (count == 0) {
		return 0;
	};
	if (!user_writable(addr, count)) {
		return FAILED;
	};
	let to = addr: uintptr: *[*]u8;
	for (let i = 0z; i < count: size; i += 1) {
		to[i] = procs[current].args[i];
	};
	return count;
};

fn read_into(node: size, start: u64, addr: u64, capacity: u64) u64 = {
	if (node == NONE || kinds[node] != FILE) {
		return FAILED;
	};
	const total = content_lens[node]: u64;
	if (start >= total) {
		return 0;
	};
	let count = total - start;
	if (count > capacity) {
		count = capacity;
	};
	if (count == 0) {
		return 0;
	};
	if (!user_writable(addr, count)) {
		return FAILED;
	};
	let to = addr: uintptr: *[*]u8;
	for (let i = 0z; i < count: size; i += 1) {
		to[i] = file_byte(node, start: size + i);
	};
	return count;
};

// Saves after a change. Without a usable disk, files live in RAM only.
fn commit() u64 = {
	if (disk_ok && !disk_save()) {
		return FAILED;
	};
	return 0;
};

fn write_from(addr: u64, length: u64) u64 = {
	if (length > DATA_MAX: u64
			|| (length > 0 && !user_readable(addr, length))) {
		return FAILED;
	};
	const node = fs_make(0, line_len, FILE);
	if (node == NONE
			|| !file_write(node, addr: uintptr: *[*]u8, length: size)) {
		return FAILED;
	};
	theme_load();
	return commit();
};

fn list_entry(dir: size, wanted: u64, addr: u64) u64 = {
	if (dir == NONE || kinds[dir] != DIR || !user_writable(addr, NAME_MAX: u64)) {
		return FAILED;
	};
	let seen = 0u64;
	for (let i = 1z; i < MAX_NODES; i += 1) {
		if (kinds[i] == FREE || parents[i] != dir) {
			continue;
		};
		if (seen == wanted) {
			let to = addr: uintptr: *[*]u8;
			for (let k = 0z; k < name_lens[i]; k += 1) {
				to[k] = names[i * NAME_MAX + k];
			};
			let amount = content_lens[i]: u64;
			if (kinds[i] == DIR) {
				amount = 0;
				for (let k = 1z; k < MAX_NODES; k += 1) {
					if (kinds[k] != FREE && parents[k] == i) {
						amount += 1;
					};
				};
			};
			return name_lens[i]: u64 | kinds[i]: u64 << 8
				| amount << 16;
		};
		seen += 1;
	};
	return FAILED;
};

fn spawn_program(args: u64, length: u64, mode: u64) u64 = {
	if (length > ARGS_MAX: u64
			|| (length > 0 && !user_readable(args, length))) {
		return FAILED;
	};
	let node = resolve(0, line_len);
	if (node == NONE || kinds[node] != PROGRAM) {
		node = child(bin, 0, line_len);
	};
	if (node == NONE || kinds[node] != PROGRAM) {
		return FAILED;
	};

	const from = args: uintptr: *[*]u8;
	if (mode == SPAWN_WAIT) {
		return run_program(node, from, length: size);
	};
	const id = create_process(node, from, length: size, mode == SPAWN_JOB);
	if (id == 0) {
		return FAILED;
	};
	if (mode == SPAWN_HELD) {
		procs[id].state = S_HELD;
	};
	return id: u64;
};

fn path_length(node: size) size = {
	if (node == ROOT) {
		return 1;
	};
	let total = 0z;
	for (let n = node; n != ROOT; n = parents[n]) {
		total += name_lens[n] + 1;
	};
	return total;
};

fn copy_cwd(addr: u64, capacity: u64) u64 = {
	const total = path_length(procs[current].cwd);
	if (total: u64 > capacity || !user_writable(addr, total: u64)) {
		return FAILED;
	};
	let to = addr: uintptr: *[*]u8;
	const cwd = procs[current].cwd;
	if (cwd == ROOT) {
		to[0] = '[': u8;
		return 1;
	};
	let end = total;
	for (let n = cwd; n != ROOT; n = parents[n]) {
		end -= name_lens[n] + 1;
		to[end] = '[': u8;
		for (let k = 0z; k < name_lens[n]; k += 1) {
			to[end + 1 + k] = names[n * NAME_MAX + k];
		};
	};
	return total: u64;
};

fn file_syscall(number: u64, a: u64, b: u64, c: u64, d: u64, e: u64) u64 = {
	if (number == SYS_ARGS) {
		return copy_args(a, b);
	};
	if (number == SYS_SHIELD) {
		procs[current].shielded = true;
		return 0;
	};
	if (number == SYS_JOBS) {
		print_jobs();
		return 0;
	};
	if (number == SYS_KILL) {
		return kill_process(a);
	};
	if (number == SYS_COLOR) {
		procs[current].color = ((a & 15): u16) << 8;
		return 0;
	};
	if (number == SYS_PIPED) {
		if (is_pipe(procs[current].input)) {
			return 1;
		};
		return 0;
	};
	if (number == SYS_PIPE) {
		return pipe_new();
	};
	if (number == SYS_CLOSE) {
		pipe_close(a);
		return 0;
	};
	if (number == SYS_SET_IO) {
		return set_io(a, b);
	};
	if (number == SYS_GO) {
		return release_held();
	};
	if (number == SYS_WAIT) {
		if (a == 0 || a >= MAX_PROCS: u64) {
			return FAILED;
		};
		const id = a: size;
		if (procs[id].state == S_FREE || procs[id].parent != current
				|| procs[id].background) {
			return FAILED;
		};
		return wait_child(id);
	};
	if (number == SYS_WHERE) {
		return copy_cwd(a, b);
	};
	if (number == SYS_USER) {
		return copy_user(a, b);
	};
	if (number == SYS_CALLER) {
		return copy_name(procs[current].caller, a, b);
	};
	if (number == SYS_SLEEP) {
		// at most an hour at a time
		if (a > 360000) {
			return FAILED;
		};
		sleep(a);
		return 0;
	};
	if (number == SYS_TIME) {
		return copy_time(a, b);
	};
	if (number == SYS_DENIED) {
		if (procs[current].denied) {
			return 1;
		};
		return 0;
	};
	if (number >= SYS_BIG_OPEN) {
		return big_syscall(number, a);
	};
	if (number >= SYS_GUI_OPEN) {
		return gui_syscall(number, a, b, c, d);
	};
	if (!take_path(a, b)) {
		return FAILED;
	};

	if (number == SYS_SESSION) {
		return session();
	};
	if (number == SYS_KERNEL) {
		// a background job must not open the editor under the shell
		if (procs[current].quiet) {
			return FAILED;
		};
		execute();
		return 0;
	};
	if (number == SYS_SPAWN) {
		return spawn_program(c, d, e);
	};
	if (number == SYS_START) {
		return spawn_program(c, d, SPAWN_HELD);
	};
	if (number == SYS_OPEN_OUT) {
		const file = fs_make(0, line_len, FILE);
		if (file == NONE) {
			return FAILED;
		};
		file_free(file);
		return TO_FILE + file: u64;
	};
	if (number == SYS_READ_FILE) {
		return read_into(resolve(0, line_len), c, d, e);
	};
	if (number == SYS_WRITE_FILE) {
		return write_from(c, d);
	};
	if (number == SYS_LIST) {
		return list_entry(resolve(0, line_len), c, d);
	};
	if (number == SYS_MAKE_DIR) {
		if (fs_make(0, line_len, DIR) == NONE) {
			return FAILED;
		};
		return commit();
	};

	const node = resolve(0, line_len);
	if (node == NONE) {
		return FAILED;
	};
	if (number == SYS_REMOVE) {
		fs_discard(node);
		if (kinds[node] != FREE) {
			return FAILED;
		};
		return commit();
	};
	if (number == SYS_CHANGE_DIR && kinds[node] == DIR) {
		procs[current].cwd = node;
		return 0;
	};
	return FAILED;
};
