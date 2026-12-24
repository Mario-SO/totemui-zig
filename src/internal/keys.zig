//! The navigation keys of a slider, which are those of a range input in a browser.
const std = @import("std");
const dvui = @import("dvui");
const range = @import("range.zig");
const types = @import("../types.zig");

/// Where a key takes the value: some steps away, or to an end of its travel.
pub const Move = union(enum) {
    by: f64,
    start,
    end,

    /// The value after the move. It keeps to the steps inside the range.
    pub fn from(move: Move, value: f64, min: f64, max: f64, step: f64, curve: types.Curve) range.Error!f64 {
        return switch (move) {
            .by => |count| range.nudge(value, count, min, max, step, curve),
            .start => min,
            .end => max,
        };
    }
};

/// Whether a key comes without a modifier that would make it a shortcut. Shift is not one.
pub fn plain(key: dvui.Event.Key) bool {
    return !key.mod.control() and !key.mod.command() and !key.mod.alt();
}

/// Null for keys that a slider leaves alone. `page` is how many steps a page takes.
pub fn slide(key: dvui.Event.Key, page: f64) ?Move {
    if (!plain(key)) return null;
    return switch (key.code) {
        .left, .down => .{ .by = -1 },
        .right, .up => .{ .by = 1 },
        .page_down => .{ .by = -page },
        .page_up => .{ .by = page },
        .home => .start,
        .end => .end,
        else => null,
    };
}

/// A page is a tenth of the travel, and at least a step.
pub fn pageOf(min: f64, max: f64, step: f64) f64 {
    return @max(1, range.round((max - min) / step / 10));
}

test "keys move by steps, pages and to the ends" {
    const press = struct {
        fn key(code: dvui.enums.Key, mod: dvui.enums.Mod) dvui.Event.Key {
            return .{ .code = code, .action = .down, .mod = mod };
        }
    };
    const page = pageOf(0, 60, 1);
    try std.testing.expectEqual(6, page);
    try std.testing.expectEqual(1, pageOf(0, 4, 1));
    try std.testing.expectEqual(25, try slide(press.key(.up, .none), page).?.from(24, 0, 60, 1, .linear));
    try std.testing.expectEqual(18, try slide(press.key(.page_down, .none), page).?.from(24, 0, 60, 1, .linear));
    try std.testing.expectEqual(60, try slide(press.key(.end, .none), page).?.from(24, 0, 60, 1, .linear));
    try std.testing.expectEqual(null, slide(press.key(.right, .lcontrol), page));
    try std.testing.expectEqual(null, slide(press.key(.a, .none), page));
    try std.testing.expect(plain(press.key(.right, .lshift)) and !plain(press.key(.right, .lalt)));
}
