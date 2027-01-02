def LINE: size = 160;
def KEEP: size = 16;

let buf: [LINE]u8 = [0...];
let used: size = 0;
let pos: size = 0;
let shown_len: size = 0;
let shown_pos: size = 0;

let past: [KEEP * LINE]u8 = [0...];
let past_lens: [KEEP]size = [0...];
let past_count: size = 0;
let store_buf: [KEEP * (LINE + 1)]u8 = [0...];
let io: [512]u8 = [0...];

fn data_of(s: str) *[*]u8 = {
	const view = &s: *string_repr;
	return (view.data as *[*]const u8): *opaque: *[*]u8;
};

fn part(at_index: size) *[*]u8 =
	(&buf[0]: uintptr + at_index: uintptr): *[*]u8;

fn word_is(start: size, end: size, word: str) bool = {
	if (end - start != len(word)) {
		return false;
	};
	const w = data_of(word);
	for (let i = 0z; i < len(word); i += 1) {
		if (buf[start + i] != w[i]) {
			return false;
		};
	};
	return true;
};

fn skip(from: size) size = {
	let i = from;
	for (i < used && buf[i] == ' ': u8) {
		i += 1;
	};
	return i;
};

fn word_end(from: size) size = {
	let i = from;
	for (i < used && buf[i] != ' ': u8) {
		i += 1;
	};
	return i;
};

fn back(n: size) void = {
	for (let i = 0z; i < n; i += 1) {
		print_char(0x08);
	};
};

fn redraw() void = {
	back(shown_pos);
	for (let i = 0z; i < used; i += 1) {
		print_char(buf[i]);
	};
	let end = used;
	for (end < shown_len) {
		print_char(' ': u8);
		end += 1;
	};
	back(end - pos);
	shown_len = used;
	shown_pos = pos;
};

fn put_key(c: u8) void = {
	if (used >= LINE - 2) {
		return;
	};
	for (let i = used; i > pos; i -= 1) {
		buf[i] = buf[i - 1];
	};
	buf[pos] = c;
	used += 1;
	pos += 1;
};

fn drop_key() void = {
	if (pos == 0) {
		return;
	};
	for (let i = pos; i < used; i += 1) {
		buf[i - 1] = buf[i];
	};
	used -= 1;
	pos -= 1;
};

fn recall(index: size) void = {
	used = 0;
	if (index < past_count) {
		used = past_lens[index];
		for (let i = 0z; i < used; i += 1) {
			buf[i] = past[index * LINE + i];
		};
	};
	pos = used;
};

fn remember() void = {
	if (used == 0) {
		return;
	};
	if (past_count > 0 && past_lens[past_count - 1] == used) {
		let same = true;
		for (let i = 0z; i < used; i += 1) {
			if (past[(past_count - 1) * LINE + i] != buf[i]) {
				same = false;
			};
		};
		if (same) {
			return;
		};
	};
	if (past_count == KEEP) {
		for (let i = 1z; i < KEEP; i += 1) {
			past_lens[i - 1] = past_lens[i];
			for (let k = 0z; k < LINE; k += 1) {
				past[(i - 1) * LINE + k] = past[i * LINE + k];
			};
		};
		past_count -= 1;
	};
	for (let i = 0z; i < used; i += 1) {
		past[past_count * LINE + i] = buf[i];
	};
	past_lens[past_count] = used;
	past_count += 1;
};

fn save_history() void = {
	let n = 0z;
	for (let i = 0z; i < past_count; i += 1) {
		for (let k = 0z; k < past_lens[i]; k += 1) {
			store_buf[n] = past[i * LINE + k];
			n += 1;
		};
		store_buf[n] = '\n': u8;
		n += 1;
	};
	const name = "~[history";
	write_file(data_of(name), len(name),
		&store_buf: *opaque: *[*]u8, n);
};

fn load_history() void = {
	const name = "~[history";
	const got = read_file(data_of(name), len(name), 0,
		&store_buf: *opaque: *[*]u8, len(store_buf));
	if (got == FAILED) {
		return;
	};
	for (let i = 0z; i < got: size; i += 1) {
		if (store_buf[i] == '\n': u8) {
			remember();
			used = 0;
		} else if (used < LINE - 2) {
			buf[used] = store_buf[i];
			used += 1;
		};
	};
	used = 0;
};

