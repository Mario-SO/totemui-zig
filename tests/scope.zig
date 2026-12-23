const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;
const scope = totemui.readouts.scope;

const Scene = struct {
    const blips = [_]scope.Blip{
        .{ .id = "a", .point = .{ .x = 0, .y = 0 }, .kind = .dot },
        .{ .id = "b", .label = "Bravo", .point = .{ .x = 32, .y = 32 }, .kind = .plus, .tag = "BRAVO" },
        // On top of the first one, and so in front of it.
        .{ .id = "c", .point = .{ .x = 0, .y = 0 }, .kind = .cross },
    };
    var sweep: scope.Sweep = .off;
    var angle: ?f64 = null;
    var selection: ?[]const u8 = "a";
    var size: f64 = 256;
    var reading: ?scope.Reading = null;
    var placed: ?struct { u31, i32, i32 } = null;
    var pressed: usize = 0;

    fn frame() !dvui.App.Result {
        totemui.scope(@src(), .{
            .blips = &blips,
            .sweep = sweep,
            .angle = angle,
            .size = size,
            .selection = &selection,
            .overlay = .plain(drawOverlay),
            .om = .{ .tags = true, .caption = .on },
            .regions = .{ .below = .plain(keep) },
        }, .{ .tag = "scope" });
        return .ok;
    }

    fn keep(now: scope.Reading) void {
        reading = now;
    }

    fn drawOverlay(plot: scope.Plot) void {
        const at = plot.project(.{ .x = 32, .y = 32 });
        placed = .{ plot.size, at.x, at.y };
        // A decorative overlay leaves the pointer alone.
        if (totemui.button(@src(), .{ .action = "OVER" }, .{ .tag = "over" }).clicked != null) pressed += 1;
    }

    fn start() !dvui.testing {
        sweep = .off;
        angle = null;
        selection = "a";
        size = 256;
        pressed = 0;
        const stage = try support.open();
        try support.settle(frame);
        return stage;
    }
};

test "blips are buttons, and the one on top is clicked" {
    var stage = try Scene.start();
    defer stage.deinit();
    try std.testing.expectEqual(256, (try support.sizeOf("scope")).w);
    try support.moveTo("scope", 192, 64);
    try dvui.testing.click(.left);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqualStrings("b", Scene.selection.?);
    try std.testing.expectEqualStrings("b", Scene.reading.?.selected.?);
    try support.moveTo("scope", 128, 128);
    try dvui.testing.click(.left);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqualStrings("c", Scene.selection.?);
    // The tag of a blip is a part of its button: it ends 7px to the left of the blip.
    try support.moveTo("scope", 150, 62);
    try dvui.testing.click(.left);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqualStrings("b", Scene.selection.?);
    // Tab goes on to the next blip, and Enter picks it.
    try support.tap(.tab, Scene.frame);
    try std.testing.expectEqualStrings("b", Scene.selection.?);
    try support.tap(.enter, Scene.frame);
    try std.testing.expectEqualStrings("c", Scene.selection.?);
}

test "an overlay shares the projection and ignores the pointer" {
    var stage = try Scene.start();
    defer stage.deinit();
    try std.testing.expectEqual(.{ 256, 192, 64 }, Scene.placed.?);
    try support.click("over", Scene.frame);
    try std.testing.expectEqual(0, Scene.pressed);
}

test "the sweep turns, rests for reduced motion, and obeys an angle" {
    var stage = try Scene.start();
    defer stage.deinit();
    Scene.sweep = .scanning;
    for (0..12) |_| _ = try support.step(Scene.frame);
    // A turn takes six seconds, and the harness advances 100ms per frame.
    try std.testing.expectApproxEqAbs(64, Scene.reading.?.angle, 6);

    dvui.reduce_motion = true;
    defer dvui.reduce_motion = false;
    _ = try support.step(Scene.frame);
    const stopped = Scene.reading.?.angle;
    try support.settle(Scene.frame);
    try std.testing.expectEqual(null, try support.step(Scene.frame));
    try std.testing.expectEqual(stopped, Scene.reading.?.angle);

    Scene.angle = 90;
    _ = try support.step(Scene.frame);
    try std.testing.expectEqual(90, Scene.reading.?.angle);
    Scene.angle = null;
    Scene.sweep = .still;
    _ = try support.step(Scene.frame);
    try std.testing.expectEqual(45, Scene.reading.?.angle);
}
