def CURSOR: u16 = 0x0080;

let fb_tag: u64 = 0;
let fb_addr: u64 = 0;
let fb_pitch: u64 = 0;
let fb_width: u64 = 0;
let fb_height: u64 = 0;

// One screen of text per console: 0 is the full screen, the rest are windows.
let cells: [CONSOLES * MAX_COLS * MAX_ROWS]u16 = [0...];
let shown: [MAX_COLS * MAX_ROWS]u16 = [0xFFFF...];

fn screen_cells() *[*]u16 = cells_of(active);
fn cells_of(n: size) *[*]u16 =
	&cells[n * MAX_COLS * MAX_ROWS]: *opaque: *[*]u16;

fn pixel_row(y: u64) *[*]u32 = (fb_addr + y * fb_pitch): uintptr: *[*]u32;

fn video_init() void = {
	if (fb_tag == 0 || *((fb_tag + 28): uintptr: *u8) != 32
			|| *((fb_tag + 29): uintptr: *u8) != 1) {
		print("no 32-bit framebuffer: use the serial console\n");
		return;
	};
	const addr = read64(fb_tag + 8);
	const pitch = read32(fb_tag + 16): u64;
	const width = read32(fb_tag + 20): u64;
	const height = read32(fb_tag + 24): u64;
	if (width < 640 || height < 400
			|| addr + pitch * height > 0x100000000) {
		print("unusable framebuffer: use the serial console\n");
		return;
	};
	fb_addr = addr;
	fb_pitch = pitch;
	fb_width = width;
	fb_height = height;
	set_scale(1);
};

fn set_scale(n: size) void = {
	scale = n;
	history_count = 0;
	view_back = 0;
	if (fb_addr != 0) {
		cols = fb_width: size / (8 * scale);
		rows = fb_height: size / (16 * scale);
		if (cols > MAX_COLS) {
			cols = MAX_COLS;
		};
		if (rows > MAX_ROWS) {
			rows = MAX_ROWS;
		};
		for (let y = 0u64; y < fb_height; y += 1) {
			let line_pixels = pixel_row(y);
			for (let x = 0z; x < fb_width: size; x += 1) {
				line_pixels[x] = palette[0];
			};
		};
		for (let i = 0z; i < MAX_COLS * MAX_ROWS; i += 1) {
			shown[i] = 0xFFFF;
		};
	};
	console_clear();
};

const default_palette: [16]u32 = [
	0x000000, 0xA7C7E7, 0xB5EAB5, 0xB2E2E2,
	0xF4A6A6, 0xD7B9E8, 0xE8C4A0, 0xD9D6DE,
	0x9E99AA, 0xBDD7FF, 0xC1F7C1, 0xC4F5F5,
	0xFFB3BA, 0xFFC6F0, 0xFDFDB0, 0xFAF5FF,
];

// The colours in use: the defaults, then whatever [cfg[tty[conf changes.
let palette: [16]u32 = [0...];
def THEME_MAX: size = 1024;
let theme: [THEME_MAX]u8 = [0...];

fn hex_digit(c: u8) u32 = {
	if (c >= '0': u8 && c <= '9': u8) {
		return (c - '0': u8): u32;
	} else if (c >= 'a': u8 && c <= 'f': u8) {
		return (c - 'a': u8): u32 + 10;
	} else if (c >= 'A': u8 && c <= 'F': u8) {
		return (c - 'A': u8): u32 + 10;
	};
	return 16; // not a hex digit
};

