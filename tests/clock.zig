const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;

const Scene = struct {
    var clock: totemui.Clock = .init(.fps15);
    var moving = true;
    var travelled: f64 = 0;

    fn frame() !dvui.App.Result {
        if (moving) {
            const first = clock.tick(.motion);
            // Everyone who asks in a frame gets the same answer.
            try std.testing.expectEqual(first, clock.tick(.motion));
            travelled += first;
        }
        return .ok;
    }
};

test "a clock advances in whole steps, and sleeps when nobody asks" {
    var stage = try support.open();
    defer stage.deinit();
    // The harness advances 100ms per frame.
    for (0..11) |_| _ = try support.step(Scene.frame);
    try std.testing.expectApproxEqAbs(1000, Scene.travelled, 70);
    const steps = Scene.travelled / (1000.0 / 15.0);
    try std.testing.expectApproxEqAbs(@round(steps), steps, 1e-6);

    Scene.moving = false;
    _ = try support.step(Scene.frame);
    try std.testing.expectEqual(null, try support.step(Scene.frame));
}
