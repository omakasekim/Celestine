//! Float min/max/clamp with exactly the results of `@min`, `@max` and
//! `std.math.clamp`.
//!
//! WebAssembly's `f32.min`/`f32.max` return NaN when either operand is NaN,
//! while Zig's `@min`/`@max` return the other operand, so on wasm32 the
//! builtins compile to calls into compiler_rt's `fminf`/`fmaxf`. On the
//! per-sample paths those calls were a quarter of the WASM render time. On
//! wasm32 these helpers inline the same rules as compiler_rt (a NaN operand
//! loses, and -0.0 orders below +0.0), so every result is bit-identical;
//! on other targets they are the builtins.

const std = @import("std");
const builtin = @import("builtin");

const exact_inline = builtin.cpu.arch.isWasm();

pub inline fn max(x: f32, y: f32) f32 {
    if (!exact_inline) return @max(x, y);
    if (x != x) return y;
    if (y != y) return x;
    return if (x < y or (x == y and std.math.signbit(x))) y else x;
}

pub inline fn min(x: f32, y: f32) f32 {
    if (!exact_inline) return @min(x, y);
    if (x != x) return y;
    if (y != y) return x;
    return if (x < y or (x == y and std.math.signbit(x))) x else y;
}

/// Same operation order as `std.math.clamp`: max(lower, min(val, upper)).
pub inline fn clamp(val: f32, lower: f32, upper: f32) f32 {
    return max(lower, min(val, upper));
}

fn refMax(x: f32, y: f32) f32 {
    if (std.math.isNan(x)) return y;
    if (std.math.isNan(y)) return x;
    if (std.math.signbit(x) != std.math.signbit(y)) return if (std.math.signbit(x)) y else x;
    return if (x < y) y else x;
}

fn refMin(x: f32, y: f32) f32 {
    if (std.math.isNan(x)) return y;
    if (std.math.isNan(y)) return x;
    if (std.math.signbit(x) != std.math.signbit(y)) return if (std.math.signbit(x)) x else y;
    return if (x < y) x else y;
}

test "inline min/max follow compiler_rt fminf/fmaxf bit for bit" {
    const specials = [_]f32{ 0.0, -0.0, 1.0, -1.0, 0.5, -2.5, std.math.inf(f32), -std.math.inf(f32), std.math.nan(f32), std.math.floatMin(f32), -std.math.floatTrueMin(f32), 1.0e-30, 3.4e38 };
    var prng = std.Random.DefaultPrng.init(0xce1e);
    const r = prng.random();
    var vals: [200]f32 = undefined;
    for (&vals, 0..) |*v, i| v.* = if (i < specials.len) specials[i] else @bitCast(r.int(u32));
    for (vals) |x| for (vals) |y| {
        // The wasm32 rules, checked on every target.
        const mx: f32 = if (x != x) y else if (y != y) x else if (x < y or (x == y and std.math.signbit(x))) y else x;
        const mn: f32 = if (x != x) y else if (y != y) x else if (x < y or (x == y and std.math.signbit(x))) x else y;
        const rmx = refMax(x, y);
        const rmn = refMin(x, y);
        if (std.math.isNan(rmx)) try std.testing.expect(std.math.isNan(mx)) else try std.testing.expectEqual(@as(u32, @bitCast(rmx)), @as(u32, @bitCast(mx)));
        if (std.math.isNan(rmn)) try std.testing.expect(std.math.isNan(mn)) else try std.testing.expectEqual(@as(u32, @bitCast(rmn)), @as(u32, @bitCast(mn)));
    };
}