def WHITE: u64 = 15;
def CYAN: u64 = 11;
def YELLOW: u64 = 14;
def RED: u64 = 12;

fn color(n: u64) void = {
	sys_call(28, n, 0, 0, 0, 0);
};

fn fail(s: str) void = {
	color(RED);
	print(s);
	color(0); // the default colour
};

fn print_where() void = {
	const got = sys_call(16, at(&io: *opaque: *[*]u8), len(io): u64,
		0, 0, 0);
	if (got != FAILED) {
		sys_print(&io: *opaque: *[*]const u8, got: size);
	};
};

// Settings from [cfg[psh[conf, re-read before each prompt.
const color_names: [16]str = [
	"black", "blue", "green", "cyan", "red", "purple", "peach", "gray",
	"darkgray", "sky", "mint", "aqua", "rose", "pink", "yellow", "white",
];

let conf: [1024]u8 = [0...];
let prompt_color: u64 = 14;
let prompt_name: [24]u8 = [0...];
let prompt_name_len: size = 0;
let prompt_symbol: [24]u8 = [0...];
let prompt_symbol_len: size = 0;
let prompt_path: bool = true;

// "alias NAME=VALUE" and "start=COMMAND" lines, kept as places in conf.
def ALIASES: size = 16;
def STARTS: size = 8;

let alias_from: [ALIASES]size = [0...];
let alias_eq: [ALIASES]size = [0...];
let alias_to: [ALIASES]size = [0...];
let alias_count: size = 0;
let start_from: [STARTS]size = [0...];
let start_to: [STARTS]size = [0...];
let start_count: size = 0;

fn conf_is(from: size, to: size, word: str) bool = {
	if (to - from != len(word)) {
		return false;
	};
	const w = data_of(word);
	for (let i = 0z; i < len(word); i += 1) {
		if (conf[from + i] != w[i]) {
			return false;
		};
	};
	return true;
};

fn conf_copy(from: size, to: size, into: *[*]u8) size = {
	let n = to - from;
	if (n > 24) {
		n = 24;
	};
	for (let i = 0z; i < n; i += 1) {
		into[i] = conf[from + i];
	};
	return n;
};

fn conf_line(from: size, to: size) void = {
	if (from == to || conf[from] == '#': u8) {
		return;
	};
	let eq = from;
	for (eq < to && conf[eq] != '=': u8) {
		eq += 1;
	};
	if (eq == to) {
		return;
	};
	if (eq - from > 6 && conf_is(from, from + 6, "alias ")) {
		if (alias_count < ALIASES) {
			alias_from[alias_count] = from + 6;
			alias_eq[alias_count] = eq;
			alias_to[alias_count] = to;
			alias_count += 1;
		};
	} else if (conf_is(from, eq, "start")) {
		if (start_count < STARTS) {
			start_from[start_count] = eq + 1;
			start_to[start_count] = to;
			start_count += 1;
		};
	} else if (conf_is(from, eq, "name")) {
		prompt_name_len = conf_copy(eq + 1, to,
			&prompt_name: *opaque: *[*]u8);
	} else if (conf_is(from, eq, "symbol")) {
		prompt_symbol_len = conf_copy(eq + 1, to,
			&prompt_symbol: *opaque: *[*]u8);
	} else if (conf_is(from, eq, "path")) {
		prompt_path = !conf_is(eq + 1, to, "off");
	} else if (conf_is(from, eq, "color")) {
		for (let i = 0z; i < len(color_names); i += 1) {
			if (conf_is(eq + 1, to, color_names[i])) {
				prompt_color = i: u64;
			};
		};
	};
};

fn set_word(word: str, into: *[*]u8) size = {
	const w = data_of(word);
	for (let i = 0z; i < len(word); i += 1) {
		into[i] = w[i];
	};
	return len(word);
};

