// Password handling shared by login and prv. Lines of [sec[users are
// NAME:SALT:HASH, in hex.
def NAME_LEN: size = 16;
def PASS_LEN: size = 23; // keeps every hash round to one SHA-256 block
def ROUNDS: size = 20000;
def DB_LEN: size = 2048;

let db: [DB_LEN]u8 = [0...];
let db_len: size = 0;
let uname: [NAME_LEN]u8 = [0...];
let name_len: size = 0;
let pass: [PASS_LEN]u8 = [0...];
let pass_len: size = 0;
let input_ended: bool = false;
let digest: [32]u8 = [0...];
let block: [64]u8 = [0...];
let message: [55]u8 = [0...];
let hex: [64]u8 = [0...];
let salt: [16]u8 = [0...];

const K: [64]u32 = [
	0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
	0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
	0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
	0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
	0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
	0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
	0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
	0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
	0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
	0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
	0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

fn rotr(x: u32, n: u32) u32 = (x >> n) | (x << (32 - n));

// SHA-256 of message[..n], n <= 55, into digest
fn sha256(n: size) void = {
	for (let i = 0z; i < 64; i += 1) {
		block[i] = 0;
	};
	for (let i = 0z; i < n; i += 1) {
		block[i] = message[i];
	};
	block[n] = 0x80;
	block[62] = ((n * 8) >> 8): u8;
	block[63] = ((n * 8) & 0xFF): u8;

	let w: [64]u32 = [0...];
	for (let i = 0z; i < 16; i += 1) {
		w[i] = (block[i * 4]: u32 << 24) | (block[i * 4 + 1]: u32 << 16)
			| (block[i * 4 + 2]: u32 << 8) | block[i * 4 + 3]: u32;
	};
	for (let i = 16z; i < 64; i += 1) {
		const x = w[i - 15];
		const y = w[i - 2];
		w[i] = w[i - 16] + (rotr(x, 7) ^ rotr(x, 18) ^ (x >> 3))
			+ w[i - 7] + (rotr(y, 17) ^ rotr(y, 19) ^ (y >> 10));
	};

	let h: [8]u32 = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
		0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19];
	let s: [8]u32 = [0...];
	for (let i = 0z; i < 8; i += 1) {
		s[i] = h[i];
	};
	for (let i = 0z; i < 64; i += 1) {
		const t1 = s[7] + (rotr(s[4], 6) ^ rotr(s[4], 11) ^ rotr(s[4], 25))
			+ ((s[4] & s[5]) ^ (~s[4] & s[6])) + K[i] + w[i];
		const t2 = (rotr(s[0], 2) ^ rotr(s[0], 13) ^ rotr(s[0], 22))
			+ ((s[0] & s[1]) ^ (s[0] & s[2]) ^ (s[1] & s[2]));
		for (let k = 7z; k > 0; k -= 1) {
			s[k] = s[k - 1];
		};
		s[4] += t1;
		s[0] = t1 + t2;
	};
	for (let i = 0z; i < 8; i += 1) {
		const v = h[i] + s[i];
		digest[i * 4] = (v >> 24): u8;
		digest[i * 4 + 1] = ((v >> 16) & 0xFF): u8;
		digest[i * 4 + 2] = ((v >> 8) & 0xFF): u8;
		digest[i * 4 + 3] = (v & 0xFF): u8;
	};
};

fn hex_digit(v: u8) u8 = {
	if (v < 10) {
		return '0': u8 + v;
	};
	return 'a': u8 + (v - 10);
};

// salted and stretched hash of pass, left in hex
fn hash_password() void = {
	for (let i = 0z; i < 16; i += 1) {
		message[i] = salt[i];
	};
	for (let i = 0z; i < pass_len; i += 1) {
		message[16 + i] = pass[i];
	};
	sha256(16 + pass_len);
	for (let r = 0z; r < ROUNDS; r += 1) {
		for (let i = 0z; i < 32; i += 1) {
			message[i] = digest[i];
		};
		for (let i = 0z; i < pass_len; i += 1) {
			message[32 + i] = pass[i];
		};
		sha256(32 + pass_len);
	};
	for (let i = 0z; i < 32; i += 1) {
		hex[i * 2] = hex_digit(digest[i] >> 4);
		hex[i * 2 + 1] = hex_digit(digest[i] & 15);
	};
};

// a salt only has to differ between accounts, not be secret
fn new_salt() void = {
	for (let i = 0z; i < name_len; i += 1) {
		message[i] = uname[i];
	};
	let t = sys_ticks();
	for (let i = 0z; i < 8; i += 1) {
		message[name_len + i] = (t & 0xFF): u8;
		t >>= 8;
	};
	sha256(name_len + 8);
	for (let i = 0z; i < 8; i += 1) {
		salt[i * 2] = hex_digit(digest[i] >> 4);
		salt[i * 2 + 1] = hex_digit(digest[i] & 15);
	};
};

