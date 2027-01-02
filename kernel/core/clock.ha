// The battery-backed clock in the CMOS. QEMU keeps it in UTC.
fn cmos(reg: u8) u8 = {
	outb(0x70, reg);
	return inb(0x71);
};

// year, month, day, hour, minute, second as stored
fn read_clock(into: *[*]u8) void = {
	const regs: [6]u8 = [0x09, 0x08, 0x07, 0x04, 0x02, 0x00];
	for (let i = 0; i < 100000 && cmos(0x0A) & 0x80 != 0; i += 1) void;
	for (let i = 0z; i < len(regs); i += 1) {
		into[i] = cmos(regs[i]);
	};
};

fn copy_time(addr: u64, capacity: u64) u64 = {
	if (capacity < 19 || !user_writable(addr, 19)) {
		return FAILED;
	};

	// read until two passes agree, so a tick in between cannot mix them
	let v: [6]u8 = [0...];
	let again: [6]u8 = [0...];
	for (let tries = 0; tries < 5; tries += 1) {
		read_clock(&v: *opaque: *[*]u8);
		read_clock(&again: *opaque: *[*]u8);
		let same = true;
		for (let i = 0z; i < 6; i += 1) {
			if (v[i] != again[i]) {
				same = false;
			};
		};
		if (same) {
			break;
		};
	};

	const mode = cmos(0x0B);
	const pm = v[3] & 0x80 != 0;
	v[3] = v[3] & 0x7F;
	if (mode & 0x04 == 0) { // stored as BCD
		for (let i = 0z; i < 6; i += 1) {
			v[i] = (v[i] >> 4) * 10 + (v[i] & 0x0F);
		};
	};
	if (mode & 0x02 == 0) { // 12 hour clock
		v[3] = v[3] % 12;
		if (pm) {
			v[3] += 12;
		};
	};

	// "2000-00-00 00:00:00" with the digits filled in
	let text: [19]u8 = ['2', '0', '0', '0', '-', '0', '0', '-', '0', '0',
		' ', '0', '0', ':', '0', '0', ':', '0', '0'];
	const places: [6]size = [2, 5, 8, 11, 14, 17];
	for (let i = 0z; i < 6; i += 1) {
		text[places[i]] = '0': u8 + v[i] / 10 % 10;
		text[places[i] + 1] = '0': u8 + v[i] % 10;
	};
	let to = addr: uintptr: *[*]u8;
	for (let i = 0z; i < 19; i += 1) {
		to[i] = text[i];
	};
	return 19;
};
