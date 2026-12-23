//! What happens when a caller breaks a component's contract.
//!
//! totemui-react throws a RangeError. Here the maths in `range`, `position`, `timeline` and
//! `trace` returns an error, so that it can be tested and reused. A component turns that error
//! into a panic with a readable message: a step that does not divide its range is a mistake in the
//! program, not a condition to handle on every frame.
const std = @import("std");

/// Return the payload, or panic with the component's name and the broken rule.
pub fn check(comptime component: []const u8, result: anytype) @typeInfo(@TypeOf(result)).error_union.payload {
    return result catch |err| fail(component, message(err));
}

pub fn require(comptime component: []const u8, ok: bool, comptime rule: []const u8) void {
    if (!ok) fail(component, rule);
}

fn fail(comptime component: []const u8, rule: []const u8) noreturn {
    std.debug.panic("totemui.{s}: {s}", .{ component, rule });
}

fn message(err: anyerror) []const u8 {
    return switch (err) {
        error.InvalidSetting => "expected finite min < max and a positive step that divides the range",
        error.InvalidBounds => "expected finite bounds with min < max",
        error.InvalidCurve => "a log curve requires min > 0",
        error.InvalidWindow => "expected a finite time and a positive time window",
        error.NotFinite => "expected a finite number",
        else => @errorName(err),
    };
}
