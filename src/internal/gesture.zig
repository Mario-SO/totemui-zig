//! One edit from its first event to its commit.
const std = @import("std");
const types = @import("../types.zig");
const fine = @import("range.zig").fine;

/// Remembers the value an edit began with, so that Escape can restore it and a commit can tell
/// whether anything changed. Keep it with `dvui.dataGetPtrDefault`.
///
/// `Drag` is what a drag needs to remember besides, such as its `Travel` or the handle it moves. It is
/// `void` for a control that only looks at where the pointer is.
pub fn Gesture(comptime T: type, comptime Drag: type) type {
    return struct {
        edit: ?Edit = null,

        pub const Edit = struct {
            start: T,
            source: types.Source,
            /// Escape was pressed. A drag stays, without effect, until its button is released.
            cancelled: bool = false,
            drag: Drag,
        };

        const Self = @This();

        pub fn begin(gesture: *Self, value: T, source: types.Source, drag: Drag) void {
            gesture.edit = .{ .start = value, .source = source, .drag = drag };
        }

        pub fn is(gesture: *const Self, source: types.Source) bool {
            return if (gesture.edit) |edit| edit.source == source else false;
        }

        /// Whether an edit is moving the value now.
        pub fn live(gesture: *const Self) bool {
            return if (gesture.edit) |edit| !edit.cancelled else false;
        }

        /// What a drag that is moving the value remembers.
        pub fn dragging(gesture: *Self) ?*Drag {
            const edit = if (gesture.edit) |*edit| edit else return null;
            return if (edit.source == .pointer and !edit.cancelled) &edit.drag else null;
        }

        /// Restore the first value now. The rest of a drag then has no effect until its button is
        /// released. Returns whether there was an edit.
        pub fn abandon(gesture: *Self, value: *T) bool {
            const edit = if (gesture.edit) |*edit| edit else return false;
            value.* = edit.start;
            edit.cancelled = true;
            return true;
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

        /// An edit that is over at once, such as a typed value or a return to the default. `from` is
        /// the settled value until now. Does nothing without a target, or during another edit.
        pub fn set(gesture: *const Self, value: *T, from: T, to: ?T, source: types.Source) ?types.Commit(T) {
            if (gesture.edit != null) return null;
            const next = to orelse return null;
            value.* = next;
            return if (std.meta.eql(next, from)) null else .{ .value = next, .source = source };
        }
    };
}

/// The way of a drag along one axis, in pixels.
pub const Travel = struct {
    /// The pixel that stands for the start of the travel. Fine drags carry it along with the pointer.
    origin: f64 = 0,
    last: f64 = 0,

    /// Start at a pixel. With Shift held the handle stays where it is instead of jumping to the pointer.
    pub fn grab(pixel: f64, handle: f64, held: bool) Travel {
        return .{ .origin = if (held) pixel - handle else 0, .last = pixel };
    }

    /// Follow the pointer. Returns its distance along the travel, slowed while Shift is held.
    pub fn follow(travel: *Travel, pixel: f64, held: bool) f64 {
        if (held) travel.origin += (pixel - travel.last) * (1 - fine);
        travel.last = pixel;
        return pixel - travel.origin;
    }
};

test "an edit commits once, and only if the value moved" {
    var gesture: Gesture(f64, void) = .{};
    var value: f64 = 40;
    gesture.begin(value, .keyboard, {});
    try std.testing.expectEqual(null, gesture.finish(&value, false));

    gesture.begin(value, .keyboard, {});
    value = 41;
    try std.testing.expectEqual(types.Commit(f64){ .value = 41, .source = .keyboard }, gesture.finish(&value, false).?);
    try std.testing.expectEqual(null, gesture.finish(&value, false));
}

test "cancelling restores the first value" {
    var gesture: Gesture(f64, void) = .{};
    var value: f64 = 40;
    gesture.begin(value, .pointer, {});
    value = 90;
    try std.testing.expectEqual(null, gesture.finish(&value, true));
    try std.testing.expectEqual(40, value);
}

test "an abandoned drag stays, without effect" {
    var gesture: Gesture(f64, u8) = .{};
    var value: f64 = 40;
    try std.testing.expect(!gesture.abandon(&value));
    gesture.begin(value, .pointer, 7);
    try std.testing.expectEqual(7, gesture.dragging().?.*);
    value = 90;
    try std.testing.expect(gesture.abandon(&value));
    try std.testing.expectEqual(40, value);
    try std.testing.expect(gesture.is(.pointer) and !gesture.live());
    try std.testing.expectEqual(null, gesture.dragging());
    // Nothing else can start before it is over.
    try std.testing.expectEqual(null, gesture.set(&value, 40, 60, .text));
    try std.testing.expectEqual(null, gesture.finish(&value, false));
    try std.testing.expectEqual(40, value);
}

test "a value set at once commits if it is another one" {
    const gesture: Gesture(f64, void) = .{};
    var value: f64 = 40.2;
    try std.testing.expectEqual(null, gesture.set(&value, 40, null, .pointer));
    try std.testing.expectEqual(40.2, value);
    try std.testing.expectEqual(null, gesture.set(&value, 40, 40, .pointer));
    try std.testing.expectEqual(40, value);
    try std.testing.expectEqual(types.Commit(f64){ .value = 50, .source = .text }, gesture.set(&value, 40, 50, .text).?);
}

test "a fine drag moves a tenth as far" {
    var travel: Travel = .grab(100, 60, true);
    try std.testing.expectEqual(60, travel.follow(100, true));
    try std.testing.expectApproxEqAbs(65, travel.follow(150, true), 1e-9);
    // Releasing Shift continues from there, at the full rate.
    try std.testing.expectApproxEqAbs(75, travel.follow(160, false), 1e-9);
}
