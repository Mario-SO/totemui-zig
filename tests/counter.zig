const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;

const Scene = struct {
    var remaining: ?totemui.readouts.counter.Reading = null;

    fn note(reading: totemui.readouts.counter.Reading) void {
        remaining = reading;
    }

    fn frame() !dvui.App.Result {
        const column = totemui.kit.layout.column(@src(), .{}, .{});
        defer column.deinit();
        totemui.counter(@src(), .{ .current = 700, .total = 1000 }, .{ .tag = "short" });
        totemui.counter(@src(), .{ .current = 700, .total = 1000, .om = .{ .remaining = .on } }, .{ .tag = "inline" });
        totemui.counter(@src(), .{
            .current = 700,
            .total = 1000,
            .layout = .stacked,
            .om = .{ .remaining = .on },
        }, .{ .tag = "stacked" });
        totemui.counter(@src(), .{
            .current = 1,
            .total = 1,
            .om = .{ .remaining = .{ .custom = .plain(note) } },
        }, .{ .tag = "custom" });
        return .ok;
    }
};

test "a counter has the size of its React original in both layouts" {
    var stage = try support.open();
    defer stage.deinit();
    try support.settle(Scene.frame);
    try std.testing.expectEqual(dvui.Size{ .w = 76, .h = 13 }, try support.sizeOf("short"));
    try std.testing.expectEqual(dvui.Size{ .w = 192, .h = 13 }, try support.sizeOf("inline"));
    try std.testing.expectEqual(dvui.Size{ .w = 104, .h = 44 }, try support.sizeOf("stacked"));
    // A region that draws nothing takes no room, not even a gap.
    try std.testing.expectEqual(dvui.Size{ .w = 36, .h = 13 }, try support.sizeOf("custom"));
    try std.testing.expectEqual(0, Scene.remaining.?.remaining);
}