fn load_conf() void = {
	prompt_color = YELLOW;
	prompt_name_len = set_word("psh", &prompt_name: *opaque: *[*]u8);
	prompt_symbol_len = set_word(">", &prompt_symbol: *opaque: *[*]u8);
	prompt_path = true;
	alias_count = 0;
	start_count = 0;

	const path = "[cfg[psh[conf";
	const got = read_file(data_of(path), len(path), 0,
		&conf: *opaque: *[*]u8, len(conf));
	if (got == FAILED) {
		return;
	};
	const n = got: size;
	let start = 0z;
	for (let i = 0z; i <= n; i += 1) {
		if (i < n && conf[i] != '\n': u8) {
			continue;
		};
		let end = i;
		for (end > start && (conf[end - 1] == ' ': u8
				|| conf[end - 1] == '\r': u8)) {
			end -= 1;
		};
		conf_line(start, end);
		start = i + 1;
	};
};

// says "permission denied" if that is why the last path failed
fn fail_path(s: str) void = {
	if (sys_call(31, 0, 0, 0, 0, 0) == 1) {
		fail("permission denied\n");
	} else {
		fail(s);
	};
};

let user_buf: [16]u8 = [0...];
let host_buf: [32]u8 = [0...];

fn print_user_name() void = {
	const n = sys_call(30, at(&user_buf: *opaque: *[*]u8), 16, 0, 0, 0);
	if (n != FAILED) {
		sys_print(&user_buf: *opaque: *[*]const u8, n: size);
	};
};

fn print_host_name() void = {
	const path = "[sys[hostname";
	const got = read_file(data_of(path), len(path), 0,
		&host_buf: *opaque: *[*]u8, len(host_buf));
	let n = 0z;
	if (got != FAILED) {
		for (n < got: size && host_buf[n] > 0x20 && host_buf[n] < 0x7F) {
			n += 1;
		};
	};
	if (n == 0) {
		print("pyonOS");
	} else {
		sys_print(&host_buf: *opaque: *[*]const u8, n);
	};
};

// the configured name, with %u and %h filled in
fn print_identity() void = {
	let i = 0z;
	for (i < prompt_name_len) {
		if (prompt_name[i] == '%': u8 && i + 1 < prompt_name_len) {
			if (prompt_name[i + 1] == 'u': u8) {
				print_user_name();
				i += 2;
				continue;
			};
			if (prompt_name[i + 1] == 'h': u8) {
				print_host_name();
				i += 2;
				continue;
			};
		};
		print_char(prompt_name[i]);
		i += 1;
	};
};

fn print_prompt() void = {
	color(prompt_color);
	if (prompt_name_len > 0) {
		print_identity();
		print(" ");
	};
	if (prompt_path) {
		print_where();
	};
	if (prompt_symbol_len > 0) {
		sys_print(&prompt_symbol: *opaque: *[*]const u8,
			prompt_symbol_len);
	};
	print(" ");
	color(0); // the default colour
};

let stem: [16]u8 = [0...];   // what has been typed of the name
let stem_len: size = 0;
let common: [16]u8 = [0...]; // what all the matches share
let common_len: size = 0;
let found_count: size = 0;
let found_dir: bool = false;
let listing: bool = false;

fn consider(name: *[*]u8, n: size, is_dir: bool) void = {
	if (n < stem_len) {
		return;
	};
	for (let i = 0z; i < stem_len; i += 1) {
		if (name[i] != stem[i]) {
			return;
		};
	};
	if (listing) {
		sys_print(name: *opaque: *[*]const u8, n);
		print("  ");
		return;
	};
	if (found_count == 0) {
		for (let i = 0z; i < n; i += 1) {
			common[i] = name[i];
		};
		common_len = n;
		found_dir = is_dir;
	} else {
		let k = 0z;
		for (k < common_len && k < n && common[k] == name[k]) {
			k += 1;
		};
		common_len = k;
	};
	found_count += 1;
};

fn search(dir: *[*]u8, dir_len: size, command_word: bool) void = {
	let name: [16]u8 = [0...];
	for (let i = 0u64; true; i += 1) {
		const found = list_entry(dir, dir_len, i,
			&name: *opaque: *[*]u8);
		if (found == FAILED) {
			break;
		};
		consider(&name: *opaque: *[*]u8, (found & 0xFF): size,
			(found >> 8) & 0xFF == IS_DIR);
	};
	if (command_word) {
		// these exist only in psh
		consider(data_of("jobs"), 4, false);
		consider(data_of("kill"), 4, false);
		consider(data_of("exit"), 4, false);
		consider(data_of("follow"), 6, false);
	};
};

