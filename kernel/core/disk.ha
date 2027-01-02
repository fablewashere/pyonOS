@symbol("ata_read_data") fn ata_read_data(addr: u64) void;
@symbol("ata_write_data") fn ata_write_data(addr: u64) void;

def VERSION: u8 = 4;
def SLOT0: u32 = 1024;
def SLOT_STEP: u32 = 64;
def META_SECTORS: u32 = 53;
def FIRST_BLOCK: u32 = 1152;
def DISK_BLOCKS: size = 880;
def OLD_NODES: size = 64;
def OLD_SMALL: size = 72;
def OLD_LARGE: size = 1024;
def SCAN: u32 = 2048;
def FNV_START: u32 = 2166136261;

let committed: [MAX_NODES * FILE_BLOCKS]u32 = [0...];
let in_use: [DISK_BLOCKS + 1]bool = [false...];
let legacy: [OLD_NODES * OLD_LARGE]u8 = [0...];

let sector: [512]u8 = [0...];
let disk_ok: bool = false;
let io_failed: bool = false;
let migrated: bool = false;
let next_lba: u32 = 0;
let checksum: u32 = 0;
let generation: u32 = 0;
let current_slot: u32 = 1;

fn ata_wait(data: bool) bool = {
	for (let i = 0; i < 1000000; i += 1) {
		const status = inb(0x1F7);
		if (status == 0 || status == 0xFF) {
			return false;
		};
		if (status & 0x80 != 0) {
			continue;
		};
		if (status & 0x21 != 0) {
			return false;
		};
		if (!data || status & 0x08 != 0) {
			return true;
		};
	};
	return false;
};

fn ata_start(lba: u32, command: u8) void = {
	outb(0x3F6, 0x02);
	outb(0x1F6, 0xE0 | ((lba >> 24) & 0x0F): u8);
	for (let i = 0; i < 4; i += 1) {
		inb(0x3F6);
	};
	outb(0x1F2, 1);
	outb(0x1F3, (lba & 0xFF): u8);
	outb(0x1F4, ((lba >> 8) & 0xFF): u8);
	outb(0x1F5, ((lba >> 16) & 0xFF): u8);
	outb(0x1F7, command);
	for (let i = 0; i < 4; i += 1) {
		inb(0x3F6);
	};
};

fn sector_addr() u64 = (&sector: *opaque: uintptr): u64;

fn read_sector(lba: u32) bool = {
	ata_start(lba, 0x20);
	if (!ata_wait(true)) {
		return false;
	};
	ata_read_data(sector_addr());
	return true;
};

fn write_sector(lba: u32) bool = {
	ata_start(lba, 0x30);
	if (!ata_wait(true)) {
		return false;
	};
	ata_write_data(sector_addr());
	if (!ata_wait(false)) {
		return false;
	};
	return ata_wait(false);
};

fn ata_flush() bool = {
	outb(0x1F7, 0xE7);
	return ata_wait(false);
};

fn sum_sector() void = {
	for (let i = 0z; i < 512; i += 1) {
		checksum = (checksum ^ sector[i]: u32) * 16777619;
	};
};

fn put32(at: size, v: u32) void = {
	for (let i = 0z; i < 4; i += 1) {
		sector[at + i] = ((v >> (i: u32 * 8)) & 0xFF): u8;
	};
};

fn get32(at: size) u32 = {
	let v = 0u32;
	for (let i = 0z; i < 4; i += 1) {
		v |= sector[at + i]: u32 << (i: u32 * 8);
	};
	return v;
};

fn transfer(table: *[*]u8, length: size, writing: bool) bool = {
	for (let done_bytes = 0z; done_bytes < length; done_bytes += 512) {
		if (writing) {
			for (let i = 0z; i < 512; i += 1) {
				sector[i] = 0;
				if (done_bytes + i < length) {
					sector[i] = table[done_bytes + i];
				};
			};
			sum_sector();
			if (!write_sector(next_lba)) {
				return false;
			};
		} else {
			if (!read_sector(next_lba)) {
				return false;
			};
			for (let i = 0z; i < 512 && done_bytes + i < length; i += 1) {
				table[done_bytes + i] = sector[i];
			};
		};
		next_lba += 1;
	};
	return true;
};

fn has_magic() bool = sector[0] == 'P': u8 && sector[1] == 'Y': u8
	&& sector[2] == 'O': u8 && sector[3] == 'N': u8;

