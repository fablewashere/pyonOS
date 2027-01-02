// Garuda: pyonOS's window manager. It draws into a back buffer that the kernel
// maps for it, then asks for the changed area to be copied to the screen.

def SCRATCH: u64 = 0x40A00000; // GUI_BASE + 8 MiB
def BACK: u64 = 0x40200000;
def MAX_WINS: size = 6;
def SLOTS: size = 7;
def MAX_CELLS: size = 15840; // 240 * 66
def CURSOR: u16 = 0x0080;
def GAME: u64 = 0x40A40000; // Doom's frame, after the cells in SCRATCH
def GAME_W: i64 = 640;
def GAME_H: i64 = 400;

def BORDER: i64 = 2;
def TITLE: i64 = 22;
def BAR_H: i64 = 24;
def EDGE: i64 = 8; // how close to an edge counts as grabbing it

def DESK: u32 = 0x3B3552;
def PANEL: u32 = 0xD9D6DE;
def TEXT_DARK: u32 = 0x1E1B2E;
def BUTTON: u32 = 0xFAF5FF;
def FRAME: u32 = 0x6C6685;
def FOCUSED: u32 = 0xFFC6F0;
def CLOSE: u32 = 0xF4707A;

type window = struct {
	used: bool,
	x: i64,
	y: i64,
	cols: size,
	rows: size,
};

let wins: [SLOTS]window = [window {
	used = false,
	x = 0,
	y = 0,
	cols = 80,
	rows = 24,
}...];

let order: [MAX_WINS]size = [0...]; // back to front
let order_len: size = 0;
let focused: size = 0;
let quit: bool = false;
let palette: [16]u32 = [0...];
let game: size = 0; // the window Doom is in, 0 for none
let game_frame: u64 = 0;
let old_cols: size = 80; // its size as a terminal
let old_rows: size = 24;

let width: i64 = 0;
let height: i64 = 0;
let clip_x0: i64 = 0;
let clip_y0: i64 = 0;
let clip_x1: i64 = 0;
let clip_y1: i64 = 0;
let damaged: bool = false;

let mouse_x: i64 = 0;
let mouse_y: i64 = 0;
let packet: [3]u8 = [0...];
let packet_len: size = 0;
let left_down: bool = false;

let dragging: size = 0; // window being moved or resized, 0 for none
let resize_x: bool = false;
let resize_y: bool = false;
let drag_x: i64 = 0;
let drag_y: i64 = 0;

// ---- system calls ----

fn gui(number: u64, a: u64, b: u64, c: u64, d: u64) u64 =
	sys_call(number, a, b, c, d, 0);

fn back_buffer() *[*]u32 = BACK: uintptr: *[*]u32;

// What each window shows now, and one spare for reading into.
fn cells_of(n: size) *[*]u16 =
	(SCRATCH + (n * MAX_CELLS * 2): u64): uintptr: *[*]u16;

// ---- drawing ----

fn win_w(n: size) i64 = (wins[n].cols * 8): i64 + 2 * BORDER;
fn win_h(n: size) i64 = (wins[n].rows * 16): i64 + TITLE + BORDER;

fn damage(x: i64, y: i64, w: i64, h: i64) void = {
	let x0 = x;
	let y0 = y;
	let x1 = x + w;
	let y1 = y + h;
	if (x0 < 0) {
		x0 = 0;
	};
	if (y0 < 0) {
		y0 = 0;
	};
	if (x1 > width) {
		x1 = width;
	};
	if (y1 > height) {
		y1 = height;
	};
	if (x0 >= x1 || y0 >= y1) {
		return;
	};
	if (!damaged) {
		clip_x0 = x0;
		clip_y0 = y0;
		clip_x1 = x1;
		clip_y1 = y1;
		damaged = true;
		return;
	};
	if (x0 < clip_x0) {
		clip_x0 = x0;
	};
	if (y0 < clip_y0) {
		clip_y0 = y0;
	};
	if (x1 > clip_x1) {
		clip_x1 = x1;
	};
	if (y1 > clip_y1) {
		clip_y1 = y1;
	};
};

fn damage_window(n: size) void =
	damage(wins[n].x, wins[n].y, win_w(n), win_h(n));

fn outside_clip(x: i64, y: i64, w: i64, h: i64) bool =
	x >= clip_x1 || y >= clip_y1 || x + w <= clip_x0 || y + h <= clip_y0;

