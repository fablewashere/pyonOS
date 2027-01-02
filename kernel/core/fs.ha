def MAX_NODES: size = 256;
def NAME_MAX: size = 16;
def BLOCK: size = 4096;
def FILE_BLOCKS: size = 16;
def DATA_MAX: size = 65536;
def NONE: size = MAX_NODES;
def ROOT: size = 0;

def FREE: u8 = 0;
def DIR: u8 = 1;
def FILE: u8 = 2;
def COMMAND: u8 = 3;
def PROGRAM: u8 = 4;

let kinds: [MAX_NODES]u8 = [0...];
let parents: [MAX_NODES]size = [0...];
let names: [MAX_NODES * NAME_MAX]u8 = [0...];
let name_lens: [MAX_NODES]size = [0...];
let pages: [MAX_NODES * FILE_BLOCKS]u64 = [0...];
let blocks: [MAX_NODES * FILE_BLOCKS]u32 = [0...];
let content_lens: [MAX_NODES]size = [0...];
let command_ids: [MAX_NODES]u8 = [0...];

fn name_is(node: size, start: size, n: size) bool = {
	if (name_lens[node] != n) {
		return false;
	};
	for (let i = 0z; i < n; i += 1) {
		if (names[node * NAME_MAX + i] != line[start + i]) {
			return false;
		};
	};
	return true;
};

fn child(dir: size, start: size, n: size) size = {
	for (let i = 1z; i < MAX_NODES; i += 1) {
		if (kinds[i] != FREE && parents[i] == dir && name_is(i, start, n)) {
			return i;
		};
	};
	return NONE;
};

fn resolve(from: size, to: size) size = {
	procs[current].denied = false;
	let node = procs[current].cwd;
	if (from < to && line[from] == '[': u8) {
		node = ROOT;
	};

	let i = from;
	for (i < to) {
		if (line[i] == '[': u8) {
			i += 1;
			continue;
		};
		let j = i;
		for (j < to && line[j] != '[': u8) {
			j += 1;
		};
		if (kinds[node] != DIR) {
			return NONE;
		};
		if (j - i == 1 && line[i] == '~': u8) {
			node = own_home();
			if (node == NONE) {
				return NONE;
			};
		} else if (j - i == 1 && line[i] == '^': u8) {
			node = parents[node];
		} else {
			node = child(node, i, j - i);
			if (node == NONE) {
				return NONE;
			};
		};
		if (!may_see(node)) {
			procs[current].denied = true;
			return NONE;
		};
		i = j;
	};
	return node;
};

fn new_node() size = {
	for (let i = 1z; i < MAX_NODES; i += 1) {
		if (kinds[i] == FREE) {
			return i;
		};
	};
	return NONE;
};

fn find_str(dir: size, name: str) size = {
	const n = str_bytes(name);
	for (let i = 1z; i < MAX_NODES; i += 1) {
		if (kinds[i] == FREE || parents[i] != dir || name_lens[i] != len(name)) {
			continue;
		};
		let same = true;
		for (let j = 0z; j < len(name); j += 1) {
			if (names[i * NAME_MAX + j] != n[j]) {
				same = false;
				break;
			};
		};
		if (same) {
			return i;
		};
	};
	return NONE;
};

fn add_builtin(dir: size, kind: u8, name: str, text: str, id: u8) size = {
	if (dir == NONE) {
		return NONE;
	};
	let node = find_str(dir, name);
	if (node != NONE && kinds[node] != kind) {
		// never overwrite something the user made
		print("name already in use: ");
		print(name);
		print("\n");
		return NONE;
	};
	if (node == NONE) {
		node = new_node();
	};
	if (node == NONE) {
		return NONE;
	};
	kinds[node] = kind;
	parents[node] = dir;
	command_ids[node] = id;

	const n = str_bytes(name);
	for (let i = 0z; i < len(name) && i < NAME_MAX; i += 1) {
		names[node * NAME_MAX + i] = n[i];
	};
	name_lens[node] = len(name);

	if (len(text) > 0) {
		file_write(node, str_bytes(text): *opaque: *[*]u8, len(text));
	} else {
		file_free(node);
	};
	return node;
};

