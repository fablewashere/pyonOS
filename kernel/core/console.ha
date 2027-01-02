def MAX_COLS: size = 240;
def MAX_ROWS: size = 67;
def MAX_SCALE: size = 4;

let cols: size = 240;
let rows: size = 67;
let scale: size = 1;
def COLOR: u16 = 0x0F00;

let ink: u16 = 0x0F00;        // colour of the text being printed
let serial_ink: u16 = 0x0F00; // colour the serial terminal is using

fn serial_rgb_part(value: u32) void = {
	if (value >= 10) {
		serial_rgb_part(value / 10);
	};
	serial_putc('0': u8 + (value % 10): u8);
};

// Tells the serial terminal which colour comes next.
fn serial_color(color: u16) void = {
	const bg = ((color >> 12) & 0xF): size;
	const fg = ((color >> 8) & 0xF): size;
	// plain white stays the terminal's own colour
	if (bg == 0 && fg == 15 && palette[15] == default_palette[15]) {
		serial_str("\x1b[0m");
		return;
	};
	let value = palette[fg];
	if (bg != 0) {
		serial_str("\x1b[0;48;2;");
		value = palette[bg];
	} else {
		serial_str("\x1b[0;38;2;");
	};
	serial_rgb_part((value >> 16) & 0xFF);
	serial_putc(';': u8);
	serial_rgb_part((value >> 8) & 0xFF);
	serial_putc(';': u8);
	serial_rgb_part(value & 0xFF);
	serial_putc('m': u8);
};

let cursor: size = 0;

type string_repr = struct {
	data: nullable *[*]const u8,
	length: size,
	capacity: size,
};

fn str_bytes(s: str) *[*]const u8 = {
	const view = &s: *string_repr;
	return view.data as *[*]const u8;
};

fn console_clear() void = {
	let screen = screen_cells();
	for (let i = 0z; i < cols * rows; i += 1) {
		screen[i] = COLOR | 0x20;
	};
	cursor = 0;
};

def HISTORY: size = 500;

let history: [CONSOLES * HISTORY * MAX_COLS]u16 = [0...];

fn history_of(n: size) *[*]u16 =
	&history[n * HISTORY * MAX_COLS]: *opaque: *[*]u16;
let history_next: size = 0;
let history_count: size = 0;
let view_back: size = 0; // rows scrolled up from the bottom

fn scroll_view(up: bool) void = {
	const step = rows / 2;
	if (up) {
		view_back += step;
		if (view_back > history_count) {
			view_back = history_count;
		};
	} else if (view_back > step) {
		view_back -= step;
	} else {
		view_back = 0;
	};
	screen_flush();
};

// The cell to show at position i, taking scrollback into account.
fn visible_cell(i: size) u16 = {
	const row = i / cols;
	if (row >= view_back) {
		return screen_cells()[i - view_back * cols];
	};
	const line_index = (history_next + HISTORY - view_back + row) % HISTORY;
	return history_of(active)[line_index * MAX_COLS + i % cols];
};

fn scroll() void = {
	let screen = screen_cells();
	// blank past the edge, in case a window is later made wider
	for (let i = 0z; i < MAX_COLS; i += 1) {
		let cell = COLOR | 0x20;
		if (i < cols) {
			cell = screen[i];
		};
		history_of(active)[history_next * MAX_COLS + i] = cell;
	};
	history_next = (history_next + 1) % HISTORY;
	if (history_count < HISTORY) {
		history_count += 1;
	};
	for (let i = 0z; i < cols * (rows - 1); i += 1) {
		screen[i] = screen[i + cols];
	};
	for (let i = cols * (rows - 1); i < cols * rows; i += 1) {
		screen[i] = COLOR | 0x20;
	};
	cursor -= cols;
};

fn putc(c: u8) void = {
	let screen = screen_cells();
	if (c == '\n': u8) {
		serial_putc('\r': u8);
		serial_putc(c);
		cursor += cols - (cursor % cols);
	} else if (c == 0x08) {
		serial_putc(c);
		if (cursor > 0) {
			cursor -= 1;
		};
	} else {
		if (ink != serial_ink && active == 0) {
			serial_color(ink);
			serial_ink = ink;
		};
		serial_putc(c);
		screen[cursor] = ink | (c: u16);
		cursor += 1;
	};
	if (cursor >= cols * rows) {
		scroll();
	};
};

fn print(s: str) void = {
	if (len(s) == 0) {
		return;
	};
	const data = str_bytes(s);
	for (let i = 0z; i < len(s); i += 1) {
		putc(data[i]);
	};
};

fn print_dec(value: u64) void = {
	let digits: [20]u8 = [0...];
	let n = 0z;
	let v = value;
	for (true) {
		digits[n] = (v % 10): u8 + '0': u8;
		n += 1;
		v /= 10;
		if (v == 0) {
			break;
		};
	};
	for (n > 0) {
		n -= 1;
		putc(digits[n]);
	};
};

fn print_hex(value: u64) void = {
	print("0x");
	for (let i = 0u64; i < 16; i += 1) {
		const nibble = ((value >> ((15 - i) * 4)) & 0xF): u8;
		if (nibble < 10) {
			putc('0': u8 + nibble);
		} else {
			putc('a': u8 + (nibble - 10));
		};
	};
};

// A process prints into its own console. The variables above always describe
// the active one; the others are parked here.
def MAX_TERMS: size = 6;
def CONSOLES: size = 7; // MAX_TERMS + 1

type console = struct {
	cursor: size,
	cols: size,
	rows: size,
	history_next: size,
	history_count: size,
	view_back: size,
};

let consoles: [CONSOLES]console = [console {
	cursor = 0,
	cols = 80,
	rows = 24,
	history_next = 0,
	history_count = 0,
	view_back = 0,
}...];

let active: size = 0;

@symbol("serial_set_mute") fn serial_set_mute(on: u8) void;

fn console_switch(n: size) void = {
	if (n == active) {
		return;
	};
	consoles[active] = console {
		cursor = cursor,
		cols = cols,
		rows = rows,
		history_next = history_next,
		history_count = history_count,
		view_back = view_back,
	};
	active = n;
	cursor = consoles[n].cursor;
	cols = consoles[n].cols;
	rows = consoles[n].rows;
	history_next = consoles[n].history_next;
	history_count = consoles[n].history_count;
	view_back = consoles[n].view_back;
	// windows are not mirrored to the serial port
	if (n == 0) {
		serial_set_mute(0);
	} else {
		serial_set_mute(1);
	};
};
