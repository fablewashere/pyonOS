def CTRL_Q: u8 = 0x11;
def CTRL_S: u8 = 0x13;
def KEY_UP: u8 = 0x80;
def KEY_DOWN: u8 = 0x81;
def KEY_LEFT: u8 = 0x82;
def KEY_RIGHT: u8 = 0x83;

let shift: bool = false;
let ctrl: bool = false;
let extended: bool = false;

fn translate(code: u32) u8 = {
	if (code == 0xE0) {
		extended = true;
		return 0;
	};
	const was_extended = extended;
	extended = false;
	if (code == 0x1D) {
		ctrl = true;
		return 0;
	};
	if (code == 0x9D) {
		ctrl = false;
		return 0;
	};
	if (was_extended) {
		switch (code) {
		case 0x48 => return KEY_UP;
		case 0x50 => return KEY_DOWN;
		case 0x4B => return KEY_LEFT;
		case 0x4D => return KEY_RIGHT;
		case 0x2A, 0xAA => return 0;
		case 0x49 =>
			if (wm_active) {
				wm_scroll(true);
			} else {
				scroll_view(true);
			};
			return 0;
		case 0x51 =>
			if (wm_active) {
				wm_scroll(false);
			} else {
				scroll_view(false);
			};
			return 0;
		case => void;
		};
	};
	if (code == 0x2A || code == 0x36) {
		shift = true;
		return 0;
	};
	if (code == 0xAA || code == 0xB6) {
		shift = false;
		return 0;
	};
	if (ctrl) {
		if (code == 0x10) {
			return CTRL_Q;
		};
		if (code == 0x1F) {
			return CTRL_S;
		};
		if (code == 0x2E) {
			return 0x03;
		};
		if (code == 0x1E) {
			return 0x01; // Ctrl+A: start of line
		};
		if (code == 0x12) {
			return 0x05; // Ctrl+E: end of line
		};
		if (code == 0x26) {
			return 0x0C; // Ctrl+L: clear the screen
		};
		if (code == 0x16) {
			return 0x15; // Ctrl+U: erase the line
		};
		return 0;
	};

	let map = "\0\x1b1234567890-=\b\tqwertyuiop[]\n\0asdfghjkl;'`\0\\zxcvbnm,./\0*\0 ";
	if (shift) {
		map = "\0\x1b!@#$%^&*()_+\b\tQWERTYUIOP{}\n\0ASDFGHJKL:\"~\0|ZXCVBNM<>?\0*\0 ";
	};

	if (code: size >= len(map)) {
		return 0;
	};
	return str_bytes(map)[code];
};

fn serial_wait() u8 = {
	const start = ticks_read();
	for (ticks_read() - start < 3) {
		const c = serial_read();
		if (c < 256) {
			return c: u8;
		};
		cpu_idle();
	};
	return 0;
};

fn poll_key() u8 = {
	for (true) {
		const code = kbd_read();
		if (code < 256) {
			// Doom's window gets the raw codes, and no terminal does
			if (big_focused()) {
				big_push(code: u8);
				shift = false;
				ctrl = false;
				extended = false;
				continue;
			};
			const c = translate(code);
			if (c != 0) {
				view_back = 0; // typing jumps back to the bottom
				return c;
			};
			continue;
		};

		const byte = serial_read();
		if (byte < 256) {
			const c = byte: u8;
			if (c == '\r': u8) {
				return '\n': u8;
			};
			if (c == 0x7F) {
				return 0x08;
			};
			if (c == 0x1B) {
				if (serial_wait() == '[': u8) {
					switch (serial_wait()) {
					case 'A': u8 => return KEY_UP;
					case 'B': u8 => return KEY_DOWN;
					case 'C': u8 => return KEY_RIGHT;
					case 'D': u8 => return KEY_LEFT;
					case => void;
					};
				};
				return 0;
			};
			if (c >= 0x80) {
				return 0;
			};
			return c;
		};

		return 0;
	};
};

// Waits for a key in the kernel shell or editor, letting jobs run meanwhile.
// Their system calls reuse `line`, so keep this caller's copy on its stack.
fn getc() u8 = {
	let saved: [160]u8 = [0...];
	const n = line_len;
	for (let i = 0z; i < len(saved); i += 1) {
		saved[i] = line[i];
	};
	const c = wait_key();
	for (let i = 0z; i < len(saved); i += 1) {
		line[i] = saved[i];
	};
	line_len = n;
	return c;
};

// The next key for the current process, or 0. Windows have their own queues.
fn read_key() u8 = {
	const tty = procs[current].tty;
	if (tty == 0) {
		return poll_key();
	};
	return window_key(tty);
};