fn fs_make(from: size, to: size, kind: u8) size = {
	let name = from;
	for (let i = from; i < to; i += 1) {
		if (line[i] == '[': u8) {
			name = i + 1;
		};
	};
	const n = to - name;
	if (n == 0 || n > NAME_MAX || (n == 1 && line[name] == '^': u8)) {
		complain("bad name (1 to 16 characters)\n");
		return NONE;
	};

	const dir = resolve(from, name);
	if (dir == NONE || kinds[dir] != DIR) {
		complain_missing("no such directory\n");
		return NONE;
	};

	if (!may_write(dir)) {
		complain("permission denied\n");
		return NONE;
	};

	let node = child(dir, name, n);
	if (node != NONE) {
		if (kind == FILE && kinds[node] == FILE) {
			return node;
		};
		complain("that name is taken\n");
		return NONE;
	};

	node = new_node();
	if (node == NONE) {
		complain("filesystem full\n");
		return NONE;
	};
	file_free(node);
	kinds[node] = kind;
	parents[node] = dir;
	for (let i = 0z; i < n; i += 1) {
		names[node * NAME_MAX + i] = line[name + i];
	};
	name_lens[node] = n;
	return node;
};

fn print_name(node: size) void = {
	for (let i = 0z; i < name_lens[node]; i += 1) {
		putc(names[node * NAME_MAX + i]);
	};
};

fn print_content(node: size) void = {
	for (let i = 0z; i < content_lens[node]; i += 1) {
		putc(file_byte(node, i));
	};
	print("\n");
};

fn print_path(node: size) void = {
	if (node == ROOT) {
		print("[");
		return;
	};
	if (parents[node] != ROOT) {
		print_path(parents[node]);
	};
	print("[");
	print_name(node);
};

fn fs_index(dir: size) void = {
	for (let i = 1z; i < MAX_NODES; i += 1) {
		if (kinds[i] == FREE || parents[i] != dir) {
			continue;
		};
		if (kinds[i] == DIR) {
			print("[");
		};
		print_name(i);
		print("  ");
	};
	print("\n");
};

fn fs_discard(node: size) void = {
	if (!may_write(node) || node == procs[current].user
			|| node == shared_dir) {
		complain("permission denied\n");
		return;
	};
	if (node == ROOT || node == procs[current].cwd || node == bin
			|| kinds[node] == COMMAND) {
		complain("that is protected\n");
		return;
	};
	for (let i = 0z; i < MAX_PROCS; i += 1) {
		if (procs[i].state != S_FREE && procs[i].cwd == node) {
			complain("that directory is in use\n");
			return;
		};
		if (procs[i].state != S_FREE
				&& procs[i].output == TO_FILE + node: u64) {
			complain("that file is being written\n");
			return;
		};
	};
	for (let i = 1z; i < MAX_NODES; i += 1) {
		if (kinds[i] != FREE && parents[i] == node) {
			complain("directory is not empty\n");
			return;
		};
	};
	file_free(node);
	kinds[node] = FREE;
	command_ids[node] = 0;
	theme_load();
};

fn being_written(node: size) bool = {
	for (let i = 0z; i < MAX_PROCS; i += 1) {
		if (procs[i].state != S_FREE
				&& procs[i].output == TO_FILE + node: u64) {
			return true;
		};
	};
	return false;
};

// Gives `node` the contents of `source`. On failure `node` is unchanged.
fn file_copy(source: size, node: size) bool = {
	let fresh: [FILE_BLOCKS]u64 = [0...];
	for (let i = 0z; i < FILE_BLOCKS; i += 1) {
		const from = pages[source * FILE_BLOCKS + i];
		if (from == 0) {
			continue;
		};
		fresh[i] = page_get();
		if (fresh[i] == 0) {
			for (let j = 0z; j < i; j += 1) {
				if (fresh[j] != 0) {
					page_put(fresh[j]);
				};
			};
			return false;
		};
		for (let j = 0u64; j < PAGE; j += 8) {
			write64(fresh[i] + j, read64(from + j));
		};
	};
	file_free(node);
	for (let i = 0z; i < FILE_BLOCKS; i += 1) {
		pages[node * FILE_BLOCKS + i] = fresh[i];
	};
	content_lens[node] = content_lens[source];
	return true;
};

