@symbol("sys_print") fn sys_print(data: *[*]const u8, length: size) void;
@symbol("sys_exit") fn sys_exit(code: u64) never;
@symbol("sys_read_key") fn sys_read_key() u64;
@symbol("sys_ticks") fn sys_ticks() u64;

@symbol("sys_poll_key") fn sys_poll_key() u64;
@symbol("sys_draw") fn sys_draw(at: u64, c: u64) void;
@symbol("sys_clear") fn sys_clear() void;

def CTRL_Q: u8 = 0x11;
def KEY_UP: u8 = 0x80;
def KEY_DOWN: u8 = 0x81;
def KEY_LEFT: u8 = 0x82;
def KEY_RIGHT: u8 = 0x83;

type string_repr = struct {
	data: nullable *[*]const u8,
	length: size,
	capacity: size,
};

fn print(s: str) void = {
	if (len(s) == 0) {
		return;
	};
	const view = &s: *string_repr;
	sys_print(view.data as *[*]const u8, len(s));
};

fn read_key() u8 = sys_read_key(): u8;

fn print_char(c: u8) void = {
	let one: [1]u8 = [c];
	sys_print(&one: *opaque: *[*]const u8, 1);
};

fn print_num(value: u64) void = {
	if (value >= 10) {
		print_num(value / 10);
	};
	print_char('0': u8 + (value % 10): u8);
};

fn poll_key() u8 = sys_poll_key(): u8;

fn draw(col: u64, row: u64, c: u8) void = sys_draw(col | row << 16, c: u64);

@symbol("sys_call") fn sys_call(number: u64, a: u64, b: u64, c: u64, d: u64,
	e: u64) u64;

def FAILED: u64 = 0xFFFFFFFFFFFFFFFF;
def IS_DIR: u64 = 1;

fn at(data: *[*]u8) u64 = data: uintptr: u64;

fn arguments(into: *[*]u8, capacity: size) size =
	sys_call(7, at(into), capacity: u64, 0, 0, 0): size;

fn read_file(path: *[*]u8, n: size, start: u64, into: *[*]u8,
		capacity: size) u64 =
	sys_call(8, at(path), n: u64, start, at(into), capacity: u64);

fn write_file(path: *[*]u8, n: size, data: *[*]u8, length: size) u64 =
	sys_call(9, at(path), n: u64, at(data), length: u64, 0);

fn list_entry(path: *[*]u8, n: size, index: u64, name: *[*]u8) u64 =
	sys_call(10, at(path), n: u64, index, at(name), 0);

fn make_dir(path: *[*]u8, n: size) u64 = sys_call(11, at(path), n: u64, 0, 0, 0);

fn remove(path: *[*]u8, n: size) u64 = sys_call(12, at(path), n: u64, 0, 0, 0);

fn spawn(name: *[*]u8, n: size, args: *[*]u8, length: size) u64 =
	sys_call(14, at(name), n: u64, at(args), length: u64, 0);


// Runtime check failures (bounds and so on) end up here.
export @symbol("kernel_panic") fn program_panic(path: *str, line: u64,
	col: u64, msg: str, code: u64) never = {
	print("\nprogram panic: ");
	print(msg);
	print(" at ");
	print(*path);
	print(":");
	print_num(line);
	print(":");
	print_num(col);
	print("\n");
	sys_exit(2);
};