// One "name=rrggbb" line. Anything else is ignored.
fn theme_line(from: size, to: size) void = {
	let eq = from;
	for (eq < to && theme[eq] != '=': u8) {
		eq += 1;
	};
	if (eq == to) {
		return;
	};
	let start = eq + 1;
	if (start < to && theme[start] == '#': u8) {
		start += 1;
	};
	if (to - start != 6) {
		return;
	};
	let value = 0u32;
	for (let i = start; i < to; i += 1) {
		const digit = hex_digit(theme[i]);
		if (digit > 15) {
			return;
		};
		value = value << 4 | digit;
	};
	for (let n = 0z; n < len(color_names); n += 1) {
		const name = str_bytes(color_names[n]);
		if (eq - from != len(color_names[n])) {
			continue;
		};
		let same = true;
		for (let i = 0z; i < eq - from; i += 1) {
			if (theme[from + i] != name[i]) {
				same = false;
				break;
			};
		};
		if (same) {
			palette[n] = value;
		};
	};
};

fn theme_load() void = {
	let old: [16]u32 = [0...];
	for (let i = 0z; i < 16; i += 1) {
		old[i] = palette[i];
		palette[i] = default_palette[i];
	};

	let node = find_str(ROOT, "cfg");
	if (node != NONE) {
		node = find_str(node, "tty");
	};
	if (node != NONE) {
		node = find_str(node, "conf");
	};
	if (node != NONE && kinds[node] == FILE) {
		let n = content_lens[node];
		if (n > THEME_MAX) {
			n = THEME_MAX;
		};
		for (let i = 0z; i < n; i += 1) {
			theme[i] = file_byte(node, i);
		};
		let start = 0z;
		for (let i = 0z; i <= n; i += 1) {
			if (i < n && theme[i] != '\n': u8) {
				continue;
			};
			let end = i;
			for (end > start && (theme[end - 1] == ' ': u8
					|| theme[end - 1] == '\r': u8)) {
				end -= 1;
			};
			theme_line(start, end);
			start = i + 1;
		};
	};

	let changed = false;
	for (let i = 0z; i < 16; i += 1) {
		if (old[i] != palette[i]) {
			changed = true;
		};
	};
	if (!changed) {
		return;
	};
	serial_ink = 0xFFFF; // send the colour again
	if (fb_addr == 0 || wm_active) {
		return;
	};
	// repaint everything, including the edges outside the text
	for (let y = 0u64; y < fb_height; y += 1) {
		let line_pixels = pixel_row(y);
		for (let x = 0z; x < fb_width: size; x += 1) {
			line_pixels[x] = palette[0];
		};
	};
	for (let i = 0z; i < MAX_COLS * MAX_ROWS; i += 1) {
		shown[i] = 0xFFFF;
	};
};

fn rgb(n: u16) u32 = palette[(n & 15): size];

fn draw_cell(i: size, cell: u16) void = {
	let c = (cell & 0x7F): size;
	if (c < 0x20 || c > 0x7E) {
		c = 0x20;
	};
	const fg = rgb((cell >> 8) & 0xF);
	const bg = rgb((cell >> 12) & 0xF);
	const x = (i % cols) * 8 * scale;
	const y = (i / cols) * 16 * scale;
	for (let dy = 0z; dy < 16 * scale; dy += 1) {
		let bits = font[(c - 0x20) * 16 + dy / scale];
		if (cell & CURSOR != 0 && dy / scale >= 14) {
			bits = 0xFF;
		};
		let line_pixels = pixel_row((y + dy): u64);
		for (let dx = 0z; dx < 8 * scale; dx += 1) {
			if (bits & (0x80u8 >> (dx / scale): u32) != 0) {
				line_pixels[x + dx] = fg;
			} else {
				line_pixels[x + dx] = bg;
			};
		};
	};
};

// Only console 0 is painted directly: windows are drawn by Garuda.
fn screen_flush() void = {
	if (fb_addr == 0 || wm_active || big_owner != 0 || active != 0) {
		return;
	};
	for (let i = 0z; i < cols * rows; i += 1) {
		let want = visible_cell(i);
		if (view_back == 0 && i == cursor) {
			want |= CURSOR;
		};
		if (want != shown[i]) {
			draw_cell(i, want);
			shown[i] = want;
		};
	};
};