fn fill(x: i64, y: i64, w: i64, h: i64, color: u32) void = {
	if (outside_clip(x, y, w, h)) {
		return;
	};
	let x0 = x;
	let y0 = y;
	let x1 = x + w;
	let y1 = y + h;
	if (x0 < clip_x0) {
		x0 = clip_x0;
	};
	if (y0 < clip_y0) {
		y0 = clip_y0;
	};
	if (x1 > clip_x1) {
		x1 = clip_x1;
	};
	if (y1 > clip_y1) {
		y1 = clip_y1;
	};
	for (let row = y0; row < y1; row += 1) {
		let at = (row * width + x0): size;
		for (let col = x0; col < x1; col += 1) {
			back_buffer()[at] = color;
			at += 1;
		};
	};
};

fn glyph(x: i64, y: i64, c: u8, fg: u32, bg: u32, underline: bool) void = {
	if (outside_clip(x, y, 8, 16)) {
		return;
	};
	let code = c: size;
	if (code < 0x20 || code > 0x7E) {
		code = 0x20;
	};
	for (let dy = 0z; dy < 16; dy += 1) {
		const row = y + dy: i64;
		if (row < clip_y0 || row >= clip_y1) {
			continue;
		};
		let bits = font[(code - 0x20) * 16 + dy];
		if (underline && dy >= 14) {
			bits = 0xFF;
		};
		for (let dx = 0z; dx < 8; dx += 1) {
			const col = x + dx: i64;
			if (col < clip_x0 || col >= clip_x1) {
				continue;
			};
			let color = bg;
			if (bits & (0x80u8 >> dx: u32) != 0) {
				color = fg;
			};
			back_buffer()[(row * width + col): size] = color;
		};
	};
};

fn wm_label(x: i64, y: i64, s: str, fg: u32, bg: u32) void = {
	if (len(s) == 0) {
		return;
	};
	const view = &s: *string_repr;
	const b = view.data as *[*]const u8;
	for (let i = 0z; i < len(s); i += 1) {
		glyph(x + (i * 8): i64, y, b[i], fg, bg, false);
	};
};

fn rgb(n: u16) u32 = palette[(n & 15): size];

fn exit_x() i64 = width - 108;

fn game_buffer() *[*]u32 = GAME: uintptr: *[*]u32;

fn draw_game(x: i64, y: i64) void = {
	let x0 = x;
	let y0 = y;
	let x1 = x + GAME_W;
	let y1 = y + GAME_H;
	if (x0 < clip_x0) {
		x0 = clip_x0;
	};
	if (y0 < clip_y0) {
		y0 = clip_y0;
	};
	if (x1 > clip_x1) {
		x1 = clip_x1;
	};
	if (y1 > clip_y1) {
		y1 = clip_y1;
	};
	for (let row = y0; row < y1; row += 1) {
		let from = ((row - y) * GAME_W + x0 - x): size;
		let at = (row * width + x0): size;
		for (let col = x0; col < x1; col += 1) {
			back_buffer()[at] = game_buffer()[from];
			at += 1;
			from += 1;
		};
	};
};

fn draw_window(n: size) void = {
	const x = wins[n].x;
	const y = wins[n].y;
	const w = win_w(n);
	const h = win_h(n);
	if (outside_clip(x, y, w, h)) {
		return;
	};
	let frame = FRAME;
	if (n == focused) {
		frame = FOCUSED;
	};
	fill(x, y, w, TITLE, frame);
	fill(x, y + TITLE, BORDER, h - TITLE, frame);
	fill(x + w - BORDER, y + TITLE, BORDER, h - TITLE, frame);
	fill(x, y + h - BORDER, w, BORDER, frame);
	let title = "terminal ";
	if (n == game) {
		title = "doom     ";
	};
	wm_label(x + 8, y + 3, title, TEXT_DARK, frame);
	glyph(x + 80, y + 3, '0': u8 + n: u8, TEXT_DARK, frame, false);
	fill(x + w - 22, y + 3, 16, 16, CLOSE);
	glyph(x + w - 18, y + 3, 'x': u8, TEXT_DARK, CLOSE, false);

	if (n == game) {
		draw_game(x + BORDER, y + TITLE);
		return;
	};

	const cells = cells_of(n);
	const cols = wins[n].cols;
	for (let i = 0z; i < cols * wins[n].rows; i += 1) {
		const cell = cells[i];
		glyph(x + BORDER + (i % cols * 8): i64,
			y + TITLE + (i / cols * 16): i64,
			(cell & 0x7F): u8, rgb((cell >> 8) & 0xF),
			rgb((cell >> 12) & 0xF), cell & CURSOR != 0);
	};

	// the resize grip
	for (let step = 0i64; step < 5; step += 1) {
		fill(x + w - 3 - step * 3, y + h - 15 + step * 3,
			3, 15 - step * 3, frame);
	};
};

