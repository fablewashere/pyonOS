def PAGE: u64 = 4096;
def MAPPED: u64 = 0x40000000;

let next_page: u64 = 0;
let page_limit: u64 = 0;
let free_head: u64 = 0;
let free_count: u64 = 0;
let usable_bytes: u64 = 0;
let boot_name: u64 = 0;
let modules: [32]u64 = [0...];
let module_count: size = 0;

fn read32(addr: u64) u32 = *(addr: uintptr: *u32);
fn read64(addr: u64) u64 = *(addr: uintptr: *u64);

fn round_up(addr: u64) u64 = (addr + PAGE - 1) / PAGE * PAGE;

fn add_region(base: u64, length: u64, floor: u64) void = {
	usable_bytes += length;

	let start = base;
	if (start < floor) {
		start = floor;
	};
	start = round_up(start);

	let end = base + length;
	if (end > MAPPED) {
		end = MAPPED;
	};
	end = end / PAGE * PAGE;

	if (end > start && end - start > page_limit - next_page) {
		next_page = start;
		page_limit = end;
	};
};

fn mem_init(mbinfo: u64) void = {
	const info_end = mbinfo + read32(mbinfo): u64;
	let floor = kernel_end_addr();
	if (info_end > floor) {
		floor = info_end;
	};

	let scan = mbinfo + 8;
	for (scan < info_end && read32(scan) != 0) {
		if (read32(scan) == 3 && module_count < len(modules)) {
			modules[module_count] = scan;
			module_count += 1;
			if (read32(scan + 12): u64 > floor) {
				floor = read32(scan + 12): u64;
			};
		};
		scan += (read32(scan + 4): u64 + 7) / 8 * 8;
	};

	let tag = mbinfo + 8;
	for (tag < info_end) {
		const kind = read32(tag);
		const length = read32(tag + 4): u64;
		if (kind == 0) {
			break;
		};
		if (kind == 2) {
			boot_name = tag + 8;
		};
		if (kind == 8) {
			fb_tag = tag;
		};
		if (kind == 6) {
			const step = read32(tag + 8): u64;
			for (let e = tag + 16; e < tag + length; e += step) {
				if (read32(e + 16) == 1) {
					add_region(read64(e), read64(e + 8), floor);
				};
			};
		};
		tag += (length + 7) / 8 * 8;
	};
};

fn page_get() u64 = {
	if (free_head != 0) {
		const page = free_head;
		free_head = read64(page);
		free_count -= 1;
		return page;
	};
	if (next_page >= page_limit) {
		return 0;
	};
	const page = next_page;
	next_page += PAGE;
	return page;
};

fn page_put(page: u64) void = {
	*(page: uintptr: *u64) = free_head;
	free_head = page;
	free_count += 1;
};

fn pages_free() u64 = (page_limit - next_page) / PAGE + free_count;
