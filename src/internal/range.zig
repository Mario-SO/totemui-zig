//! Values that move by steps along a travel.
const std = @import("std");
const types = @import("../types.zig");

const Curve = types.Curve;

pub const Error = error{ InvalidSetting, InvalidCurve, NotFinite };

/// Fine adjustment: the pointer moves a control at a tenth of its usual rate while Shift is held.
pub const fine = 0.1;

/// Round to the nearest whole number, with halves going up. Zig's `@round` sends them away from
/// zero, which would put a symmetric drawing one pixel off on its negative side.
pub fn round(value: f64) f64 {
    return @floor(value + 0.5);
}

/// The nearest step inside the range.
pub fn setting(value: f64, min: f64, max: f64, step: f64) Error!f64 {
    const count = (max - min) / step;
    const tolerance = @min(1e-7, 8 * std.math.floatEps(f64) * count);
    if (!(min < max and step > 0 and std.math.isFinite(count) and round(count) >= 1) or
        @abs(count - round(count)) > tolerance) return error.InvalidSetting;
    if (!std.math.isFinite(value)) return error.NotFinite;
    const index = round((value - min) / step + tolerance);
    if (index <= 0) return min;
    if (index >= round(count)) return max;
    return precise(min + step * index);
}

/// Drop the last digits, where 0.1 + 0.2 keeps its error.
pub fn precise(value: f64) f64 {
    var buffer: [40]u8 = undefined;
    const digits = std.fmt.bufPrint(&buffer, "{e:.14}", .{value}) catch return value;
    return std.fmt.parseFloat(f64, digits) catch value;
}

/// Where a value sits along its travel, from 0 to 1.
pub fn toFraction(value: f64, min: f64, max: f64, curve: Curve) Error!f64 {
    switch (curve) {
        .linear => return (value - min) / (max - min),
        .log => {
            if (!(min > 0)) return error.InvalidCurve;
            return @log(value / min) / @log(max / min);
        },
    }
}

/// The unrounded value at a point along the travel.
pub fn fromFraction(fraction: f64, min: f64, max: f64, curve: Curve) Error!f64 {
    switch (curve) {
        .linear => return min + (max - min) * fraction,
        .log => {
            if (!(min > 0)) return error.InvalidCurve;
            return min * std.math.pow(f64, max / min, fraction);
        },
    }
}

/// Move by whole steps. On a log curve a step is a hundredth of the travel, so each one is the
/// same distance on screen, but never less than `step`.
pub fn nudge(value: f64, count: f64, min: f64, max: f64, step: f64, curve: Curve) Error!f64 {
    if (curve == .linear) return setting(value + count * step, min, max, step);
    const travel = std.math.clamp(try toFraction(value, min, max, curve) + count / 100, 0, 1);
    const next = try setting(try fromFraction(travel, min, max, curve), min, max, step);
    return if (next == value) setting(value + std.math.sign(count) * step, min, max, step) else next;
}

/// Lengths land on whole pixels so that ticks and dithers stay sharp.
pub fn pixels(length: f64, least: u31) Error!u31 {
    if (!std.math.isFinite(length)) return error.NotFinite;
    return @intFromFloat(std.math.clamp(round(length), least, std.math.maxInt(u16)));
}

const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;

test "a setting lands on the nearest step" {
    try expectEqual(0.3, try setting(0.1 + 0.2, 0, 1, 0.1));
    try expectEqual(50, try setting(49.6, 0, 100, 1));
    try expectEqual(0, try setting(-4, 0, 100, 1));
    try expectEqual(100, try setting(1e9, 0, 100, 1));
    try expectEqual(-0.5, try setting(-0.52, -1, 1, 0.25));
}

test "a setting rejects a step that does not divide the range" {
    try expectError(error.InvalidSetting, setting(1, 0, 100, 7));
    try expectError(error.InvalidSetting, setting(1, 100, 0, 1));
    try expectError(error.InvalidSetting, setting(1, 0, 100, 0));
    try expectError(error.NotFinite, setting(std.math.nan(f64), 0, 100, 1));
}

test "a log curve gives each octave equal room" {
    try std.testing.expectApproxEqAbs(0.5, try toFraction(200, 20, 2000, .log), 1e-12);
    try std.testing.expectApproxEqAbs(200, try fromFraction(0.5, 20, 2000, .log), 1e-9);
    try expectError(error.InvalidCurve, toFraction(1, 0, 10, .log));
}

test "a nudge always moves" {
    try expectEqual(51, try nudge(50, 1, 0, 100, 1, .linear));
    try expectEqual(21, try nudge(20, 1, 20, 20_000, 1, .log));
    try expectEqual(20, try nudge(20, -1, 20, 20_000, 1, .log));
}

test "lengths are whole pixels" {
    try expectEqual(24, try pixels(3, 24));
    try expectEqual(182, try pixels(181.5, 24));
    try expectError(error.NotFinite, pixels(std.math.inf(f64), 24));
}