fn complete() void = {
	let start = pos;
	for (start > 0 && buf[start - 1] != ' ': u8 && buf[start - 1] != '|': u8
			&& buf[start - 1] != '>': u8) {
		start -= 1;
	};
	let split = start; // just past the last '['
	for (let i = start; i < pos; i += 1) {
		if (buf[i] == '[': u8) {
			split = i + 1;
		};
	};

	// a command is the first word, or follows '|' or "run"
	let before = start;
	for (before > 0 && buf[before - 1] == ' ': u8) {
		before -= 1;
	};
	const after_run = before >= 3 && word_is(before - 3, before, "run");
	const command_word = split == start
		&& (before == 0 || buf[before - 1] == '|': u8 || after_run);

	stem_len = pos - split;
	if (stem_len > len(stem)) {
		return;
	};
	for (let i = 0z; i < stem_len; i += 1) {
		stem[i] = buf[split + i];
	};

	let dir = part(start);
	let dir_len = split - start;
	const bin_path = "[bin";
	if (command_word) {
		dir = data_of(bin_path);
		dir_len = len(bin_path);
	};

	found_count = 0;
	common_len = 0;
	listing = false;
	search(dir, dir_len, command_word);
	if (found_count == 0) {
		return;
	};

	if (common_len > stem_len || found_count == 1) {
		for (let i = stem_len; i < common_len; i += 1) {
			put_key(common[i]);
		};
		if (found_count == 1) {
			if (found_dir) {
				put_key('[': u8);
			} else {
				put_key(' ': u8);
			};
		};
		return;
	};

	// several choices: show them, then the line again
	print("\n");
	listing = true;
	search(dir, dir_len, command_word);
	print("\n");
	print_prompt();
	shown_len = 0;
	shown_pos = 0;
};

fn read_input() void = {
	used = 0;
	pos = 0;
	shown_len = 0;
	shown_pos = 0;
	let index = past_count;
	for (true) {
		const c = read_key();
		if (c == '\n': u8) {
			pos = used;
			redraw();
			print("\n");
			return;
		} else if (c == 0x03) {
			print("^C\n");
			used = 0;
			return;
		} else if (c == '\t': u8) {
			complete();
		} else if (c == 0x08) {
			drop_key();
		} else if (c == 0x01) {
			pos = 0;
		} else if (c == 0x05) {
			pos = used;
		} else if (c == 0x15) {
			used = 0;
			pos = 0;
		} else if (c == 0x0C) {
			sys_clear();
			print_prompt();
			shown_len = 0;
			shown_pos = 0;
		} else if (c == KEY_LEFT) {
			if (pos > 0) {
				pos -= 1;
			};
		} else if (c == KEY_RIGHT) {
			if (pos < used) {
				pos += 1;
			};
		} else if (c == KEY_UP) {
			if (index > 0) {
				index -= 1;
				recall(index);
			};
		} else if (c == KEY_DOWN) {
			if (index < past_count) {
				index += 1;
				recall(index);
			};
		} else if (c >= 0x20 && c < 0x7F) {
			put_key(c);
		};
		redraw();
	};
};

// Directories first, one entry per line.
fn index_dir(path: *[*]u8, n: size) void = {
	let name: [16]u8 = [0...];
	if (list_entry(path, n, 0, &name: *opaque: *[*]u8) == FAILED) {
		if (sys_call(31, 0, 0, 0, 0, 0) == 1) {
			fail("permission denied\n");
		};
		return; // empty, or not a directory
	};
	for (let pass = 0; pass < 2; pass += 1) {
		for (let i = 0u64; true; i += 1) {
			const found = list_entry(path, n, i,
				&name: *opaque: *[*]u8);
			if (found == FAILED) {
				break;
			};
			const kind = (found >> 8) & 0xFF;
			if ((kind == IS_DIR) != (pass == 0)) {
				continue;
			};
			let width = (found & 0xFF): size;
			if (kind == IS_DIR) {
				color(CYAN);
				print("[");
				width += 1;
			};
			sys_print(&name: *opaque: *[*]const u8,
				(found & 0xFF): size);
			color(0); // the default colour
			for (width < 20) {
				print(" ");
				width += 1;
			};
			if (kind == IS_DIR) {
				print_num(found >> 16);
				print(" items");
			} else if (kind == 3) {
				print("command");
			} else if (kind == 4) {
				print("program");
			} else {
				print_num(found >> 16);
				print(" bytes");
			};
			print("\n");
		};
	};
};

