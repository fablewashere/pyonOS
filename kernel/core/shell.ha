def CMD_GUIDE: u8 = 1;
def CMD_WIPE: u8 = 2;
def CMD_SAY: u8 = 3;
def CMD_ELAPSED: u8 = 4;
def CMD_MEMORY: u8 = 5;
def CMD_RESTART: u8 = 6;
def CMD_INDEX: u8 = 7;
def CMD_VIEW: u8 = 8;
def CMD_STORE: u8 = 9;
def CMD_DISCARD: u8 = 10;
def CMD_CREATE: u8 = 11;
def CMD_ENTER: u8 = 12;
def CMD_WHERE: u8 = 13;
def CMD_PROBE: u8 = 14;
def CMD_SP: u8 = 15;
def CMD_FETCH: u8 = 16;
def CMD_FONT: u8 = 17;
def CMD_RUN: u8 = 18;
def CMD_COPY: u8 = 19;
def CMD_MOVE: u8 = 20;

let line: [160]u8 = [0...];
let line_len: size = 0;
let bin: size = 0;

fn command(name: str, text: str, id: u8) void = {
	add_builtin(bin, COMMAND, name, text, id);
};

def PSH_CONF: str = "# psh prompt. Edit with: sp [cfg[psh[conf\n"
	"# colors: black blue green cyan red purple peach gray\n"
	"#         darkgray sky mint aqua rose pink yellow white\n"
	"color=yellow\n"
	"# name can use %u (user) and %h (hostname)\n"
	"name=%u::%h\n"
	"symbol=>\n"
	"path=on\n"
	"# commands to run when psh starts:\n"
	"# start=fetch\n"
	"# short names for commands:\n"
	"# alias ls=index\n";

def FETCH_CONF: str = "# fetch. Edit with: sp [cfg[fetch[conf\n"
	"# colors: black blue green cyan red purple peach gray\n"
	"#         darkgray sky mint aqua rose pink yellow white\n"
	"color=yellow\n"
	"eyes=white\n"
	"logo=on\n"
	"# modules, shown in this order:\n"
	"title\nline\nos\nboot\nuptime\ncpu\nram\nkernel\n"
	"nodes\ndisk\nscreen\nbreak\ncolors\n";

def TTY_CONF: str = "# colours, as name=rrggbb. Edit with: sp [cfg[tty[conf\n"
	"black=000000\n"
	"blue=a7c7e7\n"
	"green=b5eab5\n"
	"cyan=b2e2e2\n"
	"red=f4a6a6\n"
	"purple=d7b9e8\n"
	"peach=e8c4a0\n"
	"gray=d9d6de\n"
	"darkgray=9e99aa\n"
	"sky=bdd7ff\n"
	"mint=c1f7c1\n"
	"aqua=c4f5f5\n"
	"rose=ffb3ba\n"
	"pink=ffc6f0\n"
	"yellow=fdfdb0\n"
	"white=faf5ff\n";

// Creates a config file, leaving an existing one alone.
fn default_conf(cfg: size, app: str, text: str) void = {
	if (cfg == NONE) {
		return;
	};
	const dir = add_builtin(cfg, DIR, app, "", 0);
	if (dir != NONE && find_str(dir, "conf") == NONE) {
		add_builtin(dir, FILE, "conf", text, 0);
	};
};

