def WIDTH: u64 = 40;
def HEIGHT: u64 = 14;
def LONGEST: size = 200;
def DELAY: u64 = 12;

let xs: [LONGEST]u8 = [0...];
let ys: [LONGEST]u8 = [0...];
let length: size = 3;
let seed: u64 = 0;

fn random(limit: u64) u64 = {
	seed = seed * 6364136223846793005 + 1442695040888963407;
	return (seed >> 33) % limit;
};

fn on_snake(x: u64, y: u64, count: size) bool = {
	for (let i = 0z; i < count; i += 1) {
		if (xs[i]: u64 == x && ys[i]: u64 == y) {
			return true;
		};
	};
	return false;
};

fn draw_walls() void = {
	for (let x = 0u64; x < WIDTH; x += 1) {
		draw(x, 0, '#': u8);
		draw(x, HEIGHT - 1, '#': u8);
	};
	for (let y = 1u64; y < HEIGHT - 1; y += 1) {
		draw(0, y, '#': u8);
		draw(WIDTH - 1, y, '#': u8);
	};
};

export fn user_main() void = {
	seed = sys_ticks();
	sys_clear();
	draw_walls();
	for (let i = 0z; i < length; i += 1) {
		xs[i] = (10 - i): u8;
		ys[i] = 7;
		draw(xs[i]: u64, 7, 'o': u8);
	};

	let way = KEY_RIGHT;
	let next = KEY_RIGHT;
	let snack_x = 25u64;
	let snack_y = 7u64;
	draw(snack_x, snack_y, '*': u8);
	draw(0, HEIGHT, ' ': u8);
	print("Yuki wants snacks! arrows move, Ctrl+Q quits");

	for (length < LONGEST) {
		const start = sys_ticks();
		for (sys_ticks() - start < DELAY) {
			const key = poll_key();
			if (key == CTRL_Q) {
				draw(0, HEIGHT + 1, ' ': u8);
				return;
			};
			if (key == KEY_UP && way != KEY_DOWN
					|| key == KEY_DOWN && way != KEY_UP
					|| key == KEY_LEFT && way != KEY_RIGHT
					|| key == KEY_RIGHT && way != KEY_LEFT) {
				next = key;
				seed += sys_ticks();
			};
			sys_call(33, 1, 0, 0, 0, 0); // let the CPU rest for a tick
		};
		way = next;

		let x = xs[0]: u64;
		let y = ys[0]: u64;
		if (way == KEY_UP) {
			y -= 1;
		} else if (way == KEY_DOWN) {
			y += 1;
		} else if (way == KEY_LEFT) {
			x -= 1;
		} else {
			x += 1;
		};

		const ate = x == snack_x && y == snack_y;
		let solid = length - 1;
		if (ate) {
			solid = length;
		};
		if (x == 0 || x == WIDTH - 1 || y == 0 || y == HEIGHT - 1
				|| on_snake(x, y, solid)) {
			break;
		};

		if (ate) {
			length += 1;
		} else {
			draw(xs[length - 1]: u64, ys[length - 1]: u64, ' ': u8);
		};
		for (let i = length - 1; i > 0; i -= 1) {
			xs[i] = xs[i - 1];
			ys[i] = ys[i - 1];
		};
		xs[0] = x: u8;
		ys[0] = y: u8;
		draw(xs[1]: u64, ys[1]: u64, 'o': u8);
		draw(x, y, '@': u8);

		if (ate && length < LONGEST) {
			for (true) {
				snack_x = 1 + random(WIDTH - 2);
				snack_y = 1 + random(HEIGHT - 2);
				if (!on_snake(snack_x, snack_y, length)) {
					break;
				};
			};
			draw(snack_x, snack_y, '*': u8);
		};
	};

	draw(0, HEIGHT + 1, ' ': u8);
	draw(0, HEIGHT, ' ': u8);
	print("game over! snacks eaten: ");
	print_num((length - 3): u64);
	print("                    \n");
};