fn view_file(path: *[*]u8, n: size) void = {
	let start = 0u64;
	for (true) {
		const got = read_file(path, n, start, &io: *opaque: *[*]u8,
			len(io));
		if (got == FAILED) {
			fail_path("cannot view that\n");
			break;
		};
		if (got == 0) {
			break;
		};
		sys_print(&io: *opaque: *[*]const u8, got: size);
		start += got;
	};
	print("\n");
};

// Where the text before `end` stops once trailing spaces are dropped.
fn trimmed(end: size) size = {
	let i = end;
	for (i > 0 && buf[i - 1] == ' ': u8) {
		i -= 1;
	};
	return i;
};

// Handles "NAME ARGS &" and "run NAME ARGS &".
fn start_job(a: size, b: size, c: size, d: size) void = {
	const end = trimmed(trimmed(used) - 1); // without the '&'
	let name = a;
	let name_end = b;
	if (word_is(a, b, "run")) {
		name = c;
		name_end = d;
	};
	if (name_end > end) {
		name_end = end;
	};
	if (name >= name_end) {
		fail("usage: NAME [ARGS] &\n");
		return;
	};
	let start = skip(name_end);
	if (start > end) {
		start = end;
	};
	const id = sys_call(14, at(part(name)), (name_end - name): u64,
		at(part(start)), (end - start): u64, 1);
	if (id == FAILED) {
		fail("could not start that\n");
		return;
	};
	print("[");
	print_num(id);
	print("]\n");
};

def STAGES: size = 6;

fn find(c: u8, from: size, to: size) size = {
	let i = from;
	for (i < to && buf[i] != c) {
		i += 1;
	};
	return i;
};

fn is_builtin(from: size) bool = {
	const a = skip(from);
	const b = word_end(a);
	return word_is(a, b, "say") || word_is(a, b, "view")
		|| word_is(a, b, "index");
};

fn set_io(input: u64, output: u64) void = {
	sys_call(21, input, output, 0, 0, 0);
};

// Creates the program in buf[from..used], held until the whole line is ready.
fn start_stage(from: size) u64 = {
	let a = skip(from);
	let b = word_end(a);
	if (word_is(a, b, "run")) {
		a = skip(b);
		b = word_end(a);
	};
	if (a >= b) {
		return FAILED;
	};
	const c = skip(b);
	return sys_call(24, at(part(a)), (b - a): u64, at(part(c)),
		(used - c): u64, 0);
};

// Handles "A | B | C > FILE".
fn run_pipeline() void = {
	const total = used;
	let end = find('>': u8, 0, total);
	let file = 0u64;
	if (end < total) {
		const name = skip(end + 1);
		const stop = word_end(name);
		if (name == stop || skip(stop) != total) {
			fail("usage: COMMAND > FILE\n");
			return;
		};
		file = sys_call(26, at(part(name)), (stop - name): u64, 0, 0, 0);
		if (file == FAILED) {
			fail("could not write that file\n");
			return;
		};
	};

	let starts: [STAGES]size = [0...];
	let ends: [STAGES]size = [0...];
	let n = 0z;
	let from = 0z;
	for (true) {
		const bar = find('|': u8, from, end);
		if (n == STAGES) {
			fail("too many stages\n");
			return;
		};
		starts[n] = from;
		ends[n] = bar;
		n += 1;
		if (bar == end) {
			break;
		};
		from = bar + 1;
	};

	let links: [STAGES]u64 = [0...];
	for (let i = 0z; i + 1 < n; i += 1) {
		links[i] = sys_call(20, 0, 0, 0, 0, 0);
	};

	const builtin = is_builtin(starts[0]);
	let ids: [STAGES]u64 = [0...];
	let first_program = 0z;
	if (builtin) {
		first_program = 1;
	};
	for (let i = first_program; i < n; i += 1) {
		let input = 0u64;
		if (i > 0) {
			input = links[i - 1];
		};
		let output = file;
		if (i + 1 < n) {
			output = links[i];
		};
		set_io(input, output);
		used = ends[i];
		ids[i] = start_stage(starts[i]);
		used = total;
	};

	let output = 0u64;
	if (builtin) {
		output = file;
		if (n > 1) {
			output = links[0];
		};
	};
	set_io(0, output);
	for (let i = 0z; i + 1 < n; i += 1) {
		sys_call(25, links[i], 0, 0, 0, 0);
	};
	sys_call(22, 0, 0, 0, 0, 0);

	if (builtin) {
		used = ends[0];
		for (used > starts[0] && buf[used - 1] == ' ': u8) {
			used -= 1;
		};
		// run_simple reads from the start of the line, and this is stage 0
		run_simple();
		used = total;
		set_io(0, 0);
	};

	let stopped = false;
	let failed = false;
	for (let i = first_program; i < n; i += 1) {
		if (ids[i] == FAILED) {
			failed = true;
		} else if (sys_call(23, ids[i], 0, 0, 0, 0) == 130) {
			stopped = true;
		};
	};
	if (failed) {
		fail("could not start every stage of that pipeline\n");
	};
	if (stopped) {
		print("\nstopped with Ctrl+C\n");
	};
};