fn compose() void = {
	fill(0, 0, width, height, DESK);
	for (let i = 0z; i < order_len; i += 1) {
		draw_window(order[i]);
	};
	fill(0, 0, width, BAR_H, PANEL);
	fill(4, 3, 128, 18, BUTTON);
	wm_label(12, 4, "+ New terminal", TEXT_DARK, BUTTON);
	wm_label(148, 4, "garuda", TEXT_DARK, PANEL);
	fill(exit_x(), 3, 104, 18, BUTTON);
	wm_label(exit_x() + 4, 4, "Exit garuda", TEXT_DARK, BUTTON);
};

const arrow: [16]u16 = [
	0x800, 0xC00, 0xE00, 0xF00, 0xF80, 0xFC0, 0xFE0, 0xFF0,
	0xFF8, 0xFC0, 0xEE0, 0xCE0, 0x870, 0x070, 0x038, 0x038,
];

let under: [192]u32 = [0...]; // what the pointer covers: 12 by 16

fn present(x: i64, y: i64, w: i64, h: i64) void =
	gui(36, x: u64, y: u64, w: u64, h: u64): void;

// The pointer is drawn just long enough to be copied to the screen, so the
// back buffer never keeps it.
fn show(x: i64, y: i64, w: i64, h: i64) void = {
	let back = back_buffer();
	for (let dy = 0z; dy < 16; dy += 1) {
		const row = mouse_y + dy: i64;
		for (let dx = 0z; dx < 12; dx += 1) {
			const col = mouse_x + dx: i64;
			if (row >= height || col >= width) {
				continue;
			};
			const i = (row * width + col): size;
			under[dy * 12 + dx] = back[i];
			const bit = 0x800u16 >> dx: u32;
			if (arrow[dy] & bit == 0) {
				continue;
			};
			// black edge, white inside
			let color = 0xFFFFFFu32;
			if (dx == 0 || dy == 15 || arrow[dy] & (bit >> 1) == 0
					|| arrow[dy - 1] & bit == 0) {
				color = 0;
			};
			back[i] = color;
		};
	};
	present(x, y, w, h);
	present(mouse_x, mouse_y, 12, 16);
	for (let dy = 0z; dy < 16; dy += 1) {
		const row = mouse_y + dy: i64;
		for (let dx = 0z; dx < 12; dx += 1) {
			const col = mouse_x + dx: i64;
			if (row < height && col < width) {
				back[(row * width + col): size] = under[dy * 12 + dx];
			};
		};
	};
};

// ---- windows ----

fn order_remove(n: size) void = {
	let to = 0z;
	for (let i = 0z; i < order_len; i += 1) {
		if (order[i] != n) {
			order[to] = order[i];
			to += 1;
		};
	};
	order_len = to;
};

fn set_focus(n: size) void = {
	focused = n;
	gui(43, n: u64, 0, 0, 0);
};

fn focus_top() void = {
	if (order_len == 0) {
		set_focus(0);
		return;
	};
	set_focus(order[order_len - 1]);
	damage_window(focused);
};

fn raise(n: size) void = {
	if (n == focused) {
		return;
	};
	if (focused != 0) {
		damage_window(focused);
	};
	order_remove(n);
	order[order_len] = n;
	order_len += 1;
	focus_top();
};

// Reads every window again and notes the cells that changed. A window whose
// shell has ended is dropped.
fn check_windows() void = {
	const fresh = cells_of(0);
	for (let n = 1z; n < SLOTS; n += 1) {
		if (!wins[n].used) {
			continue;
		};
		const size_now = gui(41, n: u64, fresh: uintptr: u64, 0, 0);
		if (size_now == FAILED) {
			forget(n);
			continue;
		};
		const cols = wins[n].cols;
		let cells = cells_of(n);
		for (let i = 0z; i < cols * wins[n].rows; i += 1) {
			if (fresh[i] != cells[i]) {
				cells[i] = fresh[i];
				damage(wins[n].x + BORDER + (i % cols * 8): i64,
					wins[n].y + TITLE + (i / cols * 16): i64, 8, 16);
			};
		};
	};
};

fn forget(n: size) void = {
	damage_window(n);
	wins[n].used = false;
	order_remove(n);
	if (game == n) {
		game = 0;
	};
	if (dragging == n) {
		dragging = 0;
	};
	focus_top();
};