fn shell_init() void = {
	kinds[ROOT] = DIR;

	for (let i = 1z; i < MAX_NODES; i += 1) {
		if (kinds[i] == COMMAND
				|| (kinds[i] == PROGRAM && content_lens[i] == 0)) {
			file_free(i);
			kinds[i] = FREE;
		};
	};
	bin = add_builtin(ROOT, DIR, "bin", "", 0);

	command("guide", "list commands", CMD_GUIDE);
	command("wipe", "clear the screen", CMD_WIPE);
	command("say", "TEXT: print text", CMD_SAY);
	command("elapsed", "time since start", CMD_ELAPSED);
	command("memory", "memory usage", CMD_MEMORY);
	command("restart", "restart the machine", CMD_RESTART);
	command("index", "[PATH]: list a directory", CMD_INDEX);
	command("view", "PATH: show a file", CMD_VIEW);
	command("store", "PATH TEXT: save a file", CMD_STORE);
	command("discard", "PATH: delete a file or empty directory", CMD_DISCARD);
	command("copy", "FROM TO: copy a file", CMD_COPY);
	command("move", "FROM TO: move or rename", CMD_MOVE);
	command("create", "PATH: make a directory", CMD_CREATE);
	command("enter", "PATH: change directory", CMD_ENTER);
	command("where", "show the current directory", CMD_WHERE);
	command("sp", "FILE: edit a text file", CMD_SP);
	command("fetch", "system info", CMD_FETCH);
	command("font", "1-4|double|half: text size", CMD_FONT);
	command("run", "NAME: run a program", CMD_RUN);
	command("probe", "divide|page|alloc|stack|bounds|leak: test the kernel", CMD_PROBE);

	const cfg = add_builtin(ROOT, DIR, "cfg", "", 0);
	default_conf(cfg, "psh", PSH_CONF);
	default_conf(cfg, "fetch", FETCH_CONF);
	default_conf(cfg, "tty", TTY_CONF);

	const people = add_builtin(ROOT, DIR, "people", "", 0);
	if (migrated && people != NONE) {
		const old = find_str(people, "fable");
		if (old != NONE && kinds[old] == DIR
				&& find_str(people, "yuki") == NONE) {
			const n = str_bytes("yuki");
			for (let i = 0z; i < 4; i += 1) {
				names[old * NAME_MAX + i] = n[i];
			};
			name_lens[old] = 4;
		};
	};

	procs[current].cwd = ROOT;
};

// Directories the permission checks rely on.
fn users_init() void = {
	people_dir = add_builtin(ROOT, DIR, "people", "", 0);
	secrets = add_builtin(ROOT, DIR, "sec", "", 0);
	shared_dir = add_builtin(ROOT, DIR, "shared", "", 0);

	const system = add_builtin(ROOT, DIR, "sys", "", 0);
	if (system != NONE && find_str(system, "hostname") == NONE) {
		add_builtin(system, FILE, "hostname", "pyonOS", 0);
	};
};

fn read_line() void = {
	line_len = 0;
	for (true) {
		const c = getc();
		if (c == '\n': u8) {
			putc(c);
			return;
		} else if (c == 0x08) {
			if (line_len > 0) {
				line_len -= 1;
				putc(0x08);
				putc(' ': u8);
				putc(0x08);
			};
		} else if (c >= 0x20 && c < 0x7F && line_len < len(line)) {
			line[line_len] = c;
			line_len += 1;
			putc(c);
		};
	};
};

fn skip_spaces(from: size) size = {
	let i = from;
	for (i < line_len && line[i] == ' ': u8) {
		i += 1;
	};
	return i;
};

fn word_end(from: size) size = {
	let i = from;
	for (i < line_len && line[i] != ' ': u8) {
		i += 1;
	};
	return i;
};

fn text_is(from: size, to: size, word: str) bool = {
	if (to - from != len(word)) {
		return false;
	};
	const w = str_bytes(word);
	for (let i = 0z; i < len(word); i += 1) {
		if (line[from + i] != w[i]) {
			return false;
		};
	};
	return true;
};

// "guide NAME": how to use one command, with an example
fn guide_about(from: size, to: size) void = {
	const topics: [18]str = ["index", "view", "store", "discard", "copy",
		"move", "create", "enter", "sp", "font", "run", "follow",
		"jobs", "kill", "passwd", "prv", "lock", "today"];
	const examples: [18]str = [
		"index [PATH]       example: index [bin",
		"view FILE          example: view [sys[hostname",
		"store FILE TEXT    example: store todo fix the editor",
		"discard PATH       example: discard todo",
		"copy FROM TO       example: copy todo [shared[todo",
		"move FROM TO       example: move todo done",
		"create PATH        example: create projects",
		"enter PATH         example: enter ~   (or ^ to go up)",
		"sp FILE            Ctrl+S saves, Ctrl+Q quits",
		"font SIZE          example: font 2",
		"run NAME           example: run snake",
		"follow FILE        runs each line of FILE; ~[startup runs at login",
		"jobs               lists background programs",
		"kill N             stops job N, see jobs",
		"passwd             changes your password",
		"prv COMMAND        runs COMMAND as sys, admins only",
		"lock               locks the screen until you type your password",
		"today              shows the date and time",
	];
	for (let i = 0z; i < len(topics); i += 1) {
		if (text_is(from, to, topics[i])) {
			print(examples[i]);
			print("\n");
			return;
		};
	};
	const node = child(bin, from, to - from);
	if (node != NONE && kinds[node] == COMMAND) {
		print_content(node);
	} else {
		print("nothing more on that, try 'guide'\n");
	};
};