fn read_text(into: *[*]u8, capacity: size, secret: bool) size = {
	let n = 0z;
	for (true) {
		const c = read_key();
		if (c == 0) {
			input_ended = true;
			return 0; // no more input
		} else if (c == '\n': u8) {
			print("\n");
			return n;
		} else if (c == 0x08) {
			if (n > 0) {
				n -= 1;
				print("\x08 \x08");
			};
		} else if (c >= 0x21 && c < 0x7F && n < capacity) {
			into[n] = c;
			n += 1;
			if (secret) {
				print_char('*': u8);
			} else {
				print_char(c);
			};
		};
	};
};

// prints in pastel yellow, then goes back to white for what you type
fn accent(s: str) void = {
	sys_call(28, 14, 0, 0, 0, 0);
	print(s);
	sys_call(28, 0, 0, 0, 0, 0);
};

fn ask_name(prompt: str) void = {
	accent(prompt);
	name_len = read_text(&uname: *opaque: *[*]u8, NAME_LEN, false);
};

fn ask_pass(prompt: str) void = {
	accent(prompt);
	pass_len = read_text(&pass: *opaque: *[*]u8, PASS_LEN, true);
};

fn name_is_word(word: str) bool = {
	if (name_len != len(word)) {
		return false;
	};
	const view = &word: *string_repr;
	const w = view.data as *[*]const u8;
	for (let i = 0z; i < name_len; i += 1) {
		if (uname[i] != w[i]) {
			return false;
		};
	};
	return true;
};

fn set_name(word: str) void = {
	const view = &word: *string_repr;
	const w = view.data as *[*]const u8;
	for (let i = 0z; i < len(word); i += 1) {
		uname[i] = w[i];
	};
	name_len = len(word);
};

fn name_ok() bool = {
	if (name_len == 0 || name_is_word("rekey")) {
		return false;
	};
	for (let i = 0z; i < name_len; i += 1) {
		if (!(uname[i] >= 'a': u8 && uname[i] <= 'z': u8)
				&& !(uname[i] >= '0': u8 && uname[i] <= '9': u8)) {
			return false;
		};
	};
	return true;
};

fn load() bool = {
	let path: [10]u8 = ['[', 's', 'e', 'c', '[', 'u', 's', 'e', 'r', 's'];
	const got = read_file(&path: *opaque: *[*]u8, 10, 0,
		&db: *opaque: *[*]u8, DB_LEN);
	if (got == FAILED) {
		db_len = 0;
		return false;
	};
	db_len = got: size;
	return db_len > 0;
};

fn save() bool = {
	let path: [10]u8 = ['[', 's', 'e', 'c', '[', 'u', 's', 'e', 'r', 's'];
	return write_file(&path: *opaque: *[*]u8, 10,
		&db: *opaque: *[*]u8, db_len) != FAILED;
};

// Start of the line for name, or DB_LEN. A line is name ':' 16 ':' 64 '\n'.
fn find_user() size = {
	let at_line = 0z;
	for (at_line < db_len) {
		let end = at_line;
		for (end < db_len && db[end] != '\n': u8) {
			end += 1;
		};
		if (end - at_line == name_len + 82
				&& db[at_line + name_len] == ':': u8) {
			let same = true;
			for (let i = 0z; i < name_len; i += 1) {
				if (db[at_line + i] != uname[i]) {
					same = false;
				};
			};
			if (same) {
				return at_line;
			};
		};
		at_line = end + 1;
	};
	return DB_LEN;
};

fn check_password() bool = {
	const at_line = find_user();
	if (at_line == DB_LEN) {
		return false;
	};
	for (let i = 0z; i < 16; i += 1) {
		salt[i] = db[at_line + name_len + 1 + i];
	};
	hash_password();
	let same = true;
	for (let i = 0z; i < 64; i += 1) {
		if (db[at_line + name_len + 18 + i] != hex[i]) {
			same = false;
		};
	};
	return same;
};

fn put(c: u8) void = {
	db[db_len] = c;
	db_len += 1;
};

// writes name and pass as a new line, or over the old one
fn set_password() bool = {
	new_salt();
	hash_password();
	let at_line = find_user();
	const fresh = at_line == DB_LEN;
	const old_len = db_len;
	if (fresh) {
		if (db_len + name_len + 83 > DB_LEN) {
			return false;
		};
		at_line = db_len;
	};
	db_len = at_line;
	for (let i = 0z; i < name_len; i += 1) {
		put(uname[i]);
	};
	put(':': u8);
	for (let i = 0z; i < 16; i += 1) {
		put(salt[i]);
	};
	put(':': u8);
	for (let i = 0z; i < 64; i += 1) {
		put(hex[i]);
	};
	put('\n': u8);
	if (!fresh) {
		db_len = old_len; // same name, so the line has the same length
	};
	return save();
};

