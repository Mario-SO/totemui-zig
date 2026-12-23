const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;

const Scene = struct {
    var clicks: usize = 0;
    var last: ?totemui.Source = null;
    var disabled = false;

    fn frame() !dvui.App.Result {
        const result = totemui.button(@src(), .{ .action = "GO", .disabled = disabled }, .{ .tag = "go" });
        if (result.clicked) |source| {
            clicks += 1;
            last = source;
        }
        return .ok;
    }

    fn start() !dvui.testing {
        clicks = 0;
        last = null;
        disabled = false;
        const stage = try support.open();
        try support.settle(frame);
        return stage;
    }
};

test "the pointer and the keyboard both click" {
    var stage = try Scene.start();
    defer stage.deinit();
    try support.click("go", Scene.frame);
    try std.testing.expectEqual(1, Scene.clicks);
    try std.testing.expectEqual(.pointer, Scene.last.?);

    // The click also gave it focus.
    try dvui.testing.expectFocused("go");
    try support.tap(.enter, Scene.frame);
    try support.tap(.space, Scene.frame);
    try std.testing.expectEqual(3, Scene.clicks);
    try std.testing.expectEqual(.keyboard, Scene.last.?);
}

test "letting go outside does not click" {
    var stage = try Scene.start();
    defer stage.deinit();
    try dvui.testing.moveTo("go");
    try support.press();
    _ = try support.step(Scene.frame);
    try support.moveTo("go", 500, 300);
    try support.release();
    _ = try support.step(Scene.frame);
    try std.testing.expectEqual(0, Scene.clicks);
}

test "a disabled button ignores everything" {
    var stage = try Scene.start();
    defer stage.deinit();
    Scene.disabled = true;
    _ = try support.step(Scene.frame);
    try support.click("go", Scene.frame);
    try support.focus("go", Scene.frame);
    try support.tap(.enter, Scene.frame);
    try std.testing.expectEqual(0, Scene.clicks);
}