fn cmd_guide() void = {
	for (let i = 1z; i < MAX_NODES; i += 1) {
		if (kinds[i] != COMMAND) {
			continue;
		};
		ink = 0x0E00;
		print_name(i);
		ink = COLOR;
		for (let pad = name_lens[i]; pad < 10; pad += 1) {
			print(" ");
		};
		print_content(i);
	};
	print("\nA | B     send the output of A into B\n");
	print("A > FILE  save the output of A\n");
	print("A &       run a program in the background\n");
	print("after |:  sift TEXT, tally, first [N]\n");
	print("psh:      jobs, kill N, follow FILE, exit\n");
	print("\nprograms: ");
	for (let i = 1z; i < MAX_NODES; i += 1) {
		if (kinds[i] == PROGRAM && parents[i] == bin) {
			print_name(i);
			print("  ");
		};
	};
	print("\n\nguide NAME shows an example. Tab completes, Up recalls.\n");
	print("Ctrl+A/E jump, Ctrl+U erases, Ctrl+L clears, PageUp scrolls.\n");
};

fn cmd_mem() void = {
	print("usable RAM: ");
	print_dec(usable_bytes / 1024 / 1024);
	print(" MiB\nfree pages: ");
	print_dec(pages_free());
	print("\n");
};

fn recurse(depth: u64) u64 = {
	let pad: [64]u8 = [1...];
	return recurse(depth + 1) + pad[(depth % 64): size]: u64;
};

fn cmd_font(from: size, to: size) void = {
	if (from == to) {
		print("font size ");
		print_dec(scale: u64);
		print("\n");
		return;
	};

	let wanted = 0z;
	if (text_is(from, to, "double")) {
		wanted = scale * 2;
	} else if (text_is(from, to, "half")) {
		wanted = scale / 2;
	} else if (to - from == 1 && line[from] >= '0': u8
			&& line[from] <= '9': u8) {
		wanted = (line[from] - '0': u8): size;
	};

	if (wanted < 1 || wanted > MAX_SCALE) {
		print("font size must be 1 to 4\n");
		return;
	};
	set_scale(wanted);
};

fn cmd_probe(from: size, to: size) void = {
	if (text_is(from, to, "divide")) {
		trigger_divide_error();
	} else if (text_is(from, to, "page")) {
		trigger_page_fault();
	} else if (text_is(from, to, "stack")) {
		print_dec(recurse(0));
	} else if (text_is(from, to, "bounds")) {
		let small: [4]u8 = [0...];
		small[line_len + 100] = 1;
	} else if (text_is(from, to, "leak")) {
		leak_test();
	} else if (text_is(from, to, "alloc")) {
		const page = page_get();
		if (page == 0) {
			print("out of memory\n");
			return;
		};
		print("allocated and freed a page at ");
		print_hex(page);
		print("\n");
		page_put(page);
	} else {
		print("usage: probe divide|page|alloc|stack|bounds|leak\n");
	};
};

// Changes directory. Under prv, the shell that ran prv moves too: prv itself
// is about to exit. Being there gives that shell no extra rights.
fn enter_dir(node: size) void = {
	procs[current].cwd = node;
	const prv = find_str(bin, "prv");
	let id = current;
	for (id != 0 && procs[id].node == prv && !procs[id].background) {
		id = procs[id].parent;
		procs[id].cwd = node;
	};
};