// copy and move. The paths are line[a..b] and line[c..d].
fn fs_transfer(moving: bool, a: size, b: size, c: size, d: size) void = {
	if (a == b || c == d) {
		complain("give two paths: FROM TO\n");
		return;
	};
	const source = resolve(a, b);
	if (source == NONE) {
		complain_missing("no such file or directory\n");
		return;
	};
	if (!moving && kinds[source] != FILE) {
		complain("only files can be copied\n");
		return;
	};
	if (moving && (source == ROOT || source == bin
			|| (kinds[source] != FILE && kinds[source] != DIR))) {
		complain("that is protected\n");
		return;
	};
	if (moving && (!may_write(source) || source == procs[current].user
			|| source == shared_dir)) {
		complain("permission denied\n");
		return;
	};
	if (moving && being_written(source)) {
		complain("that file is being written\n");
		return;
	};

	// work out the destination directory, name and what is there now
	let name: [NAME_MAX]u8 = [0...];
	let n = 0z;
	let dir = NONE;
	let target = resolve(c, d);
	if (target != NONE) {
		let like = target;
		if (kinds[target] == DIR) {
			like = source; // into the directory, keeping the name
			dir = target;
			target = NONE;
			for (let i = 1z; i < MAX_NODES; i += 1) {
				if (kinds[i] == FREE || parents[i] != dir
						|| name_lens[i] != name_lens[source]) {
					continue;
				};
				let same = true;
				for (let k = 0z; k < name_lens[i]; k += 1) {
					if (names[i * NAME_MAX + k]
							!= names[source * NAME_MAX + k]) {
						same = false;
						break;
					};
				};
				if (same) {
					target = i;
					break;
				};
			};
		} else {
			dir = parents[target];
		};
		n = name_lens[like];
		for (let i = 0z; i < n; i += 1) {
			name[i] = names[like * NAME_MAX + i];
		};
	} else {
		let start = c;
		for (let i = c; i < d; i += 1) {
			if (line[i] == '[': u8) {
				start = i + 1;
			};
		};
		n = d - start;
		if (n == 0 || n > NAME_MAX || (n == 1 && line[start] == '^': u8)) {
			complain("bad name (1 to 16 characters)\n");
			return;
		};
		dir = resolve(c, start);
		if (dir == NONE || kinds[dir] != DIR) {
			complain_missing("no such directory\n");
			return;
		};
		for (let i = 0z; i < n; i += 1) {
			name[i] = line[start + i];
		};
	};

	if (!may_write(dir)) {
		complain("permission denied\n");
		return;
	};
	if (target == source) {
		complain("those are the same file\n");
		return;
	};
	if (target != NONE && (kinds[target] != FILE || kinds[source] != FILE)) {
		complain("that name is taken\n");
		return;
	};
	if (target != NONE && being_written(target)) {
		complain("that file is being written\n");
		return;
	};
	// a directory must not end up inside itself
	if (moving && kinds[source] == DIR) {
		for (let up = dir; up != ROOT; up = parents[up]) {
			if (up == source) {
				complain("cannot move a directory into itself\n");
				return;
			};
		};
	};

	let node = source;
	if (moving) {
		if (target != NONE) {
			file_free(target);
			kinds[target] = FREE;
		};
	} else {
		node = target;
		if (node == NONE) {
			node = new_node();
			if (node == NONE) {
				complain("filesystem full\n");
				return;
			};
			file_free(node);
		};
		if (!file_copy(source, node)) {
			complain("out of memory\n");
			return;
		};
		kinds[node] = FILE;
		command_ids[node] = 0;
	};
	parents[node] = dir;
	for (let i = 0z; i < n; i += 1) {
		names[node * NAME_MAX + i] = name[i];
	};
	name_lens[node] = n;
	theme_load();
	disk_save();
};

fn complain(s: str) void = {
	ink = 0x0C00;
	print(s);
	ink = COLOR;
};
