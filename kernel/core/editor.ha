fn text_rows() size = rows - 1;
def BAR: u16 = 0x7000;

let edit_buf: [DATA_MAX]u8 = [0...];
let edit_len: size = 0;
let edit_pos: size = 0;
let edit_top: size = 0;

fn serial_str(s: str) void = {
	const b = str_bytes(s);
	for (let i = 0z; i < len(s); i += 1) {
		serial_putc(b[i]);
	};
};

fn serial_num(v: size) void = {
	if (v >= 10) {
		serial_num(v / 10);
	};
	serial_putc('0': u8 + (v % 10): u8);
};

fn serial_move(row: size, col: size) void = {
	serial_str("\x1b[");
	serial_num(row + 1);
	serial_str(";");
	serial_num(col + 1);
	serial_str("H");
};

fn row_of(at: size) size = {
	let row = 0z;
	let col = 0z;
	for (let i = 0z; i < at; i += 1) {
		col += 1;
		if (edit_buf[i] == '\n': u8 || col == cols) {
			row += 1;
			col = 0;
		};
	};
	return row;
};

fn col_of(at: size) size = {
	let col = 0z;
	for (let i = 0z; i < at; i += 1) {
		col += 1;
		if (edit_buf[i] == '\n': u8 || col == cols) {
			col = 0;
		};
	};
	return col;
};

fn move_row(target: size) void = {
	const want = col_of(edit_pos);
	let row = 0z;
	let col = 0z;
	for (let i = 0z; i <= edit_len; i += 1) {
		if (row == target && col <= want) {
			edit_pos = i;
		};
		if (row > target || i == edit_len) {
			break;
		};
		col += 1;
		if (edit_buf[i] == '\n': u8 || col == cols) {
			row += 1;
			col = 0;
		};
	};
};

fn draw(from: size, to: size, status: str) void = {
	const cur_row = row_of(edit_pos);
	const cur_col = col_of(edit_pos);
	if (cur_row < edit_top) {
		edit_top = cur_row;
	};
	if (cur_row >= edit_top + text_rows()) {
		edit_top = cur_row - text_rows() + 1;
	};

	let screen = screen_cells();
	for (let i = 0z; i < cols * text_rows(); i += 1) {
		screen[i] = COLOR | 0x20;
	};
	serial_str("\x1b[2J");

	let row = 0z;
	let col = 0z;
	for (let i = 0z; i < edit_len; i += 1) {
		const c = edit_buf[i];
		if (c != '\n': u8 && row >= edit_top && row < edit_top + text_rows()) {
			screen[(row - edit_top) * cols + col] = COLOR | c: u16;
			serial_move(row - edit_top, col);
			serial_putc(c);
		};
		col += 1;
		if (c == '\n': u8 || col == cols) {
			row += 1;
			col = 0;
		};
	};

	for (let i = 0z; i < cols; i += 1) {
		screen[text_rows() * cols + i] = BAR | 0x20;
	};
	serial_move(text_rows(), 0);

	let at = text_rows() * cols;
	at = bar_put(at, " sp  ^S save  ^Q quit  ");
	for (let i = from; i < to && i < from + 30; i += 1) {
		screen[at] = BAR | line[i]: u16;
		serial_putc(line[i]);
		at += 1;
	};
	at = bar_put(at, "  ");
	bar_put(at, status);

	cursor = (cur_row - edit_top) * cols + cur_col;
	serial_move(cur_row - edit_top, cur_col);
};

fn bar_put(at: size, s: str) size = {
	if (len(s) == 0) {
		return at;
	};
	let screen = screen_cells();
	const b = str_bytes(s);
	let n = at;
	for (let i = 0z; i < len(s) && n < cols * rows; i += 1) {
		screen[n] = BAR | b[i]: u16;
		serial_putc(b[i]);
		n += 1;
	};
	return n;
};

fn edit_insert(c: u8) void = {
	if (edit_len >= DATA_MAX) {
		return;
	};
	for (let i = edit_len; i > edit_pos; i -= 1) {
		edit_buf[i] = edit_buf[i - 1];
	};
	edit_buf[edit_pos] = c;
	edit_len += 1;
	edit_pos += 1;
};

fn edit_erase() void = {
	for (let i = edit_pos; i + 1 < edit_len; i += 1) {
		edit_buf[i] = edit_buf[i + 1];
	};
	edit_len -= 1;
};

fn can_edit(from: size, to: size) bool = {
	const node = resolve(from, to);
	if (node != NONE) {
		return kinds[node] == FILE;
	};
	let name = from;
	for (let i = from; i < to; i += 1) {
		if (line[i] == '[': u8) {
			name = i + 1;
		};
	};
	const n = to - name;
	const dir = resolve(from, name);
	return n > 0 && n <= NAME_MAX && dir != NONE && kinds[dir] == DIR
		&& !(n == 1 && line[name] == '^': u8);
};

// The editor has one buffer, so only one process may use it at a time.
let editor_owner: size = MAX_PROCS;

fn editor_release(who: size) void = {
	if (editor_owner == who) {
		editor_owner = MAX_PROCS;
	};
};

fn editor(from: size, to: size) void = {
	if (editor_owner != MAX_PROCS) {
		print("sp is already open in another window\n");
		return;
	};
	if (from == to || !can_edit(from, to)) {
		if (from != to && procs[current].denied) {
			complain("permission denied\n");
		} else {
			print("usage: sp FILE\n");
		};
		return;
	};

	editor_owner = current;
	edit_len = 0;
	edit_pos = 0;
	edit_top = 0;
	const node = resolve(from, to);
	if (node != NONE) {
		edit_len = content_lens[node];
		for (let i = 0z; i < edit_len; i += 1) {
			edit_buf[i] = file_byte(node, i);
		};
	};

	let changed = false;
	let quitting = false;
	let status: str = "";
	for (true) {
		draw(from, to, status);
		const c = getc();
		status = "";
		if (c == CTRL_Q) {
			if (!changed || quitting) {
				break;
			};
			quitting = true;
			status = "unsaved! ^Q again to quit";
			continue;
		};
		quitting = false;

		if (c == CTRL_S) {
			const file = fs_make(from, to, FILE);
			if (file == NONE) {
				status = "save failed";
				continue;
			};
			if (!file_write(file, &edit_buf: *opaque: *[*]u8, edit_len)) {
				status = "out of memory";
				continue;
			};
			theme_load();
			changed = false;
			status = "saved";
			if (!disk_save()) {
				status = "kept in RAM only";
			};
		} else if (c == KEY_LEFT) {
			if (edit_pos > 0) {
				edit_pos -= 1;
			};
		} else if (c == KEY_RIGHT) {
			if (edit_pos < edit_len) {
				edit_pos += 1;
			};
		} else if (c == KEY_UP) {
			if (row_of(edit_pos) > 0) {
				move_row(row_of(edit_pos) - 1);
			};
		} else if (c == KEY_DOWN) {
			move_row(row_of(edit_pos) + 1);
		} else if (c == 0x08) {
			if (edit_pos > 0) {
				edit_pos -= 1;
				edit_erase();
				changed = true;
			};
		} else if (c == '\n': u8 || (c >= 0x20 && c < 0x7F)) {
			if (edit_len < DATA_MAX) {
				edit_insert(c);
				changed = true;
			} else {
				status = "file is full";
			};
		} else if (c == '\t': u8) {
			edit_insert(' ': u8);
			edit_insert(' ': u8);
			changed = true;
		};
	};

	editor_release(current);
	console_clear();
	serial_str("\x1b[2J\x1b[H");
};