fn close_window(n: size) void = {
	gui(40, n: u64, 0, 0, 0);
	forget(n);
};

fn open_window() void = {
	const id = gui(39, 80, 24, 0, 0);
	if (id == FAILED) {
		return;
	};
	const n = id: size;
	wins[n].used = true;
	wins[n].cols = 80;
	wins[n].rows = 24;
	// cascade, staying on the screen
	let x = 24 + ((n - 1) * 40): i64;
	let y = BAR_H + 16 + ((n - 1) * 32): i64;
	if (x + win_w(n) > width) {
		x = width - win_w(n);
	};
	if (y + win_h(n) > height) {
		y = BAR_H;
	};
	wins[n].x = x;
	wins[n].y = y;
	let cells = cells_of(n);
	for (let i = 0z; i < MAX_CELLS; i += 1) {
		cells[i] = 0;
	};
	if (focused != 0) {
		damage_window(focused);
	};
	order[order_len] = n;
	order_len += 1;
	focus_top();
};

// ---- mouse ----

fn press() void = {
	if (mouse_y < BAR_H) {
		if (mouse_x >= 4 && mouse_x < 132) {
			open_window();
		} else if (mouse_x >= exit_x()) {
			quit = true;
		};
		return;
	};
	for (let i = order_len; i > 0; i -= 1) {
		const n = order[i - 1];
		const dx = mouse_x - wins[n].x;
		const dy = mouse_y - wins[n].y;
		const w = win_w(n);
		const h = win_h(n);
		if (dx < 0 || dy < 0 || dx >= w || dy >= h) {
			continue;
		};
		raise(n);
		if (dy < TITLE && dx >= w - 24) {
			close_window(n);
			return;
		};
		// the right edge, the bottom edge, or the corner grip; Doom's
		// window has a fixed size
		const corner = dx >= w - 16 && dy >= h - 16;
		resize_x = n != game && (corner || (dy >= TITLE && dx >= w - EDGE));
		resize_y = n != game && (corner || dy >= h - EDGE);
		if (resize_x || resize_y) {
			dragging = n;
			drag_x = w - dx; // from the pointer to the far edge
			drag_y = h - dy;
		} else if (dy < TITLE) {
			dragging = n;
			drag_x = dx;
			drag_y = dy;
		};
		return;
	};
};

// Sizes are in characters, within what the kernel allows.
fn fit(pixels: i64, cell: i64, low: i64, high: i64) size = {
	let n = pixels / cell;
	if (n < low) {
		n = low;
	};
	if (n > high) {
		n = high;
	};
	return n: size;
};

fn resize() void = {
	const n = dragging;
	let cols = wins[n].cols;
	let rows = wins[n].rows;
	if (resize_x) {
		cols = fit(mouse_x + drag_x - wins[n].x - 2 * BORDER, 8, 60, 240);
	};
	if (resize_y) {
		rows = fit(mouse_y + drag_y - wins[n].y - TITLE - BORDER,
			16, 6, 66);
	};
	set_size(n, cols, rows);
};

fn set_size(n: size, cols: size, rows: size) void = {
	if (cols == wins[n].cols && rows == wins[n].rows) {
		return;
	};
	damage_window(n);
	gui(44, n: u64, cols: u64, rows: u64, 0);
	wins[n].cols = cols;
	wins[n].rows = rows;
	// the rows are laid out differently now: read and draw them all
	let cells = cells_of(n);
	gui(41, n: u64, cells: uintptr: u64, 0, 0);
	damage_window(n);
};

// Fits a window to Doom's frame when it starts there, puts it back when it
// ends, and picks up new frames.
fn check_game() void = {
	const state = gui(48, 0, 0, 0, 0);
	let n = 0z;
	if (state != FAILED) {
		n = (state & 0xFF): size;
	};
	if (n >= SLOTS || !wins[n].used) {
		n = 0; // slot 0 is never used
	};
	if (n != game) {
		if (game != 0) {
			set_size(game, old_cols, old_rows);
			damage_window(game);
		};
		game = n;
		game_frame = 0;
		if (n != 0) {
			old_cols = wins[n].cols;
			old_rows = wins[n].rows;
			if (dragging == n) {
				dragging = 0;
			};
			for (let i = 0z; i < (GAME_W * GAME_H): size; i += 1) {
				game_buffer()[i] = 0;
			};
			set_size(n, 80, 25); // 640x400
			damage_window(n);
			// bring all of it onto the screen
			if (wins[n].x + win_w(n) > width) {
				wins[n].x = width - win_w(n);
			};
			if (wins[n].x < 0) {
				wins[n].x = 0;
			};
			if (wins[n].y + win_h(n) > height) {
				wins[n].y = height - win_h(n);
			};
			if (wins[n].y < BAR_H) {
				wins[n].y = BAR_H;
			};
			damage_window(n);
		};
	};
	if (game != 0 && state >> 8 != game_frame) {
		game_frame = state >> 8;
		gui(49, GAME, 0, 0, 0): void;
		damage(wins[game].x + BORDER, wins[game].y + TITLE,
			GAME_W, GAME_H);
	};
};