fn run_line() bool = {
	if (find('|': u8, 0, used) == used && find('>': u8, 0, used) == used) {
		return run_simple();
	};
	if (trimmed(used) > 0 && buf[trimmed(used) - 1] == '&': u8) {
		fail("pipes cannot run in the background yet\n");
		return true;
	};
	run_pipeline();
	return true;
};

def SCRIPT_MAX: size = 2048;
let script: [SCRIPT_MAX]u8 = [0...];
let following: bool = false;

// Runs each line of a file. Returns false if the script said exit.
fn follow(path: *[*]u8, n: size, optional: bool) bool = {
	if (following) {
		fail("a script cannot follow another\n");
		return true;
	};
	const got = read_file(path, n, 0, &script: *opaque: *[*]u8, SCRIPT_MAX);
	if (got == FAILED) {
		if (!optional) {
			fail_path("no such script\n");
		};
		return true;
	};

	following = true;
	let keep = true;
	let start = 0z;
	const length = got: size;
	for (let i = 0z; keep && i <= length; i += 1) {
		if (i < length && script[i] != '\n': u8) {
			continue;
		};
		if (i - start > LINE - 2) {
			fail("a line in the script is too long\n");
			break;
		};
		used = 0;
		for (let k = start; k < i; k += 1) {
			if (script[k] != '\r': u8) {
				buf[used] = script[k];
				used += 1;
			};
		};
		start = i + 1;
		const a = skip(0);
		if (a == used || buf[a] == '#': u8
				|| word_is(a, word_end(a), "psh")) {
			continue;
		};
		keep = enter_line();
	};
	following = false;
	return keep;
};

fn run_simple() bool = {
	const a = skip(0);
	const b = word_end(a);
	if (a == b) {
		return true;
	};
	const c = skip(b);
	const d = word_end(c);
	const rest = skip(d);

	// "login" means switch user: leave, and the login screen comes back
	if (word_is(a, b, "exit") || word_is(a, b, "login")) {
		return false;
	} else if (word_is(a, b, "follow")) {
		if (c == d) {
			fail("usage: follow FILE\n");
		} else {
			return follow(part(c), d - c, false);
		};
	} else if (word_is(a, b, "say")) {
		for (let i = c; i < used; i += 1) {
			print_char(buf[i]);
		};
		print("\n");
	} else if (word_is(a, b, "where")) {
		print_where();
		print("\n");
	} else if (word_is(a, b, "enter")) {
		if (sys_call(13, at(part(c)), (d - c): u64, 0, 0, 0) == FAILED) {
			if (read_file(part(c), d - c, 0, &io: *opaque: *[*]u8, 0)
					== FAILED) {
				fail_path("no such directory\n");
			} else {
				fail("that is a file, not a directory\n");
			};
		};
	} else if (word_is(a, b, "index")) {
		index_dir(part(c), d - c);
	} else if (word_is(a, b, "view")) {
		view_file(part(c), d - c);
	} else if (word_is(a, b, "store")) {
		if (write_file(part(c), d - c, part(rest), used - rest) == FAILED) {
			fail("could not store that\n");
		};
	} else if (word_is(a, b, "create")) {
		if (make_dir(part(c), d - c) == FAILED) {
			fail("could not create that\n");
		};
	} else if (word_is(a, b, "discard")) {
		if (c == d || remove(part(c), d - c) == FAILED) {
			fail_path("could not discard that\n");
		};
	} else if (word_is(a, b, "jobs")) {
		sys_call(18, 0, 0, 0, 0, 0);
	} else if (word_is(a, b, "kill")) {
		let id = 0u64;
		if (d - c == 1 && buf[c] >= '0': u8 && buf[c] <= '9': u8) {
			id = (buf[c] - '0': u8): u64;
		};
		if (sys_call(19, id, 0, 0, 0, 0) == FAILED) {
			fail("usage: kill N (see jobs)\n");
		};
	} else if (trimmed(used) > 0 && buf[trimmed(used) - 1] == '&': u8) {
		start_job(a, b, c, d);
	} else {
		const status = spawn(part(a), b - a, part(c), used - c);
		if (status == FAILED) {
			sys_call(17, at(part(a)), (used - a): u64, 0, 0, 0);
		} else if (status == 130) {
			print("\nstopped with Ctrl+C\n");
		} else if (status != 0) {
			print("program ended with code ");
			print_num(status);
			print("\n");
		};
	};
	return true;
};

