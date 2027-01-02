type hare_string = struct {
    data: nullable *[*]const u8,
    length: size,
    capacity: size,
};

@symbol("kernel_panic") fn kernel_panic(
    path: *str,
    line: u64,
    col: u64,
    msg: str,
    code: u64,
) never;

export @symbol("rt.memcpy") fn memcpy(dest: *opaque, src: *const opaque, n: size) void = {
    let d = dest: *[*]u8;
    let s = src: *[*]const u8;

    for (let i = 0z; i < n; i += 1) {
        d[i] = s[i];
    };
};

export @symbol("rt.memmove") fn memmove(dest: *opaque, src: *const opaque, n: size) void = {
    let d = dest: *[*]u8;
    let s = src: *[*]const u8;

    if ((d: uintptr) <= (s: uintptr)) {
        for (let i = 0z; i < n; i += 1) {
            d[i] = s[i];
        };
    } else {
        for (let i = n; i > 0z; i -= 1) {
            d[i - 1] = s[i - 1];
        };
    };
};

export @symbol("rt.memset") fn memset(dest: *opaque, val: u8, n: size) void = {
    let d = dest: *[*]u8;

    for (let i = 0z; i < n; i += 1) {
        d[i] = val;
    };
};

export @symbol("rt.strcmp") fn strcmp(a: str, b: str) bool = {
    if (len(a) != len(b)) {
        return false;
    };

    if (len(a) == 0) {
        return true;
    };

    let av = &a: *hare_string;
    let bv = &b: *hare_string;

    let ap = av.data as *[*]const u8;
    let bp = bv.data as *[*]const u8;

    for (let i = 0z; i < len(a); i += 1) {
        if (ap[i] != bp[i]) {
            return false;
        };
    };

    return true;
};

export @symbol("rt.abort") fn _abort(
    path: *str,
    line: u64,
    col: u64,
    msg: str,
) never = {
    kernel_panic(path, line, col, msg, 0);
};

export @symbol("rt.abort_fixed") fn abort_fixed(
    path: *str,
    line: u64,
    col: u64,
    i: u64,
) void = {
    kernel_panic(path, line, col, "runtime check failed", i);
};