fn drag() void = {
	if (dragging == 0) {
		return;
	};
	if (resize_x || resize_y) {
		resize();
		return;
	};
	let x = mouse_x - drag_x;
	let y = mouse_y - drag_y;
	// keep part of the title bar reachable
	if (x < 40 - win_w(dragging)) {
		x = 40 - win_w(dragging);
	};
	if (x > width - 40) {
		x = width - 40;
	};
	if (y < BAR_H) {
		y = BAR_H;
	};
	if (y > height - TITLE) {
		y = height - TITLE;
	};
	if (x == wins[dragging].x && y == wins[dragging].y) {
		return;
	};
	damage_window(dragging);
	wins[dragging].x = x;
	wins[dragging].y = y;
	damage_window(dragging);
};

fn mouse_poll() void = {
	for (true) {
		const byte = gui(37, 0, 0, 0, 0);
		if (byte >= 256) {
			break;
		};
		// bit 3 is set in every first byte: use it to stay in step
		if (packet_len == 0 && byte & 0x08 == 0) {
			continue;
		};
		packet[packet_len] = byte: u8;
		packet_len += 1;
		if (packet_len < 3) {
			continue;
		};
		packet_len = 0;

		const flags = packet[0];
		if (flags & 0xC0 == 0) {
			let dx = packet[1]: i64;
			let dy = packet[2]: i64;
			if (flags & 0x10 != 0) {
				dx -= 256;
			};
			if (flags & 0x20 != 0) {
				dy -= 256;
			};
			mouse_x += dx;
			mouse_y -= dy;
		};
		if (mouse_x < 0) {
			mouse_x = 0;
		};
		if (mouse_y < 0) {
			mouse_y = 0;
		};
		if (mouse_x >= width) {
			mouse_x = width - 1;
		};
		if (mouse_y >= height) {
			mouse_y = height - 1;
		};

		const down = flags & 1 != 0;
		if (down && !left_down) {
			press();
		};
		drag();
		if (!down) {
			dragging = 0;
		};
		left_down = down;
	};
};

// ---- the main loop ----

export fn user_main() void = {
	sys_call(15, 0, 0, 0, 0, 0); // Ctrl+C belongs to the focused window
	let info: [2]u64 = [0...];
	if (gui(35, (&info: *opaque: uintptr): u64, 0, 0, 0) == FAILED) {
		sys_exit(0);
	};
	width = info[0]: i64;
	height = info[1]: i64;
	mouse_x = width / 2;
	mouse_y = height / 2;
	damage(0, 0, width, height);
	open_window();

	let old_x = mouse_x;
	let old_y = mouse_y;
	for (!quit) {
		mouse_poll();
		for (true) {
			const c = poll_key();
			if (c == 0) {
				break;
			};
			gui(42, focused: u64, c: u64, 0, 0);
		};

		let colors: [16]u32 = [0...];
		gui(38, (&colors: *opaque: uintptr): u64, 0, 0, 0);
		for (let i = 0z; i < 16; i += 1) {
			if (colors[i] != palette[i]) {
				palette[i] = colors[i];
				damage(0, 0, width, height);
			};
		};
		check_windows();
		check_game();

		if (damaged) {
			compose();
			damaged = false;
			show(clip_x0, clip_y0,
				clip_x1 - clip_x0, clip_y1 - clip_y0);
			if (old_x != mouse_x || old_y != mouse_y) {
				move_pointer(old_x, old_y);
			};
		} else if (old_x != mouse_x || old_y != mouse_y) {
			move_pointer(old_x, old_y);
		};
		old_x = mouse_x;
		old_y = mouse_y;
		sys_call(33, 2, 0, 0, 0, 0); // let the windows run
	};
	// exiting closes the windows and gives the screen back
};

// Wipes the pointer from where it was and shows it where it is.
fn move_pointer(x: i64, y: i64) void = show(x, y, 12, 16);
