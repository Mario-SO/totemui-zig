//! The string ids of items, as widget ids and as memory.
//!
//! An item that takes its widget id from its own id keeps the focus, a press and its state when the
//! list around it is sorted or changes. What has to outlive the frame is a hash, because an app may
//! build its ids anew on every one.
const std = @import("std");

pub fn hash(id: []const u8) u64 {
    return std.hash.Wyhash.hash(0, id);
}

/// `Options.id_extra` for an item.
pub fn extra(id: []const u8) usize {
    return @truncate(hash(id));
}

/// `Options.id_extra` for what belongs to two items, such as a cell to its row and its column.
pub fn both(first: []const u8, second: []const u8) usize {
    return within(first, hash(second));
}

/// `Options.id_extra` for a numbered part of an item.
pub fn within(id: []const u8, place: u64) usize {
    return @truncate(std.hash.Wyhash.hash(hash(id), std.mem.asBytes(&place)));
}

test "the parts of items differ from each other" {
    try std.testing.expect(both("a", "b") != both("b", "a"));
    try std.testing.expect(both("ab", "c") != both("a", "bc"));
    try std.testing.expect(within("a", 0) != within("a", 1));
    try std.testing.expect(within("a", 0) != extra("a"));
}