// asks until two matching passwords are typed
fn choose_password() bool = {
	let first: [PASS_LEN]u8 = [0...];
	for (true) {
		ask_pass("new password (4 or more characters): ");
		if (input_ended) {
			return false;
		};
		if (pass_len == 0) {
			continue;
		};
		if (pass_len < 4) {
			print("too short, try again\n");
			continue;
		};
		const first_len = pass_len;
		for (let i = 0z; i < pass_len; i += 1) {
			first[i] = pass[i];
		};
		ask_pass("again: ");
		let same = pass_len == first_len;
		for (let i = 0z; same && i < pass_len; i += 1) {
			same = pass[i] == first[i];
		};
		if (same) {
			return true;
		};
		print("they do not match, try again\n");
	};
};

// Wrong passwords cost two seconds, to slow down guessing.
fn penalty() void = {
	sys_call(33, 200, 0, 0, 0, 0);
};

fn verify() bool = {
	if (check_password()) {
		return true;
	};
	print("wrong password\n");
	penalty();
	return false;
};

fn bytes(s: str) *[*]u8 = {
	const view = &s: *string_repr;
	return view.data as *[*]const u8: *opaque: *[*]u8;
};

// Puts a name from the kernel into uname: 30 is who we run as, 32 is who
// started us.
fn name_from(number: u64) void = {
	const n = sys_call(number, at(&uname: *opaque: *[*]u8),
		NAME_LEN: u64, 0, 0, 0);
	name_len = 0;
	if (n != FAILED) {
		name_len = n: size;
	};
};

def ADMINS_LEN: size = 1024;
let admins: [ADMINS_LEN]u8 = [0...];
let admins_len: size = 0;

fn load_admins() void = {
	const got = read_file(bytes("[sec[admins"), len("[sec[admins"), 0,
		&admins: *opaque: *[*]u8, ADMINS_LEN);
	admins_len = 0;
	if (got != FAILED) {
		admins_len = got: size;
	};
};

// Start of uname's line in [sec[admins, or ADMINS_LEN.
fn find_admin() size = {
	let start = 0z;
	for (let i = 0z; i < admins_len; i += 1) {
		if (admins[i] != '\n': u8) {
			continue;
		};
		let same = i - start == name_len;
		for (let k = 0z; same && k < name_len; k += 1) {
			same = admins[start + k] == uname[k];
		};
		if (same) {
			return start;
		};
		start = i + 1;
	};
	return ADMINS_LEN;
};

fn set_admin(wanted: bool) bool = {
	load_admins();
	const found = find_admin();
	if ((found != ADMINS_LEN) == wanted) {
		return true;
	};
	if (wanted) {
		if (admins_len + name_len + 1 > ADMINS_LEN) {
			return false;
		};
		for (let i = 0z; i < name_len; i += 1) {
			admins[admins_len + i] = uname[i];
		};
		admins[admins_len + name_len] = '\n': u8;
		admins_len += name_len + 1;
	} else {
		for (let i = found + name_len + 1; i < admins_len; i += 1) {
			admins[i - name_len - 1] = admins[i];
		};
		admins_len -= name_len + 1;
	};
	return write_file(bytes("[sec[admins"), len("[sec[admins"),
		&admins: *opaque: *[*]u8, admins_len) != FAILED;
};

// the program's arguments, split at spaces
let argv: [160]u8 = [0...];
let argv_len: size = 0;
let argv_at: size = 0;

fn read_args() void = {
	argv_len = arguments(&argv: *opaque: *[*]u8, len(argv));
	argv_at = 0;
};

// Finds the next word; it is argv[from..to], empty when there are no more.
fn next_word() (size, size) = {
	for (argv_at < argv_len && argv[argv_at] == ' ': u8) {
		argv_at += 1;
	};
	const from = argv_at;
	for (argv_at < argv_len && argv[argv_at] != ' ': u8) {
		argv_at += 1;
	};
	return (from, argv_at);
};

// Copies the next word into uname. False if there is none or it is too long.
fn word_to_name() bool = {
	const word = next_word();
	name_len = 0;
	if (word.1 - word.0 > NAME_LEN) {
		return false;
	};
	for (let i = word.0; i < word.1; i += 1) {
		uname[name_len] = argv[i];
		name_len += 1;
	};
	return name_len > 0;
};

// stops unless this program is running as sys
fn need_sys(usage: str) void = {
	let own: [NAME_LEN]u8 = [0...];
	const n = sys_call(30, at(&own: *opaque: *[*]u8), NAME_LEN: u64, 0, 0, 0);
	if (n != 3 || own[0] != 's': u8 || own[1] != 'y': u8
			|| own[2] != 's': u8 || !load()) {
		print(usage);
		sys_exit(1);
	};
};
