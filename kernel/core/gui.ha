// The kernel's side of Garuda, the window manager in user/garuda.ha. It owns
// the terminals and the screen; Garuda decides where windows go and draws them.

@symbol("mouse_read") fn mouse_read() u32;

def SYS_GUI_OPEN: u64 = 35;
def SYS_GUI_PRESENT: u64 = 36;
def SYS_GUI_MOUSE: u64 = 37;
def SYS_GUI_PALETTE: u64 = 38;
def SYS_WIN_OPEN: u64 = 39;
def SYS_WIN_CLOSE: u64 = 40;
def SYS_WIN_READ: u64 = 41;
def SYS_WIN_KEY: u64 = 42;
def SYS_WIN_FOCUS: u64 = 43;
def SYS_WIN_RESIZE: u64 = 44;

def GUI_BASE: u64 = 0x40200000;  // where Garuda sees the memory below
def LARGE: u64 = 0x200000;
def BACK_BYTES: u64 = 0x800000;  // the back buffer: up to 1920x1080
def GUI_PAGES: u64 = 5;          // 10 MiB: the back buffer and 2 MiB of room
def MIN_COLS: size = 60;
def MIN_ROWS: size = 6;
def KEYS: size = 64;

type window = struct {
	used: bool,
	pid: size,   // the window's shell
	keys: [KEYS]u8,
	head: size,
	count: size,
};

let wins: [CONSOLES]window = [window {
	used = false,
	pid = 0,
	keys = [0...],
	head = 0,
	count = 0,
}...];

let wm_active: bool = false;
let wm_owner: size = 0;
let wm_focus: size = 0;

let gui_mem: [(GUI_PAGES + 1) * LARGE]u8 = [0...];

fn gui_phys() u64 =
	((&gui_mem: *opaque: uintptr): u64 + LARGE - 1) / LARGE * LARGE;

// ---- keys, called from the processes in the windows ----

fn keys_waiting(n: size) bool = wins[n].count > 0;

fn window_key(n: size) u8 = {
	if (wins[n].count == 0) {
		return 0;
	};
	const c = wins[n].keys[wins[n].head];
	wins[n].head = (wins[n].head + 1) % KEYS;
	wins[n].count -= 1;
	return c;
};

fn window_push(n: size, c: u8) void = {
	// nothing reads a window's characters while Doom has it
	if (n == 0 || wins[n].count == KEYS || (big_owner != 0 && n == big_tty)) {
		return;
	};
	wins[n].keys[(wins[n].head + wins[n].count) % KEYS] = c;
	wins[n].count += 1;
	consoles[n].view_back = 0;
};

fn wm_scroll(up: bool) void = {
	const n = wm_focus;
	if (n == 0) {
		return;
	};
	const step = consoles[n].rows / 2;
	if (up) {
		consoles[n].view_back += step;
		if (consoles[n].view_back > consoles[n].history_count) {
			consoles[n].view_back = consoles[n].history_count;
		};
	} else if (consoles[n].view_back > step) {
		consoles[n].view_back -= step;
	} else {
		consoles[n].view_back = 0;
	};
};

// ---- windows ----

// A console can be reused only once every process on it has gone.
fn tty_busy(n: size) bool = {
	for (let i = 1z; i < MAX_PROCS; i += 1) {
		if (procs[i].state != S_FREE && procs[i].tty == n) {
			return true;
		};
	};
	return false;
};

fn win_ok(n: u64) bool = n >= 1 && n <= MAX_TERMS: u64 && wins[n: size].used;

fn clamp(value: u64, low: size, high: size) size = {
	if (value < low: u64) {
		return low;
	};
	if (value > high: u64) {
		return high;
	};
	return value: size;
};

fn win_open(width: u64, height: u64) u64 = {
	let n = 1z;
	for (n <= MAX_TERMS && (wins[n].used || tty_busy(n))) {
		n += 1;
	};
	const shell = find_str(bin, "psh");
	if (n > MAX_TERMS || shell == NONE || kinds[shell] != PROGRAM) {
		return FAILED;
	};

	consoles[n] = console {
		cursor = 0,
		cols = clamp(width, MIN_COLS, MAX_COLS),
		rows = clamp(height, MIN_ROWS, MAX_ROWS),
		history_next = 0,
		history_count = 0,
		view_back = 0,
	};
	for (let i = 0z; i < MAX_COLS * MAX_ROWS; i += 1) {
		cells_of(n)[i] = COLOR | 0x20;
	};

	const pid = create_process(shell, &line: *opaque: *[*]u8, 0, false);
	if (pid == 0) {
		return FAILED;
	};
	procs[pid].tty = n;

	wins[n].used = true;
	wins[n].pid = pid;
	wins[n].head = 0;
	wins[n].count = 0;
	return n: u64;
};