fn set_header() void = {
	for (let i = 0z; i < 512; i += 1) {
		sector[i] = 0;
	};
	sector[0] = 'P': u8;
	sector[1] = 'Y': u8;
	sector[2] = 'O': u8;
	sector[3] = 'N': u8;
	sector[4] = VERSION;
};

fn slot_check(base: u32, version: u8, sectors: u32) u32 = {
	if (!read_sector(base)) {
		io_failed = true;
		return 0;
	};
	if (!has_magic() || sector[4] != version) {
		return 0;
	};
	const found = get32(5);
	const expected = get32(9);
	checksum = FNV_START;
	for (let i = 1u32; i <= sectors; i += 1) {
		if (!read_sector(base + i)) {
			io_failed = true;
			return 0;
		};
		sum_sector();
	};
	if (checksum != expected) {
		return 0;
	};
	return found;
};

fn disk_blank() bool = {
	for (let lba = 0u32; lba < SCAN; lba += 1) {
		if (!read_sector(lba)) {
			return false;
		};
		for (let i = 0z; i < 512; i += 1) {
			if (sector[i] != 0) {
				return false;
			};
		};
	};
	return true;
};

fn transfer_meta(first: u32, writing: bool) bool = {
	next_lba = first;
	checksum = FNV_START;
	return transfer(&kinds: *opaque: *[*]u8, MAX_NODES, writing)
		&& transfer(&parents: *opaque: *[*]u8, MAX_NODES * 8, writing)
		&& transfer(&names: *opaque: *[*]u8, MAX_NODES * NAME_MAX, writing)
		&& transfer(&name_lens: *opaque: *[*]u8, MAX_NODES * 8, writing)
		&& transfer(&content_lens: *opaque: *[*]u8, MAX_NODES * 8, writing)
		&& transfer(&blocks: *opaque: *[*]u8,
			MAX_NODES * FILE_BLOCKS * 4, writing);
};

fn block_sector(block: u32) u32 = FIRST_BLOCK + (block - 1) * 8;

fn block_io(page: u64, block: u32, writing: bool) bool = {
	let data_bytes = page: uintptr: *[*]u8;
	for (let s = 0u32; s < 8; s += 1) {
		const base = s: size * 512;
		if (writing) {
			for (let i = 0z; i < 512; i += 1) {
				sector[i] = data_bytes[base + i];
			};
			if (!write_sector(block_sector(block) + s)) {
				return false;
			};
		} else {
			if (!read_sector(block_sector(block) + s)) {
				return false;
			};
			for (let i = 0z; i < 512; i += 1) {
				data_bytes[base + i] = sector[i];
			};
		};
	};
	return true;
};

fn has_data(n: size) bool = kinds[n] == FILE || kinds[n] == PROGRAM;

fn wipe_tables() void = {
	for (let n = 1z; n < MAX_NODES; n += 1) {
		file_free(n);
		kinds[n] = FREE;
	};
};

fn load_data() bool = {
	for (let n = 0z; n < MAX_NODES; n += 1) {
		for (let i = 0z; i < FILE_BLOCKS; i += 1) {
			const at = n * FILE_BLOCKS + i;
			const block = blocks[at];
			committed[at] = block;
			if (block == 0 || !has_data(n)) {
				continue;
			};
			const page = page_get();
			if (page == 0 || block: size > DISK_BLOCKS
					|| !block_io(page, block, false)) {
				return false;
			};
			pages[at] = page;
		};
	};
	return true;
};

fn load_pfs() void = {
	const a = slot_check(SLOT0, VERSION, META_SECTORS);
	const b = slot_check(SLOT0 + SLOT_STEP, VERSION, META_SECTORS);
	if (io_failed) {
		print("disk read failed: files will not be saved\n");
		return;
	};
	if (a == 0 && b == 0) {
		print("no intact save found, starting fresh\n");
		disk_ok = true;
		return;
	};
	current_slot = 0;
	generation = a;
	if (b > a) {
		current_slot = 1;
		generation = b;
	};
	if (transfer_meta(SLOT0 + current_slot * SLOT_STEP + 1, false)
			&& load_data()) {
		disk_ok = true;
	} else {
		wipe_tables();
		print("disk read failed: files will not be saved\n");
	};
};