// The alias for the word in buf[from..to], or ALIASES if there is none.
fn find_alias(from: size, to: size) size = {
	for (let i = 0z; i < alias_count; i += 1) {
		if (alias_eq[i] - alias_from[i] != to - from) {
			continue;
		};
		let same = true;
		for (let k = 0z; k < to - from; k += 1) {
			if (buf[from + k] != conf[alias_from[i] + k]) {
				same = false;
				break;
			};
		};
		if (same) {
			return i;
		};
	};
	return ALIASES;
};

// Replaces aliases used as commands: the first word, and the first after '|'.
// An alias is not expanded again. False if the result is too long.
fn expand() bool = {
	let out: [LINE]u8 = [0...];
	let n = 0z;
	let i = 0z;
	let command = true;
	for (i < used) {
		if (command && buf[i] != ' ': u8) {
			command = false;
			let end = i;
			for (end < used && buf[end] != ' ': u8
					&& buf[end] != '|': u8 && buf[end] != '>': u8
					&& buf[end] != '&': u8) {
				end += 1;
			};
			const found = find_alias(i, end);
			if (found < ALIASES) {
				for (let k = alias_eq[found] + 1;
						k < alias_to[found]; k += 1) {
					if (n >= LINE - 2) {
						return false;
					};
					out[n] = conf[k];
					n += 1;
				};
				i = end;
				continue;
			};
		};
		if (n >= LINE - 2) {
			return false;
		};
		out[n] = buf[i];
		n += 1;
		if (buf[i] == '|': u8) {
			command = true;
		};
		i += 1;
	};
	for (let k = 0z; k < n; k += 1) {
		buf[k] = out[k];
	};
	used = n;
	return true;
};

// Expands and runs the line in buf. False means leave the shell.
fn enter_line() bool = {
	if (!expand()) {
		fail("that alias makes the line too long\n");
		return true;
	};
	return run_line();
};

fn run_startup() bool = {
	load_conf();
	for (let i = 0z; i < start_count; i += 1) {
		used = 0;
		for (let k = start_from[i]; k < start_to[i] && used < LINE - 2;
				k += 1) {
			buf[used] = conf[k];
			used += 1;
		};
		// psh starting psh would never stop
		const a = skip(0);
		if (word_is(a, word_end(a), "psh")) {
			continue;
		};
		if (!enter_line()) {
			return false;
		};
	};
	return true;
};

export fn user_main() void = {
	sys_call(15, 0, 0, 0, 0, 0);
	load_history();
	if (!run_startup()) {
		return;
	};
	// then the user's own startup script, if there is one
	if (!follow(data_of("~[startup"), len("~[startup"), true)) {
		return;
	};
	for (true) {
		load_conf();
		print_prompt();
		read_input();
		if (used > 0) {
			remember();
			save_history();
		};
		if (!enter_line()) {
			break;
		};
	};
};
