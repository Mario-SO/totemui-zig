const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;
const layout = totemui.kit.layout;
const Entry = totemui.readouts.log.Entry;

const Scene = struct {
    var buffer: [20]Entry = undefined;
    var count: usize = 3;
    var room: f32 = 600;

    fn frame() !dvui.App.Result {
        const column = layout.column(@src(), .{}, .{
            .min_size_content = .width(room),
            .max_size_content = .width(room),
            .padding = .all(4),
        });
        defer column.deinit();
        totemui.log(@src(), .{
            .label = "Decoder log",
            .entries = buffer[0..count],
            .lines = 5,
            .width = 260,
        }, .{ .tag = "log", .expand = .horizontal });
        return .ok;
    }

    fn start() !dvui.testing {
        count = 3;
        room = 600;
        for (&buffer, 0..) |*entry, i| entry.* = .{
            .id = i,
            .text = "BURST 433.920",
            .time = .{ .seconds = @floatFromInt(i) },
            .source = "RX",
        };
        const stage = try support.open();
        try support.settle(frame);
        return stage;
    }

    fn scroll() !dvui.ScrollInfo {
        return totemui.readouts.log.scrollOf((try dvui.testing.tagGet("log")).id).?;
    }

    fn wheel(stage: *dvui.testing, distance: f32) !void {
        _ = try stage.window.addEventMouseWheel(distance, .vertical, null);
        _ = try support.step(frame);
    }
};

test "a log keeps its height and follows the newest entry" {
    var stage = try Scene.start();
    defer stage.deinit();
    try std.testing.expectEqual(dvui.Size{ .w = 260, .h = 75 }, try support.sizeOf("log"));
    try std.testing.expectEqual(0, (try Scene.scroll()).viewport.y);
    Scene.count = 9;
    _ = try support.step(Scene.frame);
    try std.testing.expectEqual(dvui.Size{ .w = 260, .h = 75 }, try support.sizeOf("log"));
    try std.testing.expectEqual(4 * 15, (try Scene.scroll()).viewport.y);
}

test "scrolling up lets go of the end, and scrolling back follows again" {
    var stage = try Scene.start();
    defer stage.deinit();
    Scene.count = 9;
    try support.settle(Scene.frame);
    try dvui.testing.moveTo("log");
    try Scene.wheel(&stage, 30);
    try std.testing.expectEqual(30, (try Scene.scroll()).viewport.y);
    Scene.count = 12;
    try support.settle(Scene.frame);
    try std.testing.expectEqual(30, (try Scene.scroll()).viewport.y);
    try Scene.wheel(&stage, -500);
    try support.settle(Scene.frame);
    try std.testing.expectEqual(7 * 15, (try Scene.scroll()).viewport.y);
    Scene.count = 13;
    _ = try support.step(Scene.frame);
    try std.testing.expectEqual(8 * 15, (try Scene.scroll()).viewport.y);
}

test "a focused log scrolls with the keyboard" {
    var stage = try Scene.start();
    defer stage.deinit();
    Scene.count = 20;
    try support.settle(Scene.frame);
    try support.focus("log", Scene.frame);
    try support.tap(.up, Scene.frame);
    try std.testing.expectEqual(15 * 15 - 40, (try Scene.scroll()).viewport.y);
    try support.tap(.home, Scene.frame);
    try std.testing.expectEqual(0, (try Scene.scroll()).viewport.y);
    try support.tap(.end, Scene.frame);
    try std.testing.expectEqual(15 * 15, (try Scene.scroll()).viewport.y);
    try dvui.testing.expectFocused("log");
}

test "long messages wrap, and the log shrinks in a narrower parent" {
    var stage = try Scene.start();
    defer stage.deinit();
    Scene.count = 1;
    Scene.room = 8 * 8 + 29 + 48 + 24;
    try support.settle(Scene.frame);
    try std.testing.expectEqual(dvui.Size{ .w = Scene.room, .h = 75 }, try support.sizeOf("log"));
    // `BURST` and `433.920`, in the eight characters after time, level and source.
    try std.testing.expectEqual(2 * 15, (try Scene.scroll()).virtual_size.h);
}
