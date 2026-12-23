//! A row of items that Tab enters once, and arrow keys walk through. An item is any struct with an
//! `id` and a `disabled` flag.
const std = @import("std");

pub const Move = enum { back, forward, start, end };

pub fn find(items: anytype, id: []const u8) ?usize {
    for (items, 0..) |item, i| if (std.mem.eql(u8, item.id, id)) return i;
    return null;
}

/// Tab reaches the selected item, or the first one that can be chosen.
pub fn stop(items: anytype, selected: []const u8) ?usize {
    if (find(items, selected)) |i| if (!items[i].disabled) return i;
    return first(items);
}

pub fn first(items: anytype) ?usize {
    for (items, 0..) |item, i| if (!item.disabled) return i;
    return null;
}

pub fn last(items: anytype) ?usize {
    var i = items.len;
    while (i > 0) {
        i -= 1;
        if (!items[i].disabled) return i;
    }
    return null;
}

/// Where a move leads, skipping disabled items and wrapping at the ends.
pub fn neighbor(items: anytype, index: usize, move: Move) ?usize {
    const count = items.len;
    var next, const step = switch (move) {
        .back => .{ index + count - 1, count - 1 },
        .forward => .{ index + 1, 1 },
        .start => return first(items),
        .end => return last(items),
    };
    for (0..count) |_| {
        if (!items[next % count].disabled) return next % count;
        next += step;
    }
    return null;
}

test "navigation wraps and skips disabled items" {
    const Item = struct { id: []const u8, disabled: bool = false };
    const items: []const Item = &.{ .{ .id = "a" }, .{ .id = "b", .disabled = true }, .{ .id = "c" } };
    try std.testing.expectEqual(2, neighbor(items, 0, .forward).?);
    try std.testing.expectEqual(2, neighbor(items, 0, .back).?);
    try std.testing.expectEqual(0, neighbor(items, 2, .forward).?);
    try std.testing.expectEqual(0, neighbor(items, 2, .start).?);
    try std.testing.expectEqual(2, neighbor(items, 0, .end).?);
    try std.testing.expectEqual(0, stop(items, "b").?);
    try std.testing.expectEqual(2, stop(items, "c").?);
    const none: []const Item = &.{};
    try std.testing.expectEqual(null, stop(none, "a"));
}
