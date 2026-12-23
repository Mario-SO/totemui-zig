//! One edit from its first event to its commit.
const std = @import("std");
const types = @import("../types.zig");
const fine = @import("range.zig").fine;

/// Remembers the value an edit began with, so that Escape can restore it and a commit can tell
/// whether anything changed. Keep it with `dvui.dataGetPtrDefault`.
pub fn Gesture(comptime T: type) type {
    return struct {
        edit: ?Edit = null,

        pub const Edit = struct {
            start: T,
            source: types.Source,
            /// Escape was pressed. A drag stays, without effect, until its button is released.
            cancelled: bool = false,
            /// The pixel that stands for the start of the travel. Fine drags carry it along with
            /// the pointer.
            origin: f64 = 0,
            last: f64 = 0,
        };

        const Self = @This();

        pub fn begin(gesture: *Self, value: T, source: types.Source) void {
            gesture.edit = .{ .start = value, .source = source };
        }

        /// Start a drag at a pixel of the travel. With Shift held the handle stays where it is
        /// instead of jumping to the pointer.
        pub fn grab(gesture: *Self, value: T, pixel: f64, handle: f64, held: bool) void {
            gesture.edit = .{
                .start = value,
                .source = .pointer,
                .origin = if (held) pixel - handle else 0,
                .last = pixel,
            };
        }

        /// Follow the pointer. Returns its distance along the travel, slowed while Shift is held.
        pub fn follow(gesture: *Self, pixel: f64, held: bool) f64 {
            const edit = &gesture.edit.?;
            if (held) edit.origin += (pixel - edit.last) * (1 - fine);
            edit.last = pixel;
            return pixel - edit.origin;
        }

        pub fn is(gesture: *const Self, source: types.Source) bool {
            return if (gesture.edit) |edit| edit.source == source else false;
        }

        /// Whether an edit is moving the value now.
        pub fn live(gesture: *const Self) bool {
            return if (gesture.edit) |edit| !edit.cancelled else false;
        }

        /// Settle the edit. A cancelled one restores its first value; one that changed nothing
        /// reports nothing.
        pub fn finish(gesture: *Self, value: *T, cancel: bool) ?types.Commit(T) {
            const edit = gesture.edit orelse return null;
            gesture.edit = null;
            if (cancel or edit.cancelled) {
                value.* = edit.start;
                return null;
            }
            if (std.meta.eql(value.*, edit.start)) return null;
            return .{ .value = value.*, .source = edit.source };
        }
    };
}

test "an edit commits once, and only if the value moved" {
    var gesture: Gesture(f64) = .{};
    var value: f64 = 40;
    gesture.begin(value, .keyboard);
    try std.testing.expectEqual(null, gesture.finish(&value, false));

    gesture.begin(value, .keyboard);
    value = 41;
    try std.testing.expectEqual(types.Commit(f64){ .value = 41, .source = .keyboard }, gesture.finish(&value, false).?);
    try std.testing.expectEqual(null, gesture.finish(&value, false));
}

test "cancelling restores the first value" {
    var gesture: Gesture(f64) = .{};
    var value: f64 = 40;
    gesture.begin(value, .pointer);
    value = 90;
    try std.testing.expectEqual(null, gesture.finish(&value, true));
    try std.testing.expectEqual(40, value);
}

test "a fine drag moves a tenth as far" {
    var gesture: Gesture(f64) = .{};
    gesture.grab(0, 100, 60, true);
    try std.testing.expectEqual(60, gesture.follow(100, true));
    try std.testing.expectApproxEqAbs(65, gesture.follow(150, true), 1e-9);
    // Releasing Shift continues from there, at the full rate.
    try std.testing.expectApproxEqAbs(75, gesture.follow(160, false), 1e-9);
}
