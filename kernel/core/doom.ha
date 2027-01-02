// The kernel's side of Doom: a program too big for the filesystem. It and its
// WAD arrive as boot modules and are mapped with 2 MiB pages, much like
// Garuda's buffers. Only one copy can run: on the full screen, or in a Garuda
// window, where each frame is kept here until Garuda collects it.

def SYS_BIG_OPEN: u64 = 45;
def SYS_BIG_BLIT: u64 = 46;
def SYS_BIG_SCANCODE: u64 = 47;
def SYS_BIG_WINDOW: u64 = 48; // Garuda: which window, which frame
def SYS_BIG_FRAME: u64 = 49;  // Garuda: copy the latest frame
def RELEASE_ALL: u64 = 257;   // scancode reply: the window lost focus
def BIG_KEYS: size = 64;

def BIG_BASE: u64 = 0x41000000;
def BIG_PAGES: u64 = 16;              // 32 MiB: image, heap, stack, WAD
def BIG_END: u64 = 0x43000000;
def BIG_WAD: u64 = 0x42800000;        // the last 8 MiB
def BIG_IMAGE_MAX: u64 = 0x400000;
def FRAME_W: size = 640;
def FRAME_H: size = 400;

let big_phys: u64 = 0;
let big_owner: size = 0; // 0: nobody
let big_tty: size = 0;   // its window, or 0 for the full screen
let big_frames: u64 = 0;
let big_focus_seen: bool = false;
let big_keys: [BIG_KEYS]u8 = [0...];
let big_head: size = 0;
let big_count: size = 0;

// The frame Garuda collects sits after the program's memory, unmapped in it.
fn big_frame() u64 = big_phys + BIG_PAGES * LARGE;

fn big_focused() bool =
	big_owner != 0 && wm_active && big_tty != 0 && wm_focus == big_tty;

// On the full screen, or in the focused window, Ctrl+C is just keys.
fn big_takes_ctrl_c() bool =
	big_owner != 0 && (big_tty == 0 || big_focused());

fn big_push(code: u8) void = {
	if (big_count == BIG_KEYS) {
		return;
	};
	big_keys[(big_head + big_count) % BIG_KEYS] = code;
	big_count += 1;
};

// Sets memory aside at boot, while it is still in one piece.
fn big_reserve() void = {
	const start = (next_page + LARGE - 1) / LARGE * LARGE;
	const length = (BIG_PAGES + 1) * LARGE;
	if (start + length <= page_limit) {
		big_phys = start;
		next_page = start + length;
	};
};

// The multiboot tag of the module with this name, or 0.
fn find_module(want: str) u64 = {
	const bytes = str_bytes(want);
	for (let i = 0z; i < module_count; i += 1) {
		const name = (modules[i] + 16): uintptr: *[*]u8;
		let k = 0z;
		for (k < len(want) && name[k] == bytes[k]) {
			k += 1;
		};
		if (k == len(want) && name[k] == 0) {
			return modules[i];
		};
	};
	return 0;
};

// load_programs leaves these out of the filesystem.
fn big_module(tag: u64) bool =
	tag == find_module("doom.big") || tag == find_module("doom.wad");

fn big_range(addr: u64, length: u64) bool =
	big_owner != 0 && big_owner == current && addr >= BIG_BASE
		&& addr <= BIG_END && length <= BIG_END - addr;

fn copy_module(tag: u64, to: u64) u64 = {
	const start = read32(tag + 8): u64;
	const length = read32(tag + 12): u64 - start;
	const from = start: uintptr: *[*]u8;
	let out = to: uintptr: *[*]u8;
	for (let i = 0z; i < length: size; i += 1) {
		out[i] = from[i];
	};
	return length;
};

fn module_length(tag: u64) u64 = (read32(tag + 12) - read32(tag + 8)): u64;

fn screen_blank() void = {
	for (let y = 0u64; y < fb_height; y += 1) {
		let out = pixel_row(y);
		for (let x = 0z; x < fb_width: size; x += 1) {
			out[x] = palette[0];
		};
	};
};

