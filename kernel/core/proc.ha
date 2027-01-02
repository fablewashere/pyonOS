// Everything that belongs to one running program. Slot 0 is the kernel's own
// context (the rescue shell). User code is preempted by the timer. The kernel
// is not: it only switches where a process calls schedule().
def MAX_PROCS: size = 16;
def KSTACK: size = 20480; // a guard page and 16 KiB of stack
def S_FREE: u8 = 0;
def S_READY: u8 = 1;
def S_KEY: u8 = 2;   // waiting for input
def S_CHILD: u8 = 3; // waiting for a child
def S_DEAD: u8 = 4;  // finished, status not yet collected
def S_HELD: u8 = 5;  // created, waiting to be released
def S_PREAD: u8 = 6;
def S_PWRITE: u8 = 7;
def S_SLEEP: u8 = 8;  // waiting for a timer tick
def ARGS_MAX: size = 160;
def OWNED_MAX: size = 32; // 4 tables, 16 image pages, 4 stack pages

type process = struct {
	cwd: size,
	user: size,      // home directory of the owner, 0 for sys
	caller: size,    // the parent's user, for programs given sys rights
	denied: bool,    // the last path lookup was refused
	wake: u64,       // tick at which a sleeper continues
	args: [ARGS_MAX]u8,
	args_len: size,
	space: u64,      // top-level page table (CR3)
	page_table: u64, // the table that maps user pages
	owned: [OWNED_MAX]u64,
	owned_count: size,
	state: u8,
	rsp: u64,        // saved kernel stack pointer
	parent: size,
	wait_for: size,
	status: u64,
	node: size,      // the program being run
	shielded: bool,  // ignores Ctrl+C and kill
	killed: bool,
	background: bool, // nobody will wait for it
	quiet: bool,      // part of a background job: no keys, no Ctrl+C
	input: u64,
	output: u64,
	color: u16,       // 0 means the default
	tty: size,        // its console: 0, or a desktop window
};

let procs: [MAX_PROCS]process = [process {
	cwd = 0,
	user = 0,
	caller = 0,
	denied = false,
	wake = 0,
	args = [0...],
	args_len = 0,
	space = 0,
	page_table = 0,
	owned = [0...],
	owned_count = 0,
	state = 0,
	rsp = 0,
	parent = 0,
	wait_for = 0,
	status = 0,
	node = 0,
	shielded = false,
	killed = false,
	background = false,
	quiet = false,
	input = 0,
	output = 0,
	color = 0,
	tty = 0,
}...];

let current: size = 0;
let kstacks: [MAX_PROCS * KSTACK + 4096]u8 = [0...];

@symbol("switch_context") fn switch_context(save: u64, rsp: u64) void;
@symbol("user_start_addr") fn user_start_addr() u64;
@symbol("set_rsp0") fn set_rsp0(top: u64) void;
@symbol("kill_take") fn kill_take() u64;
@symbol("input_pending") fn input_pending() u64;

fn stack_base(slot: size) u64 =
	round_up((&kstacks: *opaque: uintptr): u64) + (slot * KSTACK): u64;

// Unmaps one 4 KiB page of the kernel's identity map.
fn unmap_guard(addr: u64) void = {
	const pdpt = read64(read_cr3()) / PAGE * PAGE;
	const pd = read64(pdpt) / PAGE * PAGE;
	const slot = pd + (addr >> 21) * 8;
	let entry = read64(slot);
	if (entry & 0x80 != 0) {
		const table = page_get();
		const base = (addr >> 21) << 21;
		for (let i = 0u64; i < 512; i += 1) {
			write64(table + i * 8, base + i * PAGE | 3);
		};
		entry = table | 3;
		write64(slot, entry);
	};
	write64(entry / PAGE * PAGE + ((addr >> 12) & 511) * 8, 0);
	write_cr3(read_cr3());
};

fn procs_init() void = {
	procs[0].state = S_READY;
	procs[0].shielded = true;
	procs[0].space = read_cr3();
	for (let i = 1z; i < MAX_PROCS; i += 1) {
		unmap_guard(stack_base(i));
	};
};