fn cmd_path(id: u8, from: size, to: size) void = {
	const node = resolve(from, to);
	if (node == NONE) {
		complain_missing("no such file or directory\n");
		return;
	};

	if (id == CMD_INDEX || id == CMD_ENTER) {
		if (kinds[node] != DIR) {
			print("not a directory\n");
		} else if (id == CMD_INDEX) {
			fs_index(node);
		} else {
			enter_dir(node);
		};
	} else if (from == to) {
		print("give a path\n");
	} else if (id == CMD_DISCARD) {
		fs_discard(node);
		disk_save();
	} else if (kinds[node] == DIR) {
		print("that is a directory\n");
	} else {
		print_content(node);
	};
};

fn cmd_store(from: size, to: size) void = {
	const node = fs_make(from, to, FILE);
	if (node == NONE) {
		return;
	};
	const start = skip_spaces(to);
	const text = (&line[0]: uintptr + start: uintptr): *[*]u8;
	if (!file_write(node, text, line_len - start)) {
		print("out of memory\n");
		return;
	};
	theme_load();
	disk_save();
};

fn cmd_transfer(moving: bool, from: size, to: size) void = {
	const next = skip_spaces(to);
	const end = word_end(next);
	if (skip_spaces(end) != line_len) {
		complain("give two paths: FROM TO\n");
		return;
	};
	fs_transfer(moving, from, to, next, end);
};

fn execute() void = {
	const first = skip_spaces(0);
	const last = word_end(first);
	if (first == last) {
		return;
	};

	let node = NONE;
	let is_path = false;
	for (let i = first; i < last; i += 1) {
		if (line[i] == '[': u8) {
			is_path = true;
		};
	};
	if (is_path) {
		node = resolve(first, last);
	} else if (text_is(first, last, "help")) {
		const topic = skip_spaces(last);
		if (topic == line_len) {
			cmd_guide();
		} else {
			guide_about(topic, word_end(topic));
		};
		return;
	} else {
		node = child(bin, first, last - first);
	};
	if (node == NONE || kinds[node] != COMMAND) {
		print("unknown command, try 'guide'\n");
		return;
	};

	const from = skip_spaces(last);
	const to = word_end(from);
	const id = command_ids[node];

	switch (id) {
	case CMD_GUIDE =>
		if (from == to) {
			cmd_guide();
		} else {
			guide_about(from, to);
		};
	case CMD_WIPE =>
		console_clear();
	case CMD_SAY =>
		for (let i = from; i < line_len; i += 1) {
			putc(line[i]);
		};
		print("\n");
	case CMD_ELAPSED =>
		print_dec(ticks_read() / 100);
		print(" seconds\n");
	case CMD_MEMORY =>
		cmd_mem();
	case CMD_RESTART =>
		cpu_reboot();
	case CMD_INDEX, CMD_VIEW, CMD_DISCARD, CMD_ENTER =>
		cmd_path(id, from, to);
	case CMD_STORE =>
		cmd_store(from, to);
	case CMD_COPY, CMD_MOVE =>
		cmd_transfer(id == CMD_MOVE, from, to);
	case CMD_CREATE =>
		if (fs_make(from, to, DIR) != NONE) {
			disk_save();
		};
	case CMD_WHERE =>
		print_path(procs[current].cwd);
		print("\n");
	case CMD_SP =>
		editor(from, to);
	case CMD_FETCH =>
		fetch();
	case CMD_FONT =>
		if (wm_active) {
			print("font cannot be changed under garuda\n");
		} else {
			cmd_font(from, to);
		};
	case CMD_RUN =>
		cmd_run(from, to);
	case CMD_PROBE =>
		if (procs[current].user != 0) {
			print("permission denied\n");
		} else {
			cmd_probe(from, to);
		};
	case =>
		print("unknown command\n");
	};
};

fn shell_run() void = {
	for (true) {
		ink = 0x0E00;
		print("pyon ");
		print_path(procs[current].cwd);
		print("> ");
		ink = COLOR;
		read_line();
		execute();
	};
};