fn read_old(first: u32, data_max: size) bool = {
	next_lba = first;
	return transfer(&kinds: *opaque: *[*]u8, OLD_NODES, false)
		&& transfer(&parents: *opaque: *[*]u8, OLD_NODES * 8, false)
		&& transfer(&names: *opaque: *[*]u8, OLD_NODES * NAME_MAX, false)
		&& transfer(&name_lens: *opaque: *[*]u8, OLD_NODES * 8, false)
		&& transfer(&legacy: *opaque: *[*]u8, OLD_NODES * data_max, false)
		&& transfer(&content_lens: *opaque: *[*]u8, OLD_NODES * 8, false);
};

fn convert_old(data_max: size) bool = {
	for (let n = 0z; n < OLD_NODES; n += 1) {
		if (kinds[n] != FILE) {
			continue;
		};
		const source = (&legacy[0]: uintptr
			+ (n * data_max): uintptr): *[*]u8;
		if (content_lens[n] > data_max
				|| !file_write(n, source, content_lens[n])) {
			return false;
		};
	};
	return true;
};

fn load_old(version: u8) void = {
	let first = 1u32;
	let data_max = OLD_SMALL;
	if (version > 1) {
		let base = 32u32;
		let step = 32u32;
		let sectors = 15u32;
		if (version == 3) {
			base = 128;
			step = 256;
			sectors = 134;
			data_max = OLD_LARGE;
		};
		const a = slot_check(base, version, sectors);
		const b = slot_check(base + step, version, sectors);
		if (io_failed || (a == 0 && b == 0)) {
			print("old files unreadable, leaving the disk untouched\n");
			return;
		};
		first = base + 1;
		if (b > a) {
			first += step;
		};
	};
	if (read_old(first, data_max) && convert_old(data_max)) {
		disk_ok = true;
		migrated = true;
	} else {
		wipe_tables();
		print("old files unreadable, leaving the disk untouched\n");
	};
};

fn disk_load() void = {
	if (!read_sector(0)) {
		print("no disk found: files will not be saved\n");
		return;
	};

	if (has_magic() && sector[4] >= 1 && sector[4] < VERSION) {
		load_old(sector[4]);
	} else if (has_magic() && sector[4] == VERSION) {
		load_pfs();
	} else if (!has_magic() && disk_blank()) {
		set_header();
		disk_ok = write_sector(0) && ata_flush();
	} else {
		print("unknown disk, leaving it untouched\n");
	};
};

fn save_data() bool = {
	for (let i = 0z; i <= DISK_BLOCKS; i += 1) {
		in_use[i] = false;
	};
	for (let i = 0z; i < MAX_NODES * FILE_BLOCKS; i += 1) {
		in_use[blocks[i]: size] = true;
		in_use[committed[i]: size] = true;
	};

	let next = 1z;
	for (let n = 0z; n < MAX_NODES; n += 1) {
		if (!has_data(n)) {
			continue;
		};
		for (let i = 0z; i < FILE_BLOCKS; i += 1) {
			const at = n * FILE_BLOCKS + i;
			if (pages[at] == 0 || blocks[at] != 0) {
				continue;
			};
			for (next <= DISK_BLOCKS && in_use[next]) {
				next += 1;
			};
			if (next > DISK_BLOCKS) {
				print("disk full\n");
				return false;
			};
			if (!block_io(pages[at], next: u32, true)) {
				print("disk write failed\n");
				return false;
			};
			blocks[at] = next: u32;
			in_use[next] = true;
		};
	};
	return ata_flush();
};

fn disk_save() bool = {
	if (!disk_ok || !save_data()) {
		return false;
	};
	const slot = 1 - current_slot;
	const base = SLOT0 + slot * SLOT_STEP;
	if (!transfer_meta(base + 1, true) || !ata_flush()) {
		print("disk write failed\n");
		return false;
	};

	set_header();
	put32(5, generation + 1);
	put32(9, checksum);
	if (!write_sector(base) || !ata_flush()) {
		print("disk write failed\n");
		return false;
	};
	current_slot = slot;
	generation += 1;
	for (let i = 0z; i < MAX_NODES * FILE_BLOCKS; i += 1) {
		committed[i] = blocks[i];
	};

	if (migrated) {
		set_header();
		if (write_sector(0) && ata_flush()) {
			migrated = false;
		};
	};
	return true;
};
