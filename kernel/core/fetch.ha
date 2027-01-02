@symbol("cpu_brand") fn cpu_brand(addr: u64) void;

def INFO_COL: size = 25;

const art: [14]str = [
	"     -.",
	" _  |  \\",
	"/  \\|   `-._",
	"\\    \\      '-.",
	" \\      .-. .-.`-.",
	"  \\     ._. ._.  /",
	"   \\           .'",
	"    |          \\",
	"    |           |",
	"    |           |",
	"    |           |",
	" ___|           |",
	"(   )      | |  |",
	"(___)------|-|-/",
];

fn print_cstr(addr: u64) void = {
	let p = addr: uintptr: *[*]u8;
	for (let i = 0z; p[i] != 0 && i < 48; i += 1) {
		putc(p[i]);
	};
};

fn print_cpu() void = {
	let brand: [49]u8 = [0...];
	cpu_brand((&brand: *opaque: uintptr): u64);
	let i = 0z;
	for (i < 48 && brand[i] == ' ': u8) {
		i += 1;
	};
	if (brand[i] == 0) {
		print("not reported");
		return;
	};
	for (i < 48 && brand[i] != 0) {
		putc(brand[i]);
		i += 1;
	};
};

fn nodes_used() u64 = {
	let n = 0u64;
	for (let i = 0z; i < MAX_NODES; i += 1) {
		if (kinds[i] != FREE) {
			n += 1;
		};
	};
	return n;
};

// Settings from [cfg[fetch[conf.
def CONF_MAX: size = 1024;
def MODULES_MAX: size = 32;

const color_names: [16]str = [
	"black", "blue", "green", "cyan", "red", "purple", "peach", "gray",
	"darkgray", "sky", "mint", "aqua", "rose", "pink", "yellow", "white",
];

// A module's position here is its number in info().
const module_names: [13]str = [
	"title", "line", "os", "boot", "uptime", "cpu", "ram", "kernel",
	"nodes", "disk", "screen", "break", "colors",
];

let conf: [CONF_MAX]u8 = [0...];
let main_ink: u16 = 0x0E00;
let eye_ink: u16 = 0x0F00;
let show_logo: bool = true;
let modules_shown: [MODULES_MAX]size = [0...];
let module_total: size = 0;
let conf_bad: bool = false;

fn conf_is(from: size, to: size, word: str) bool = {
	if (to - from != len(word)) {
		return false;
	};
	const w = str_bytes(word);
	for (let i = 0z; i < len(word); i += 1) {
		if (conf[from + i] != w[i]) {
			return false;
		};
	};
	return true;
};

fn add_module(id: size) void = {
	if (module_total < MODULES_MAX) {
		modules_shown[module_total] = id;
		module_total += 1;
	};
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
		for (let i = 0z; i < len(module_names); i += 1) {
			if (!conf_is(from, to, module_names[i])) {
				continue;
			};
			if (i == 12) { // colors takes two rows
				add_module(12);
				add_module(13);
			} else {
				add_module(i);
			};
			return;
		};
	} else if (conf_is(from, eq, "logo")) {
		show_logo = !conf_is(eq + 1, to, "off");
		return;
	} else {
		for (let i = 0z; i < len(color_names); i += 1) {
			if (!conf_is(eq + 1, to, color_names[i])) {
				continue;
			};
			if (conf_is(from, eq, "color")) {
				main_ink = (i: u16) << 8;
				return;
			} else if (conf_is(from, eq, "eyes")) {
				eye_ink = (i: u16) << 8;
				return;
			};
		};
	};
	conf_bad = true;
};

fn load_conf() void = {
	main_ink = 0x0E00;
	eye_ink = 0x0F00;
	show_logo = true;
	module_total = 0;
	conf_bad = false;

	let node = find_str(ROOT, "cfg");
	if (node != NONE) {
		node = find_str(node, "fetch");
	};
	if (node != NONE) {
		node = find_str(node, "conf");
	};
	if (node == NONE || kinds[node] != FILE) {
		// no config: show everything
		for (let i = 0z; i < 14; i += 1) {
			add_module(i);
		};
		return;
	};

	let n = content_lens[node];
	if (n > CONF_MAX) {
		n = CONF_MAX;
	};
	let start = 0z;
	for (let i = 0z; i < n; i += 1) {
		conf[i] = file_byte(node, i);
	};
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

fn label(s: str) void = {
	ink = main_ink;
	print(s);
	ink = COLOR;
};

// The logo is yellow, apart from the eyes.
fn print_art(row: size) void = {
	const data = str_bytes(art[row]);
	for (let col = 0z; col < len(art[row]); col += 1) {
		if ((row == 4 || row == 5) && col >= 8 && col <= 14) {
			ink = eye_ink;
		} else {
			ink = main_ink;
		};
		putc(data[col]);
	};
	ink = COLOR;
};

// Eight swatches: spaces with a coloured background.
fn color_blocks(first: u16) void = {
	for (let n = first; n < first + 8; n += 1) {
		ink = n << 12;
		print("   ");
	};
	ink = COLOR;
	serial_str("\x1b[0m"); // don't let the background bleed
	serial_ink = COLOR;
};

fn info(row: size) void = {
	switch (row) {
	case 0 =>
		print_user();
		print("::");
		print_host();
	case 1 => print("-----------");
	case 2 =>
		label("os      ");
		print("pyonOS x86_64");
	case 3 =>
		label("boot    ");
		if (boot_name == 0) {
			print("not reported");
		} else {
			print_cstr(boot_name);
		};
	case 4 =>
		const secs = ticks_read() / 100;
		label("uptime  ");
		print_dec(secs / 60);
		print("m ");
		print_dec(secs % 60);
		print("s");
	case 5 =>
		label("cpu     ");
		print_cpu();
	case 6 =>
		label("ram     ");
		print_dec(usable_bytes / 1024 / 1024);
		print(" MiB usable");
	case 7 =>
		label("kernel  ");
		print_dec((kernel_end_addr() - 0x100000) / 1024);
		print(" KiB in memory");
	case 8 =>
		label("nodes   ");
		print_dec(nodes_used());
		print(" / ");
		print_dec(MAX_NODES: u64);
		print(" used");
	case 9 =>
		label("disk    ");
		if (disk_ok) {
			print("saving (PFS)");
		} else {
			print("RAM only");
		};
	case 10 =>
		if (fb_addr != 0) {
			label("screen  ");
			print_dec(fb_width);
			print("x");
			print_dec(fb_height);
		};
	case 12 => color_blocks(0);
	case 13 => color_blocks(8);
	case => void;
	};
};

fn fetch() void = {
	load_conf();
	let height = module_total;
	if (show_logo && height < len(art)) {
		height = len(art);
	};
	for (let row = 0z; row < height; row += 1) {
		if (show_logo) {
			let width = 0z;
			if (row < len(art)) {
				print_art(row);
				width = len(art[row]);
			};
			for (let i = width; i < INFO_COL; i += 1) {
				print(" ");
			};
		};
		if (row < module_total) {
			info(modules_shown[row]);
		};
		print("\n");
	};
	if (conf_bad) {
		complain("fetch: some config lines were not understood\n");
	};
};