// Ctrl+C stops everything that is not the shell or a background job.
fn check_kill() void = {
	// Ctrl is fire in Doom, so Ctrl+C is not a kill while it runs
	if (kill_take() == 0 || big_takes_ctrl_c()) {
		return;
	};
	for (let i = 1z; i < MAX_PROCS; i += 1) {
		// on the desktop, only the focused window is interrupted
		if (procs[i].state != S_FREE && !procs[i].shielded
				&& !procs[i].quiet
				&& (!wm_active || procs[i].tty == wm_focus)) {
			procs[i].killed = true;
		};
	};
};

fn runnable(i: size) bool = {
	const state = procs[i].state;
	if (state == S_FREE || state == S_DEAD) {
		return false;
	};
	if (state == S_READY || procs[i].killed) {
		return true;
	};
	if (state == S_KEY) {
		if (procs[i].quiet) {
			return false;
		};
		if (procs[i].tty != 0) {
			return keys_waiting(procs[i].tty);
		};
		return input_pending() != 0;
	};
	if (state == S_SLEEP) {
		return ticks_read() >= procs[i].wake;
	};
	if (state == S_CHILD) {
		return procs[procs[i].wait_for].state == S_DEAD;
	};
	if (state == S_PREAD) {
		const p = procs[i].wait_for;
		return pipes[p].count > 0 || pipes[p].writers == 0;
	};
	if (state == S_PWRITE) {
		const p = procs[i].wait_for;
		return pipes[p].count < PIPE_SIZE || pipes[p].readers == 0;
	};
	return false;
};

fn switch_to(next: size) void = {
	const prev = current;
	if (next == prev) {
		return;
	};
	current = next;
	if (next != 0) {
		set_rsp0(stack_base(next) + KSTACK: u64);
	};
	write_cr3(procs[next].space);
	console_switch(procs[next].tty);
	switch_context((&procs[prev].rsp: *opaque: uintptr): u64,
		procs[next].rsp);
};

// Runs the next process that can continue, round robin. Returns when the
// caller is picked again.
fn schedule() void = {
	screen_flush();
	for (true) {
		check_kill();
		for (let k = 1z; k <= MAX_PROCS; k += 1) {
			const i = (current + k) % MAX_PROCS;
			if (runnable(i)) {
				procs[i].state = S_READY;
				switch_to(i);
				return;
			};
		};
		cpu_idle();
	};
};

export @symbol("proc_exit") fn proc_exit(status: u64) never = {
	const me = current;
	write_cr3(procs[0].space);
	space_free();
	editor_release(me);
	gui_release(me);
	big_release(me);
	release(procs[me].input, false);
	release(procs[me].output, true);
	for (let i = 1z; i < MAX_PROCS; i += 1) {
		if (procs[i].state != S_FREE && procs[i].parent == me) {
			// nobody will wait for it any more
			procs[i].parent = 0;
			procs[i].background = true;
			procs[i].quiet = true;
			if (procs[i].state == S_DEAD) {
				procs[i].state = S_FREE;
			};
		};
	};
	procs[me].status = status;
	if (procs[me].background) {
		procs[me].state = S_FREE;
		print("\n[");
		print_dec(me: u64);
		print("] done\n");
	} else {
		procs[me].state = S_DEAD;
	};
	schedule();
	cpu_halt();
};

fn exit_if_killed() void = {
	check_kill();
	if (procs[current].killed) {
		proc_exit(KILLED);
	};
};

export @symbol("preempt") fn preempt() void = {
	exit_if_killed();
	schedule();
};

export @symbol("after_syscall") fn after_syscall() void = {
	exit_if_killed();
};

fn wait_key() u8 = {
	for (true) {
		exit_if_killed();
		if (!procs[current].quiet) {
			const c = read_key();
			if (c != 0) {
				return c;
			};
		};
		procs[current].state = S_KEY;
		schedule();
	};
};

// lets other processes run for at least this many ticks (100 a second)
fn sleep(ticks: u64) void = {
	procs[current].wake = ticks_read() + ticks;
	for (ticks_read() < procs[current].wake) {
		exit_if_killed();
		procs[current].state = S_SLEEP;
		schedule();
	};
};

