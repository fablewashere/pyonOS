fn file_byte(node: size, at: size) u8 = {
	const page = pages[node * FILE_BLOCKS + at / BLOCK];
	return *((page + (at % BLOCK): u64): uintptr: *u8);
};

fn file_free(node: size) void = {
	for (let i = 0z; i < FILE_BLOCKS; i += 1) {
		const at = node * FILE_BLOCKS + i;
		if (pages[at] != 0) {
			page_put(pages[at]);
		};
		pages[at] = 0;
		blocks[at] = 0;
	};
	content_lens[node] = 0;
};

fn same_page(a: u64, b: u64) bool = {
	for (let i = 0u64; i < PAGE; i += 8) {
		if (read64(a + i) != read64(b + i)) {
			return false;
		};
	};
	return true;
};

fn file_write(node: size, source: *[*]u8, length: size) bool = {
	if (length > DATA_MAX) {
		return false;
	};
	let fresh: [FILE_BLOCKS]u64 = [0...];
	const count = (length + BLOCK - 1) / BLOCK;
	for (let i = 0z; i < count; i += 1) {
		const page = page_get();
		if (page == 0) {
			for (let j = 0z; j < i; j += 1) {
				page_put(fresh[j]);
			};
			return false;
		};
		let to = page: uintptr: *[*]u8;
		for (let j = 0z; j < BLOCK; j += 1) {
			to[j] = 0;
			if (i * BLOCK + j < length) {
				to[j] = source[i * BLOCK + j];
			};
		};
		fresh[i] = page;
	};

	for (let i = 0z; i < FILE_BLOCKS; i += 1) {
		const at = node * FILE_BLOCKS + i;
		if (i < count && pages[at] != 0 && same_page(pages[at], fresh[i])) {
			page_put(fresh[i]);
			continue;
		};
		if (pages[at] != 0) {
			page_put(pages[at]);
		};
		pages[at] = fresh[i];
		blocks[at] = 0;
	};
	content_lens[node] = length;
	return true;
};

fn file_append(node: size, c: u8) void = {
	const at = content_lens[node];
	if (kinds[node] != FILE || at >= DATA_MAX) {
		return;
	};
	const index = node * FILE_BLOCKS + at / BLOCK;
	if (at % BLOCK == 0 && pages[index] == 0) {
		const page = page_get();
		if (page == 0) {
			return;
		};
		for (let i = 0u64; i < PAGE; i += 8) {
			write64(page + i, 0);
		};
		pages[index] = page;
	};
	*((pages[index] + (at % BLOCK): u64): uintptr: *u8) = c;
	blocks[index] = 0; // changed, so it needs a new disk block
	content_lens[node] = at + 1;
};
