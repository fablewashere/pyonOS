@symbol("read_cr3") fn read_cr3() u64;
@symbol("write_cr3") fn write_cr3(table: u64) void;

def USER_BASE: u64 = 0x40000000;
def IMAGE_END: u64 = 0x40010000;
def USER_END: u64 = 0x40100000;
def STACK_PAGES: u64 = 4;
def PRESENT: u64 = 1;
def USER_RO: u64 = 5;
def USER_RW: u64 = 7;
def NO_EXEC: u64 = 0x8000000000000000;

fn write64(addr: u64, value: u64) void = {
	*(addr: uintptr: *u64) = value;
};

fn space_page() u64 = {
	if (procs[current].owned_count >= OWNED_MAX) {
		return 0;
	};
	const page = page_get();
	if (page == 0) {
		return 0;
	};
	for (let i = 0u64; i < PAGE; i += 8) {
		write64(page + i, 0);
	};
	procs[current].owned[procs[current].owned_count] = page;
	procs[current].owned_count += 1;
	return page;
};

// Frees every page of the current process.
fn space_free() void = {
	for (procs[current].owned_count > 0) {
		procs[current].owned_count -= 1;
		page_put(procs[current].owned[procs[current].owned_count]);
	};
};

fn map_page(addr: u64, flags: u64) u64 = {
	const page = space_page();
	if (page != 0) {
		write64(procs[current].page_table + (addr - USER_BASE) / PAGE * 8, page | flags);
	};
	return page;
};

fn space_build(node: size) u64 = {
	const length = content_lens[node]: u64;
	const image = pages[node * FILE_BLOCKS];
	if (length < 24 || image == 0) {
		return 0;
	};
	const writable = read64(image + 8);
	const end = read64(image + 16);
	if (writable < USER_BASE || writable > end || end > IMAGE_END
			|| length > end - USER_BASE) {
		return 0;
	};

	const pml4 = space_page();
	const pdpt = space_page();
	const pd = space_page();
	procs[current].page_table = space_page();
	if (pml4 == 0 || pdpt == 0 || pd == 0 || procs[current].page_table == 0) {
		return 0;
	};

	const kernel_pdpt = read64(read_cr3()) / PAGE * PAGE;
	for (let i = 0u64; i < 4; i += 1) {
		write64(pdpt + i * 8, read64(kernel_pdpt + i * 8));
	};
	write64(pml4, pdpt | USER_RW);
	write64(pdpt + 8, pd | USER_RW);
	write64(pd, procs[current].page_table | USER_RW);

	for (let addr = USER_BASE; addr < end; addr += PAGE) {
		let flags = USER_RO;
		if (addr >= writable) {
			flags = USER_RW | NO_EXEC;
		};
		const page = map_page(addr, flags);
		if (page == 0) {
			return 0;
		};
		const index = ((addr - USER_BASE) / PAGE): size;
		if (index < FILE_BLOCKS && pages[node * FILE_BLOCKS + index] != 0) {
			const source = pages[node * FILE_BLOCKS + index];
			for (let at = 0u64; at < PAGE; at += 8) {
				write64(page + at, read64(source + at));
			};
		};
	};

	for (let i = 1u64; i <= STACK_PAGES; i += 1) {
		if (map_page(USER_END - i * PAGE, USER_RW | NO_EXEC) == 0) {
			return 0;
		};
	};
	return pml4;
};

fn user_writable(addr: u64, length: u64) bool = {
	if (big_range(addr, length)) {
		return true;
	};
	if (!user_readable(addr, length)) {
		return false;
	};
	for (let page = addr / PAGE * PAGE; page < addr + length; page += PAGE) {
		if (read64(procs[current].page_table + (page - USER_BASE) / PAGE * 8) & 2 == 0) {
			return false;
		};
	};
	return true;
};

fn user_readable(addr: u64, length: u64) bool = {
	if (big_range(addr, length)) {
		return true;
	};
	if (addr < USER_BASE || addr > USER_END || length > USER_END - addr) {
		return false;
	};
	for (let page = addr / PAGE * PAGE; page < addr + length; page += PAGE) {
		if (read64(procs[current].page_table + (page - USER_BASE) / PAGE * 8) & PRESENT == 0) {
			return false;
		};
	};
	return true;
};
