const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;

const Fader = struct {
    var gain: f64 = 50;
    var commits: std.ArrayList(totemui.Commit(f64)) = .empty;
    var orientation: totemui.Orientation = .horizontal;
    var wheel = false;
    var disabled = false;

    fn frame() !dvui.App.Result {
        const result = totemui.fader(@src(), .{
            .label = "GAIN",
            .value = &gain,
            .default_value = 50,
            .orientation = orientation,
            .wheel = wheel,
            .disabled = disabled,
        }, .{ .tag = "gain" });
        if (result.commit) |commit| try commits.append(std.testing.allocator, commit);
        return .ok;
    }

    fn start() !dvui.testing {
        gain = 50;
        orientation = .horizontal;
        wheel = false;
        disabled = false;
        const stage = try support.open();
        try support.settle(frame);
        return stage;
    }

    fn finish(stage: *dvui.testing) void {
        commits.deinit(std.testing.allocator);
        commits = .empty;
        stage.deinit();
    }

    fn expectCommits(expected: []const totemui.Commit(f64)) !void {
        try std.testing.expectEqualSlices(totemui.Commit(f64), expected, commits.items);
    }
};

test "a drag follows the pointer and commits when it ends" {
    var stage = try Fader.start();
    defer Fader.finish(&stage);
    try support.moveTo("gain", 45, 10);
    try support.press();
    _ = try support.step(Fader.frame);
    try std.testing.expectEqual(25, Fader.gain);
    try support.moveTo("gain", 135, 10);
    _ = try support.step(Fader.frame);
    try std.testing.expectEqual(75, Fader.gain);
    // Far past the end, and off the control.
    try support.moveTo("gain", 900, 300);
    _ = try support.step(Fader.frame);
    try std.testing.expectEqual(100, Fader.gain);
    try Fader.expectCommits(&.{});
    try support.release();
    _ = try support.step(Fader.frame);
    try Fader.expectCommits(&.{.{ .value = 100, .source = .pointer }});
}

test "Escape restores the value in the middle of a drag" {
    var stage = try Fader.start();
    defer Fader.finish(&stage);
    try support.moveTo("gain", 0, 10);
    try support.press();
    _ = try support.step(Fader.frame);
    try std.testing.expectEqual(0, Fader.gain);
    try support.tap(.escape, Fader.frame);
    try std.testing.expectEqual(50, Fader.gain);
    // The rest of the drag does nothing.
    try support.moveTo("gain", 180, 10);
    try support.release();
    _ = try support.step(Fader.frame);
    try std.testing.expectEqual(50, Fader.gain);
    try Fader.expectCommits(&.{});
}

test "Shift drags a tenth as far, from where the handle is" {
    var stage = try Fader.start();
    defer Fader.finish(&stage);
    try support.hold(.left_shift, .lshift);
    try support.moveTo("gain", 20, 10);
    try support.press();
    _ = try support.step(Fader.frame);
    try std.testing.expectEqual(50, Fader.gain);
    try support.moveTo("gain", 110, 10);
    _ = try support.step(Fader.frame);
    try std.testing.expectEqual(55, Fader.gain);
    try support.release();
    _ = try support.step(Fader.frame);
}

test "a double click returns to the default" {
    var stage = try Fader.start();
    defer Fader.finish(&stage);
    try support.moveTo("gain", 18, 10);
    try dvui.testing.click(.left);
    _ = try support.step(Fader.frame);
    try std.testing.expectEqual(10, Fader.gain);
    try dvui.testing.click(.left);
    _ = try support.step(Fader.frame);
    try std.testing.expectEqual(50, Fader.gain);
}

test "a held key is one edit" {
    var stage = try Fader.start();
    defer Fader.finish(&stage);
    try support.focus("gain", Fader.frame);
    for (0..3) |_| {
        try support.hold(.right, .none);
        _ = try support.step(Fader.frame);
    }
    try std.testing.expectEqual(53, Fader.gain);
    try Fader.expectCommits(&.{});
    try support.letGo(.right);
    _ = try support.step(Fader.frame);
    try Fader.expectCommits(&.{.{ .value = 53, .source = .keyboard }});

    try support.tap(.page_down, Fader.frame);
    try std.testing.expectEqual(43, Fader.gain);
    try support.tap(.end, Fader.frame);
    try std.testing.expectEqual(100, Fader.gain);
    try support.tap(.delete, Fader.frame);
    try std.testing.expectEqual(50, Fader.gain);
}

test "scrolling moves the value only when it is asked to" {
    var stage = try Fader.start();
    defer Fader.finish(&stage);
    try dvui.testing.moveTo("gain");
    // A step for every 30 pixels.
    _ = try stage.window.addEventMouseWheel(65, .vertical, null);
    _ = try support.step(Fader.frame);
    try std.testing.expectEqual(50, Fader.gain);

    Fader.wheel = true;
    _ = try support.step(Fader.frame);
    _ = try stage.window.addEventMouseWheel(65, .vertical, null);
    _ = try support.step(Fader.frame);
    try std.testing.expectEqual(52, Fader.gain);
    // A pause settles it.
    for (0..4) |_| _ = try support.step(Fader.frame);
    try Fader.expectCommits(&.{.{ .value = 52, .source = .wheel }});
}

test "a vertical fader rises" {
    var stage = try Fader.start();
    defer Fader.finish(&stage);
    Fader.orientation = .vertical;
    try support.settle(Fader.frame);
    try support.moveTo("gain", 10, 0);
    try dvui.testing.click(.left);
    _ = try support.step(Fader.frame);
    try std.testing.expectEqual(100, Fader.gain);
}

test "a disabled fader cannot be moved" {
    var stage = try Fader.start();
    defer Fader.finish(&stage);
    Fader.disabled = true;
    try support.settle(Fader.frame);
    try support.click("gain", Fader.frame);
    try support.moveTo("gain", 0, 10);
    _ = try support.step(Fader.frame);
    try std.testing.expectEqual(50, Fader.gain);
}

test "disabling cuts an edit short, whatever made it" {
    var stage = try Fader.start();
    defer Fader.finish(&stage);
    try support.focus("gain", Fader.frame);
    try support.hold(.right, .none);
    _ = try support.step(Fader.frame);
    try std.testing.expectEqual(51, Fader.gain);
    Fader.disabled = true;
    for (0..2) |_| _ = try support.step(Fader.frame);
    try std.testing.expectEqual(50, Fader.gain);

    Fader.disabled = false;
    Fader.wheel = true;
    try dvui.testing.moveTo("gain");
    _ = try support.step(Fader.frame);
    _ = try stage.window.addEventMouseWheel(65, .vertical, null);
    _ = try support.step(Fader.frame);
    try std.testing.expectEqual(52, Fader.gain);
    Fader.disabled = true;
    for (0..4) |_| _ = try support.step(Fader.frame);
    try std.testing.expectEqual(50, Fader.gain);
    try Fader.expectCommits(&.{});
}
