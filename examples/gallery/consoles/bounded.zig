//! Lists and lines of text with a limit, so that a simulation is a plain value: easy to copy, to
//! compare and to reset.
const std = @import("std");

/// The last `limit` items, oldest first.
pub fn Recent(comptime T: type, comptime limit: usize) type {
    return struct {
        buffer: [limit]T = undefined,
        len: usize = 0,

        const Self = @This();

        pub fn of(seed: []const T) Self {
            var list: Self = .{};
            for (seed) |item| list.push(item);
            return list;
        }

        pub fn items(list: *const Self) []const T {
            return list.buffer[0..list.len];
        }

        /// The newest items, at most `count` of them.
        pub fn tail(list: *const Self, count: usize) []const T {
            return list.buffer[list.len - @min(count, list.len) .. list.len];
        }

        pub fn last(list: *const Self) ?T {
            return if (list.len == 0) null else list.buffer[list.len - 1];
        }

        /// Add an item. A full list forgets its oldest one.
        pub fn push(list: *Self, item: T) void {
            if (list.len == limit) list.drop(1);
            list.buffer[list.len] = item;
            list.len += 1;
        }

        /// Forget the oldest items.
        pub fn drop(list: *Self, count: usize) void {
            const kept = list.len - @min(count, list.len);
            std.mem.copyForwards(T, list.buffer[0..kept], list.buffer[list.len - kept .. list.len]);
            list.len = kept;
        }
    };
}

/// A line of text. What does not fit is cut off.
pub fn Line(comptime limit: usize) type {
    return struct {
        buffer: [limit]u8 = @splat(0),
        len: usize = 0,

        const Self = @This();

        pub fn of(comptime string: []const u8) Self {
            return .print(string, .{});
        }

        pub fn print(comptime format: []const u8, arguments: anytype) Self {
            var line: Self = .{};
            var writer: std.Io.Writer = .fixed(&line.buffer);
            writer.print(format, arguments) catch {};
            line.len = writer.end;
            return line;
        }

        pub fn text(line: *const Self) []const u8 {
            return line.buffer[0..line.len];
        }
    };
}

test "a full list forgets its oldest item" {
    var list: Recent(u8, 3) = .of(&.{ 1, 2, 3 });
    list.push(4);
    try std.testing.expectEqualSlices(u8, &.{ 2, 3, 4 }, list.items());
    try std.testing.expectEqualSlices(u8, &.{ 3, 4 }, list.tail(2));
    list.drop(2);
    try std.testing.expectEqualSlices(u8, &.{4}, list.items());
    list.drop(9);
    try std.testing.expectEqual(null, list.last());
}

test "a line cuts off what does not fit" {
    try std.testing.expectEqualStrings("FL340", Line(8).print("FL{d}", .{340}).text());
    try std.testing.expectEqualStrings("TX4", Line(3).of("TX41").text());
}
