const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;
const Status = totemui.signals.text_input.Status;

/// A control with regions that come and go around it.
const Scene = struct {
    var above = false;
    var leading = false;
    var below = false;
    var gain: f64 = 50;
    var buffer: [16]u8 = undefined;
    var selection: totemui.signals.text_input.Selection = .{};
    /// What the region above the input was told.
    var seen: ?Status = null;

    fn frame() !dvui.App.Result {
        const column = totemui.kit.layout.column(@src(), .{ .gap = 20 }, .{});
        defer column.deinit();
        selection = totemui.textInput(@src(), .{
            .label = "Name",
            .value = .{ .buffer = &buffer },
            .regions = .{
                .above = if (above) .plain(status) else null,
                .leading = if (leading) .plain(note(totemui.signals.text_input.Reading)) else null,
                .below = if (below) .plain(note(totemui.signals.text_input.Reading)) else null,
            },
        }, .{ .tag = "input" }).selection;
        _ = totemui.fader(@src(), .{
            .label = "GAIN",
            .value = &gain,
            .regions = .{
                .above = if (above) .plain(note(totemui.signals.fader.Reading)) else null,
                .leading = if (leading) .plain(note(totemui.signals.fader.Reading)) else null,
                .below = if (below) .plain(note(totemui.signals.fader.Reading)) else null,
            },
        }, .{ .tag = "gain" });
        return .ok;
    }

    fn status(reading: totemui.signals.text_input.Reading) void {
        seen = reading.status;
        totemui.label(@src(), .{ .text = "ABOVE" }, .{});
    }

    fn note(comptime Reading: type) fn (Reading) void {
        return struct {
            fn draw(_: Reading) void {
                totemui.label(@src(), .{ .text = "NOTE" }, .{});
            }
        }.draw;
    }

    fn start() !dvui.testing {
        above = false;
        leading = false;
        below = false;
        gain = 50;
        buffer = @splat(0);
        @memcpy(buffer[0..5], "TOTEM");
        seen = null;
        const stage = try support.open();
        try support.settle(frame);
        return stage;
    }
};

test "a control keeps the keyboard and the caret when a region appears" {
    var stage = try Scene.start();
    defer stage.deinit();
    try support.focus("input", Scene.frame);
    try support.tap(.home, Scene.frame);
    for (0..2) |_| try support.tap(.right, Scene.frame);
    try std.testing.expectEqual(2, Scene.selection.start);
    for ([_]*bool{ &Scene.below, &Scene.above, &Scene.leading, &Scene.below, &Scene.leading, &Scene.above }) |region| {
        region.* = !region.*;
        _ = try support.step(Scene.frame);
        try dvui.testing.expectFocused("input");
        try std.testing.expectEqual(2, Scene.selection.start);
        try std.testing.expect(Scene.selection.empty());
    }
}

test "a drag goes on when a region appears" {
    var stage = try Scene.start();
    defer stage.deinit();
    try support.moveTo("gain", 45, 10);
    try support.press();
    _ = try support.step(Scene.frame);
    try std.testing.expectEqual(25, Scene.gain);
    Scene.below = true;
    for (0..2) |_| _ = try support.step(Scene.frame);
    try support.moveTo("gain", 135, 10);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqual(75, Scene.gain);
    try support.release();
    _ = try support.step(Scene.frame);
}

test "the regions ahead of an input see its status" {
    var stage = try Scene.start();
    defer stage.deinit();
    Scene.above = true;
    try support.settle(Scene.frame);
    try std.testing.expectEqual(.ready, Scene.seen.?);
    try support.focus("input", Scene.frame);
    try support.tap(.end, Scene.frame);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqual(.draft, Scene.seen.?);
}