// Maps the program and its WAD into the caller. info gets the WAD's address
// and length. Returns the program's entry point.
fn big_open(info_addr: u64) u64 = {
	const node = find_str(bin, "doom");
	if (procs[current].node != node || !shipped(node)) {
		return FAILED;
	};
	const image = find_module("doom.big");
	const wad = find_module("doom.wad");
	if (image == 0 || wad == 0) {
		print("doom was built without doom1.wad\n");
		return FAILED;
	};
	if (big_phys == 0 || module_length(image) > BIG_IMAGE_MAX
			|| module_length(wad) > BIG_END - BIG_WAD) {
		print("not enough memory for doom\n");
		return FAILED;
	};
	if (big_owner != 0) {
		print("doom is already running\n");
		return FAILED;
	};
	// a window's process under Garuda, or the full screen without it
	const tty = procs[current].tty;
	if (fb_addr == 0 || wm_active != (tty != 0) || procs[current].quiet
			|| !user_writable(info_addr, 16)) {
		print("run doom in the foreground\n");
		return FAILED;
	};

	// zero everything: the program's .bss relies on it
	for (let at = 0u64; at < BIG_PAGES * LARGE; at += 8) {
		write64(big_phys + at, 0);
	};
	copy_module(image, big_phys);
	const wad_length = copy_module(wad, big_phys + (BIG_WAD - BIG_BASE));

	const pdpt = read64(procs[current].space) / PAGE * PAGE;
	const pd = read64(pdpt + 8) / PAGE * PAGE;
	const first = (BIG_BASE - USER_BASE) / LARGE;
	for (let i = 0u64; i < BIG_PAGES; i += 1) {
		// present, writable, user, 2 MiB; only the image may execute
		let flags = 0x87u64;
		if (i >= BIG_IMAGE_MAX / LARGE) {
			flags |= NO_EXEC;
		};
		write64(pd + (first + i) * 8, big_phys + i * LARGE | flags);
	};
	write_cr3(read_cr3());

	let info = info_addr: uintptr: *[*]u64;
	info[0] = BIG_WAD;
	info[1] = wad_length;

	big_owner = current;
	big_tty = tty;
	big_frames = 0;
	big_focus_seen = false;
	big_head = 0;
	big_count = 0;
	if (tty == 0) {
		for (kbd_read() < 256) void; // forget the Enter that started us
		screen_blank();
	};
	return BIG_BASE;
};

// Shows a 640x400 frame. In a window it is only stored. On the full screen it
// is scaled by a whole number and centred.
fn big_blit(addr: u64) u64 = {
	if (!big_range(addr, (FRAME_W * FRAME_H * 4): u64)) {
		return FAILED;
	};
	if (big_tty != 0) {
		const from = addr: uintptr: *[*]u32;
		let to = big_frame(): uintptr: *[*]u32;
		for (let i = 0z; i < FRAME_W * FRAME_H; i += 1) {
			to[i] = from[i];
		};
		big_frames += 1;
		return 0;
	};
	let scale = fb_width: size / FRAME_W;
	if (scale > fb_height: size / FRAME_H) {
		scale = fb_height: size / FRAME_H;
	};
	if (scale == 0) {
		return FAILED;
	};
	const left = (fb_width: size - FRAME_W * scale) / 2;
	const top = (fb_height: size - FRAME_H * scale) / 2;
	const frame = addr: uintptr: *[*]u32;
	for (let y = 0z; y < FRAME_H * scale; y += 1) {
		let out = pixel_row((top + y): u64);
		const row = y / scale * FRAME_W;
		for (let x = 0z; x < FRAME_W; x += 1) {
			const pixel = frame[row + x];
			for (let k = 0z; k < scale; k += 1) {
				out[left + x * scale + k] = pixel;
			};
		};
	};
	return 0;
};

// Called as any process exits, so a crash in Doom gives the screen back.
fn big_release(who: size) void = {
	if (big_owner == 0 || big_owner != who) {
		return;
	};
	big_owner = 0;
	shift = false;
	ctrl = false;
	extended = false;
	if (big_tty != 0) {
		return; // Garuda redraws the window
	};
	screen_blank();
	for (let i = 0z; i < MAX_COLS * MAX_ROWS; i += 1) {
		shown[i] = 0xFFFF;
	};
};

// Raw scancodes, releases included; 256 when there are none.
fn big_scancode() u64 = {
	if (big_tty == 0) {
		return kbd_read(): u64;
	};
	if (!big_focused()) {
		big_count = 0;
		if (big_focus_seen) {
			big_focus_seen = false;
			return RELEASE_ALL;
		};
		return 256;
	};
	big_focus_seen = true;
	if (big_count == 0) {
		return 256;
	};
	const code = big_keys[big_head];
	big_head = (big_head + 1) % BIG_KEYS;
	big_count -= 1;
	return code: u64;
};

// For Garuda: copies the latest frame into its memory.
fn big_collect(addr: u64) u64 = {
	const bytes = (FRAME_W * FRAME_H * 4): u64;
	if (big_owner == 0 || big_tty == 0 || !gui_writable(addr, bytes)) {
		return FAILED;
	};
	const from = big_frame(): uintptr: *[*]u32;
	let to = addr: uintptr: *[*]u32;
	for (let i = 0z; i < FRAME_W * FRAME_H; i += 1) {
		to[i] = from[i];
	};
	return 0;
};

fn big_syscall(number: u64, a: u64) u64 = {
	if (number == SYS_BIG_OPEN) {
		return big_open(a);
	};
	if (number == SYS_BIG_WINDOW || number == SYS_BIG_FRAME) {
		if (!wm_active || wm_owner != current) {
			return FAILED;
		};
		if (number == SYS_BIG_FRAME) {
			return big_collect(a);
		};
		if (big_owner == 0) {
			return 0;
		};
		return big_tty: u64 | big_frames << 8;
	};
	if (big_owner != current) {
		return FAILED;
	};
	if (number == SYS_BIG_BLIT) {
		return big_blit(a);
	};
	if (number == SYS_BIG_SCANCODE) {
		return big_scancode();
	};
	return FAILED;
};
