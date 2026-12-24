//! Grid and MovementTrail: their sizes, and what they hand to regions.
const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;
const layout = totemui.kit.layout;
const Point = totemui.Point;

const Scene = struct {
    const point: Point = .{ .x = 12, .y = 5 };
    const previous: Point = .{ .x = 0, .y = 5 };
    var measured: ?totemui.readouts.grid.Reading = null;
    var latest: ?totemui.readouts.movement_trail.Reading = null;
    var replaced: usize = 0;

    fn frame() !dvui.App.Result {
        const column = layout.column(@src(), .{}, .{});
        defer column.deinit();
        totemui.grid(@src(), .{}, .{ .tag = "plain" });
        totemui.grid(@src(), .{ .size = 64, .system = .polar }, .{ .tag = "small" });
        totemui.grid(@src(), .{ .display = .coordinates, .point = point }, .{ .tag = "coordinates" });
        totemui.grid(@src(), .{ .display = .coordinates }, .{ .tag = "pointless" });
        totemui.grid(@src(), .{
            .display = .both,
            .system = .polar,
            .point = point,
            .previous = previous,
            .om = .{
                .point = true,
                .previous = true,
                .system = true,
                .quadrants = .{ .upper_right = "NE" },
                .distance = .travel,
                .trail = true,
            },
            .regions = .{ .below = .plain(measure) },
        }, .{});
        totemui.movementTrail(@src(), .{ .points = &.{} }, .{ .tag = "empty" });
        totemui.movementTrail(@src(), .{ .points = &.{point}, .om = .{ .grid = .on } }, .{});
        totemui.movementTrail(@src(), .{
            .points = &.{ previous, point },
            .path = .solid,
            .size = 90,
            .om = .{ .grid = .{ .custom = .plain(replace) }, .previous = .{ .custom = .plain(replace) } },
        }, .{ .tag = "trail" });
        return .ok;
    }

    fn measure(reading: totemui.readouts.grid.Reading) void {
        measured = reading;
    }

    fn replace(reading: totemui.readouts.movement_trail.Reading) void {
        replaced += 1;
        latest = reading;
        // Bigger than the plot, which must not grow.
        totemui.label(@src(), .{ .text = "A REPLACEMENT THAT IS FAR TOO LONG" }, .{});
    }
};

test "plots are square, and coordinates take their own room" {
    var stage = try support.open();
    defer stage.deinit();
    try support.settle(Scene.frame);
    try std.testing.expectEqual(dvui.Size.all(128), try support.sizeOf("plain"));
    try std.testing.expectEqual(dvui.Size.all(64), try support.sizeOf("small"));
    // X 12, a gap of 12 and Y 05.
    try std.testing.expectEqual(dvui.Size{ .w = 72, .h = 13 }, try support.sizeOf("coordinates"));
    try std.testing.expectEqual(dvui.Size{}, try support.sizeOf("pointless"));
    try std.testing.expectEqual(dvui.Size.all(128), try support.sizeOf("empty"));
    try std.testing.expectEqual(dvui.Size.all(90), try support.sizeOf("trail"));
}

test "regions receive what was measured" {
    var stage = try support.open();
    defer stage.deinit();
    try support.settle(Scene.frame);
    try std.testing.expectEqual(13, Scene.measured.?.radius.?);
    try std.testing.expectEqual(12, Scene.measured.?.travel.?);
    try std.testing.expect(Scene.replaced >= 2);
    try std.testing.expectEqual(Scene.point, Scene.latest.?.latest.?);
    try std.testing.expectEqual(Scene.previous, Scene.latest.?.previous.?);
}