fn win_close(n: size) void = {
	for (let i = 1z; i < MAX_PROCS; i += 1) {
		if (procs[i].state != S_FREE && procs[i].tty == n) {
			procs[i].killed = true;
		};
	};
	wins[n].used = false;
	if (wm_focus == n) {
		wm_focus = 0;
	};
};

// Collects window shells that have ended.
fn reap() void = {
	for (let n = 1z; n <= MAX_TERMS; n += 1) {
		const pid = wins[n].pid;
		if (pid == 0 || procs[pid].state != S_DEAD
				|| procs[pid].parent != current) {
			continue;
		};
		procs[pid].state = S_FREE;
		wins[n].pid = 0;
		if (wins[n].used) {
			win_close(n);
		};
	};
};

let resize_buf: [MAX_COLS * MAX_ROWS]u16 = [0...];

// Keeps the cursor's line on screen: rows that no longer fit above it move
// into the scrollback. Lines wider than the new window are cut off.
fn win_resize(n: size, width: u64, height: u64) void = {
	const nc = clamp(width, MIN_COLS, MAX_COLS);
	const nr = clamp(height, MIN_ROWS, MAX_ROWS);
	const oc = consoles[n].cols;
	const or = consoles[n].rows;
	if (nc == oc && nr == or) {
		return;
	};
	let cells = cells_of(n);
	let history = history_of(n);
	const row = consoles[n].cursor / oc;
	let col = consoles[n].cursor % oc;
	let drop = 0z;
	if (row >= nr) {
		drop = row - nr + 1;
	};
	for (let r = 0z; r < drop; r += 1) {
		const to = consoles[n].history_next * MAX_COLS;
		for (let c = 0z; c < MAX_COLS; c += 1) {
			let cell = COLOR | 0x20;
			if (c < oc) {
				cell = cells[r * oc + c];
			};
			history[to + c] = cell;
		};
		consoles[n].history_next = (consoles[n].history_next + 1) % HISTORY;
		if (consoles[n].history_count < HISTORY) {
			consoles[n].history_count += 1;
		};
	};
	for (let r = 0z; r < nr; r += 1) {
		for (let c = 0z; c < nc; c += 1) {
			let cell = COLOR | 0x20;
			if (r + drop < or && c < oc) {
				cell = cells[(r + drop) * oc + c];
			};
			resize_buf[r * nc + c] = cell;
		};
	};
	for (let i = 0z; i < nr * nc; i += 1) {
		cells[i] = resize_buf[i];
	};
	if (col >= nc) {
		col = nc - 1;
	};
	consoles[n].cursor = (row - drop) * nc + col;
	consoles[n].cols = nc;
	consoles[n].rows = nr;
	consoles[n].view_back = 0;
};

// Garuda's buffers are above USER_END, so they are checked separately.
fn gui_writable(addr: u64, length: u64) bool =
	addr >= GUI_BASE + BACK_BYTES && addr <= GUI_BASE + GUI_PAGES * LARGE
		&& length <= GUI_BASE + GUI_PAGES * LARGE - addr;

// Copies what window n shows, cursor included. Returns cols | rows << 16.
fn win_read(n: size, addr: u64) u64 = {
	const width = consoles[n].cols;
	const height = consoles[n].rows;
	if (!gui_writable(addr, (width * height * 2): u64)) {
		return FAILED;
	};
	let to = addr: uintptr: *[*]u16;
	const scrolled = consoles[n].view_back;
	for (let i = 0z; i < width * height; i += 1) {
		const row = i / width;
		let cell = 0u16;
		if (row >= scrolled) {
			cell = cells_of(n)[i - scrolled * width];
		} else {
			const line_index = (consoles[n].history_next + HISTORY
				- scrolled + row) % HISTORY;
			cell = history_of(n)[line_index * MAX_COLS + i % width];
		};
		if (scrolled == 0 && i == consoles[n].cursor) {
			cell |= CURSOR;
		};
		to[i] = cell;
	};
	return width: u64 | height: u64 << 16;
};

// ---- the screen ----