fn wait_child(id: size) u64 = {
	const me = current;
	procs[me].wait_for = id;
	for (procs[id].state != S_DEAD) {
		procs[me].state = S_CHILD;
		schedule();
		exit_if_killed();
	};
	const status = procs[id].status;
	procs[id].state = S_FREE;
	return status;
};

// Releases the children that were created held.
fn release_held() u64 = {
	if (!procs[current].quiet) {
		kill_take(); // drop a stale Ctrl+C
	};
	for (let i = 1z; i < MAX_PROCS; i += 1) {
		if (procs[i].state == S_HELD && procs[i].parent == current) {
			procs[i].state = S_READY;
		};
	};
	return 0;
};

// These get sys rights whoever starts them: each does its own checking. Only
// the copies shipped in [bin count.
const privileged: [4]str = ["prv", "passwd", "lock", "users"];

fn is_privileged(node: size) bool = {
	for (let i = 0z; i < len(privileged); i += 1) {
		if (node == find_str(bin, privileged[i])) {
			return kinds[node] == PROGRAM && shipped(node);
		};
	};
	return false;
};

// Creates a process without running it. args may point into the current
// process's memory. Returns 0 on failure.
fn create_process(node: size, args: *[*]u8, length: size,
		background: bool) size = {
	// only the kernel starts login: anywhere else it lacks the rights
	if (current != 0 && node == find_str(bin, "login")) {
		print("type exit to switch user\n");
		return 0;
	};
	// it would only lock one window, so refuse rather than pretend
	if (wm_active && node == find_str(bin, "lock")) {
		print("exit garuda to lock the screen\n");
		return 0;
	};
	let slot = 1z;
	for (slot < MAX_PROCS && procs[slot].state != S_FREE) {
		slot += 1;
	};
	if (slot == MAX_PROCS) {
		return 0;
	};
	const me = current;
	procs[slot].cwd = procs[me].cwd;
	procs[slot].user = procs[me].user;
	procs[slot].caller = procs[me].user;
	if (is_privileged(node)) {
		procs[slot].user = 0;
	};
	procs[slot].args_len = length;
	for (let i = 0z; i < length; i += 1) {
		procs[slot].args[i] = args[i];
	};
	procs[slot].page_table = 0;
	procs[slot].owned_count = 0;

	// space_build allocates on behalf of the current process
	current = slot;
	const space = space_build(node);
	if (space == 0) {
		space_free();
	};
	current = me;
	if (space == 0) {
		return 0;
	};

	const top = stack_base(slot) + KSTACK: u64;
	write64(top - 8, 0x2B);       // ss
	write64(top - 16, USER_END);  // rsp
	write64(top - 24, 0x202);     // rflags
	write64(top - 32, 0x33);      // cs
	write64(top - 40, USER_BASE); // rip
	write64(top - 48, user_start_addr());
	for (let at = 56u64; at <= 96; at += 8) {
		write64(top - at, 0);
	};

	procs[slot].space = space;
	procs[slot].rsp = top - 96;
	procs[slot].parent = me;
	procs[slot].node = node;
	procs[slot].shielded = false;
	procs[slot].killed = false;
	procs[slot].color = 0;
	procs[slot].tty = procs[me].tty;
	procs[slot].background = background;
	procs[slot].quiet = background || procs[me].quiet;
	procs[slot].input = procs[me].input;
	procs[slot].output = procs[me].output;
	acquire(procs[slot].input, false);
	acquire(procs[slot].output, true);
	procs[slot].state = S_READY;
	return slot;
};

fn print_jobs() void = {
	for (let i = 1z; i < MAX_PROCS; i += 1) {
		if (procs[i].state == S_FREE) {
			continue;
		};
		print_dec(i: u64);
		print("  ");
		print_name(procs[i].node);
		if (procs[i].background) {
			print("  &");
		};
		print("\n");
	};
};

fn kill_process(id: u64) u64 = {
	if (id == 0 || id >= MAX_PROCS: u64) {
		return FAILED;
	};
	const i = id: size;
	if (procs[i].state == S_FREE || procs[i].shielded
			|| (procs[current].user != 0
				&& procs[i].user != procs[current].user)) {
		return FAILED;
	};
	procs[i].killed = true;
	return 0;
};
