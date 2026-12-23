const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;

const Scene = struct {
    var saves: usize = 0;
    var steps: usize = 0;
    var gain: f64 = 50;
    var enabled = true;

    fn frame() !dvui.App.Result {
        _ = totemui.fader(@src(), .{ .label = "GAIN", .value = &gain }, .{ .tag = "gain" });
        if (totemui.shortcut("Shift+K", .{ .when = enabled })) saves += 1;
        if (totemui.shortcut("ArrowRight", .{})) steps += 1;
        return .ok;
    }
};

test "a chord needs its modifiers, and can be switched off" {
    var stage = try support.open();
    defer stage.deinit();
    try support.settle(Scene.frame);
    try support.tap(.k, Scene.frame);
    try std.testing.expectEqual(0, Scene.saves);
    try support.hold(.k, .lshift);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqual(1, Scene.saves);

    Scene.enabled = false;
    try support.hold(.k, .lshift);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqual(1, Scene.saves);
}

test "a focused control keeps the keys it uses" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.gain = 50;
    Scene.steps = 0;
    try support.settle(Scene.frame);
    try support.tap(.right, Scene.frame);
    try std.testing.expectEqual(1, Scene.steps);
    try std.testing.expectEqual(50, Scene.gain);

    try support.focus("gain", Scene.frame);
    try support.tap(.right, Scene.frame);
    try std.testing.expectEqual(1, Scene.steps);
    try std.testing.expectEqual(51, Scene.gain);
}
