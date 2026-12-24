//! Playhead, TimeAxis and EventLanes: their sizes, and where a playhead lands on the lanes.
const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;
const layout = totemui.kit.layout;

const Scene = struct {
    var at: f64 = 24;
    var playheads: usize = 0;

    const tracks = [_]totemui.readouts.event_lanes.Track{
        .{ .id = "kick", .label = "KCK", .events = &.{.{ .time = 4, .shape = .square }} },
        .{ .id = "hat", .label = "HAT", .events = &.{} },
    };

    fn frame() !dvui.App.Result {
        playheads = 0;
        const column = layout.column(@src(), .{}, .{});
        defer column.deinit();
        totemui.playhead(@src(), .{}, .{ .tag = "checker" });
        totemui.playhead(@src(), .{ .treatment = .overlay }, .{ .tag = "overlay" });
        totemui.playhead(@src(), .{ .treatment = .overlay, .height = 33, .om = .{ .now = false } }, .{ .tag = "short" });
        totemui.timeAxis(@src(), .{ .elapsed = 24, .span = 60, .ticks = .major }, .{ .tag = "axis" });
        totemui.eventLanes(@src(), .{
            .tracks = &tracks,
            .window = .{ .start = 0, .end = 60 },
            .om = .{ .playhead = .{ .with = .{ .at = at, .regions = .{ .below = .plain(count) } } } },
        }, .{ .tag = "lanes" });
        return .ok;
    }

    fn count(_: totemui.readouts.playhead.Reading) void {
        playheads += 1;
    }
};

fn expectSize(tag: []const u8, w: f32, h: f32) !void {
    try std.testing.expectEqual(dvui.Size{ .w = w, .h = h }, try support.sizeOf(tag));
}

test "timeline readouts have the size of their React originals" {
    var stage = try support.open();
    defer stage.deinit();
    try support.settle(Scene.frame);
    try expectSize("checker", 144, 56);
    try expectSize("overlay", 56, 80);
    try expectSize("short", 56, 33);
    try std.testing.expectEqual(180, (try support.sizeOf("axis")).w);
    try expectSize("lanes", 174, 40);
}

test "a playhead outside the window does not show" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.at = 60;
    try support.settle(Scene.frame);
    try std.testing.expectEqual(1, Scene.playheads);
    Scene.at = 60.5;
    try support.settle(Scene.frame);
    try std.testing.expectEqual(0, Scene.playheads);
}
