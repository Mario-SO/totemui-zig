const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;

const Scene = struct {
    var clock: totemui.Clock = .init(.fps60);
    var clicks: usize = 0;
    var interactive = true;

    fn frame() !dvui.App.Result {
        const field = totemui.parallax(@src(), .{ .clock = &clock, .travel = 4 }, .{
            .tag = "field",
            .min_size_content = .{ .w = 201, .h = 101 },
        });
        defer field.deinit();
        const layer = totemui.layer(@src(), .{ .depth = 1, .interactive = interactive }, .{});
        defer layer.deinit();
        if (totemui.button(@src(), .{ .action = "GO" }, .{ .tag = "go" }).clicked != null) clicks += 1;
        return .ok;
    }
};

test "a layer moves by whole pixels, and returns when the pointer leaves" {
    var stage = try support.open();
    defer stage.deinit();
    try support.settle(Scene.frame);
    const rest = (try dvui.testing.tagGet("go")).rect;
    try support.moveTo("field", 200, 50);
    for (0..3) |_| _ = try support.step(Scene.frame);
    const moved = (try dvui.testing.tagGet("go")).rect;
    try std.testing.expectEqual(4 * dvui.windowNaturalScale(), moved.x - rest.x);
    try std.testing.expectEqual(0, moved.y - rest.y);

    try support.moveTo("field", 600, 500);
    for (0..3) |_| _ = try support.step(Scene.frame);
    try std.testing.expectEqual(rest, (try dvui.testing.tagGet("go")).rect);
}

test "a decorative layer ignores the pointer" {
    var stage = try support.open();
    defer stage.deinit();
    defer Scene.interactive = true;
    Scene.clicks = 0;
    try support.settle(Scene.frame);
    try support.click("go", Scene.frame);
    try std.testing.expectEqual(1, Scene.clicks);
    Scene.interactive = false;
    try support.click("go", Scene.frame);
    try std.testing.expectEqual(1, Scene.clicks);
}
