// Where a process reads and writes. A handle is CONSOLE, a pipe or a file.
def CONSOLE: u64 = 0;
def TO_PIPE: u64 = 0x100;
def TO_FILE: u64 = 0x200;
def MAX_PIPES: size = 8;
def PIPE_SIZE: size = 512;

type pipe = struct {
	buf: [PIPE_SIZE]u8,
	head: size,
	count: size,
	readers: size,
	writers: size,
	held: bool, // kept open while the pipeline is being set up
};

let pipes: [MAX_PIPES]pipe = [pipe {
	buf = [0...],
	head = 0,
	count = 0,
	readers = 0,
	writers = 0,
	held = false,
}...];

fn is_pipe(h: u64) bool = h >= TO_PIPE && h < TO_PIPE + MAX_PIPES: u64;
fn is_file(h: u64) bool = h >= TO_FILE && h < TO_FILE + MAX_NODES: u64;

fn pipe_free(i: size) bool =
	!pipes[i].held && pipes[i].readers == 0 && pipes[i].writers == 0;

fn pipe_new() u64 = {
	for (let i = 0z; i < MAX_PIPES; i += 1) {
		if (pipe_free(i)) {
			pipes[i].head = 0;
			pipes[i].count = 0;
			pipes[i].held = true;
			return TO_PIPE + i: u64;
		};
	};
	return FAILED;
};

fn pipe_close(h: u64) void = {
	if (is_pipe(h)) {
		pipes[(h - TO_PIPE): size].held = false;
	};
};

fn handle_ok(h: u64) bool = {
	if (h == CONSOLE) {
		return true;
	};
	if (is_pipe(h)) {
		return !pipe_free((h - TO_PIPE): size);
	};
	return is_file(h) && kinds[(h - TO_FILE): size] == FILE;
};

fn acquire(h: u64, writing: bool) void = {
	if (!is_pipe(h)) {
		return;
	};
	const i = (h - TO_PIPE): size;
	if (writing) {
		pipes[i].writers += 1;
	} else {
		pipes[i].readers += 1;
	};
};

fn release(h: u64, writing: bool) void = {
	if (is_file(h) && writing) {
		disk_save();
	};
	if (!is_pipe(h)) {
		return;
	};
	const i = (h - TO_PIPE): size;
	if (writing) {
		pipes[i].writers -= 1;
	} else {
		pipes[i].readers -= 1;
	};
};

// Points the current process somewhere else.
fn set_io(input: u64, output: u64) u64 = {
	if (!handle_ok(input) || !handle_ok(output) || is_file(input)) {
		return FAILED;
	};
	// a program may keep a redirect it was given, but not invent one
	if (is_file(output) && output != procs[current].output
			&& !may_write((output - TO_FILE): size)) {
		return FAILED;
	};
	acquire(input, false);
	acquire(output, true);
	release(procs[current].input, false);
	release(procs[current].output, true);
	procs[current].input = input;
	procs[current].output = output;
	return 0;
};

// Returns the next byte, or 0 at the end (or if block is false and the pipe
// is empty).
fn pipe_get(h: u64, block: bool) u8 = {
	const i = (h - TO_PIPE): size;
	for (pipes[i].count == 0) {
		if (!block || pipes[i].writers == 0) {
			return 0;
		};
		procs[current].state = S_PREAD;
		procs[current].wait_for = i;
		schedule();
		exit_if_killed();
	};
	const c = pipes[i].buf[pipes[i].head];
	pipes[i].head = (pipes[i].head + 1) % PIPE_SIZE;
	pipes[i].count -= 1;
	return c;
};

fn pipe_put(h: u64, c: u8) void = {
	const i = (h - TO_PIPE): size;
	for (pipes[i].count == PIPE_SIZE && pipes[i].readers > 0) {
		procs[current].state = S_PWRITE;
		procs[current].wait_for = i;
		schedule();
		exit_if_killed();
	};
	if (pipes[i].readers == 0) {
		// nobody is listening: stop the writer, but never the shell
		if (!procs[current].shielded) {
			proc_exit(0);
		};
		return;
	};
	pipes[i].buf[(pipes[i].head + pipes[i].count) % PIPE_SIZE] = c;
	pipes[i].count += 1;
};

// Sends one byte to the current process's output.
fn emit(c: u8) void = {
	const h = procs[current].output;
	if (is_pipe(h)) {
		pipe_put(h, c);
	} else if (is_file(h)) {
		file_append((h - TO_FILE): size, c);
	} else {
		if (procs[current].color != 0) {
			ink = procs[current].color;
		};
		putc(c);
		ink = COLOR;
	};
};