// Garuda sees every key typed in its windows, so only the shipped copy may
// take the screen.
fn gui_open(addr: u64) u64 = {
	const node = find_str(bin, "garuda");
	if (wm_active) {
		print("garuda is already running\n");
		return FAILED;
	};
	if (procs[current].node != node || !shipped(node)) {
		print("only [bin[garuda can take the screen\n");
		return FAILED;
	};
	if (fb_addr == 0 || fb_width * fb_height * 4 > BACK_BYTES
			|| fb_width < 800 || fb_height < 600) {
		print("garuda needs a screen from 800x600 to 1920x1080\n");
		return FAILED;
	};
	if (procs[current].tty != 0 || procs[current].quiet
			|| procs[current].input != CONSOLE
			|| procs[current].output != CONSOLE
			|| !user_writable(addr, 16)) {
		print("run garuda on its own, in the foreground\n");
		return FAILED;
	};

	let mem = gui_phys(): uintptr: *[*]u64;
	for (let i = 0z; i < (GUI_PAGES * LARGE / 8): size; i += 1) {
		mem[i] = 0;
	};
	// user, writable, 2 MiB pages, no execute
	const pdpt = read64(procs[current].space) / PAGE * PAGE;
	const pd = read64(pdpt + 8) / PAGE * PAGE;
	for (let i = 0u64; i < GUI_PAGES; i += 1) {
		write64(pd + (i + 1) * 8,
			gui_phys() + i * LARGE | 0x87 | NO_EXEC);
	};
	write_cr3(read_cr3());

	let info = addr: uintptr: *[*]u64;
	info[0] = fb_width;
	info[1] = fb_height;
	for (mouse_read() < 256) void; // forget old movement
	wm_active = true;
	wm_owner = current;
	wm_focus = 0;
	return 0;
};

fn gui_present(x: u64, y: u64, w: u64, h: u64) u64 = {
	if (x >= fb_width || y >= fb_height) {
		return 0;
	};
	let right = fb_width;
	if (w < fb_width - x) {
		right = x + w;
	};
	let bottom = fb_height;
	if (h < fb_height - y) {
		bottom = y + h;
	};
	const back = gui_phys(): uintptr: *[*]u32;
	for (let row = y; row < bottom; row += 1) {
		let out = pixel_row(row);
		const start = (row * fb_width): size;
		for (let col = x: size; col < right: size; col += 1) {
			out[col] = back[start + col];
		};
	};
	return 0;
};

// Called as any process exits, so a crash in Garuda still gives the screen back.
fn gui_release(who: size) void = {
	if (!wm_active || wm_owner != who) {
		return;
	};
	for (let n = 1z; n <= MAX_TERMS; n += 1) {
		if (wins[n].used) {
			win_close(n);
		};
		wins[n].pid = 0;
	};
	wm_active = false;
	for (let y = 0u64; y < fb_height; y += 1) {
		let out = pixel_row(y);
		for (let x = 0z; x < fb_width: size; x += 1) {
			out[x] = palette[0];
		};
	};
	for (let i = 0z; i < MAX_COLS * MAX_ROWS; i += 1) {
		shown[i] = 0xFFFF;
	};
};

fn gui_syscall(number: u64, a: u64, b: u64, c: u64, d: u64) u64 = {
	if (number == SYS_GUI_OPEN) {
		return gui_open(a);
	};
	// the rest are for whoever holds the screen
	if (!wm_active || wm_owner != current) {
		return FAILED;
	};
	reap();
	if (number == SYS_GUI_PRESENT) {
		return gui_present(a, b, c, d);
	};
	if (number == SYS_GUI_MOUSE) {
		return mouse_read(): u64;
	};
	if (number == SYS_GUI_PALETTE && user_writable(a, 64)) {
		let to = a: uintptr: *[*]u32;
		for (let i = 0z; i < 16; i += 1) {
			to[i] = palette[i];
		};
		return 0;
	};
	if (number == SYS_WIN_OPEN) {
		return win_open(a, b);
	};
	if (number == SYS_WIN_FOCUS) {
		wm_focus = 0;
		if (win_ok(a)) {
			wm_focus = a: size;
		};
		return 0;
	};
	if (!win_ok(a)) {
		return FAILED;
	};
	const n = a: size;
	if (number == SYS_WIN_CLOSE) {
		win_close(n);
	} else if (number == SYS_WIN_READ) {
		return win_read(n, b);
	} else if (number == SYS_WIN_KEY) {
		window_push(n, b: u8);
	} else if (number == SYS_WIN_RESIZE) {
		win_resize(n, b, c);
	} else {
		return FAILED;
	};
	return 0;
};
