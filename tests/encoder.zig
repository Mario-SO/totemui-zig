const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;

const Encoder = struct {
    var mix: f64 = 0.5;
    var commits: std.ArrayList(totemui.Commit(f64)) = .empty;
    var wheel = false;
    var disabled = false;
    var reading: totemui.signals.encoder.Reading = undefined;

    fn frame() !dvui.App.Result {
        const result = totemui.encoder(@src(), .{
            .label = "MIX",
            .value = &mix,
            .max = 1,
            .step = 0.01,
            .default_value = 0.5,
            .wheel = wheel,
            .disabled = disabled,
        }, .{ .tag = "mix" });
        if (result.commit) |commit| try commits.append(std.testing.allocator, commit);
        reading = result.reading;
        return .ok;
    }

    fn start() !dvui.testing {
        mix = 0.5;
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

    /// Press in the middle, then drag by this many pixels.
    fn drag(x: f32, y: f32) !void {
        try support.moveTo("mix", 28, 28);
        try support.press();
        _ = try support.step(frame);
        try support.moveTo("mix", 28 + x, 28 + y);
        _ = try support.step(frame);
    }

    fn expectCommits(expected: []const totemui.Commit(f64)) !void {
        try std.testing.expectEqualSlices(totemui.Commit(f64), expected, commits.items);
    }
};

test "a drag right or up turns by a step for every four pixels" {
    var stage = try Encoder.start();
    defer Encoder.finish(&stage);
    try std.testing.expectEqual(dvui.Size{ .w = 56, .h = 56 }, try support.sizeOf("mix"));
    try Encoder.drag(0, 0);
    try std.testing.expectEqual(0.5, Encoder.mix);
    try std.testing.expect(Encoder.reading.active);
    try support.moveTo("mix", 31, 28);
    _ = try support.step(Encoder.frame);
    try std.testing.expectEqual(0.5, Encoder.mix);
    try support.moveTo("mix", 68, 8);
    _ = try support.step(Encoder.frame);
    try std.testing.expectEqual(0.65, Encoder.mix);
    try Encoder.expectCommits(&.{});
    try support.release();
    _ = try support.step(Encoder.frame);
    try Encoder.expectCommits(&.{.{ .value = 0.65, .source = .pointer }});
    try std.testing.expect(!Encoder.reading.active);
}

test "Shift turns an encoder a tenth as far" {
    var stage = try Encoder.start();
    defer Encoder.finish(&stage);
    try support.hold(.left_shift, .lshift);
    try Encoder.drag(80, 0);
    try std.testing.expectEqual(0.52, Encoder.mix);
    try support.release();
    _ = try support.step(Encoder.frame);
}

test "Escape ends a turn, and the rest of the drag does nothing" {
    var stage = try Encoder.start();
    defer Encoder.finish(&stage);
    try Encoder.drag(40, 0);
    try std.testing.expectEqual(0.6, Encoder.mix);
    try support.tap(.escape, Encoder.frame);
    try std.testing.expectEqual(0.5, Encoder.mix);
    try support.moveTo("mix", 100, 28);
    _ = try support.step(Encoder.frame);
    try support.release();
    _ = try support.step(Encoder.frame);
    try std.testing.expectEqual(0.5, Encoder.mix);
    try Encoder.expectCommits(&.{});
}

test "keys turn an encoder by steps, tens and ends" {
    var stage = try Encoder.start();
    defer Encoder.finish(&stage);
    try support.focus("mix", Encoder.frame);
    try support.tap(.up, Encoder.frame);
    try std.testing.expectEqual(0.51, Encoder.mix);
    try support.tap(.page_down, Encoder.frame);
    try std.testing.expectEqual(0.41, Encoder.mix);
    try support.tap(.home, Encoder.frame);
    try std.testing.expectEqual(0, Encoder.mix);
    try support.tap(.delete, Encoder.frame);
    try std.testing.expectEqual(0.5, Encoder.mix);
    try Encoder.expectCommits(&.{
        .{ .value = 0.51, .source = .keyboard },
        .{ .value = 0.41, .source = .keyboard },
        .{ .value = 0, .source = .keyboard },
        .{ .value = 0.5, .source = .keyboard },
    });
}

test "a double click returns an encoder to its default" {
    var stage = try Encoder.start();
    defer Encoder.finish(&stage);
    Encoder.mix = 0.9;
    try dvui.testing.moveTo("mix");
    for (0..2) |_| {
        try dvui.testing.click(.left);
        _ = try support.step(Encoder.frame);
    }
    try std.testing.expectEqual(0.5, Encoder.mix);
    try Encoder.expectCommits(&.{.{ .value = 0.5, .source = .pointer }});
}

test "scrolling turns an encoder that asks for it" {
    var stage = try Encoder.start();
    defer Encoder.finish(&stage);
    Encoder.wheel = true;
    try dvui.testing.moveTo("mix");
    _ = try support.step(Encoder.frame);
    _ = try stage.window.addEventMouseWheel(65, .vertical, null);
    _ = try support.step(Encoder.frame);
    try std.testing.expectEqual(0.52, Encoder.mix);
    for (0..4) |_| _ = try support.step(Encoder.frame);
    try Encoder.expectCommits(&.{.{ .value = 0.52, .source = .wheel }});
}

test "disabling an encoder in the middle of a drag restores the value" {
    var stage = try Encoder.start();
    defer Encoder.finish(&stage);
    try Encoder.drag(40, 0);
    Encoder.disabled = true;
    _ = try support.step(Encoder.frame);
    try std.testing.expectEqual(0.5, Encoder.mix);
    try support.moveTo("mix", 100, 28);
    try support.release();
    _ = try support.step(Encoder.frame);
    try support.click("mix", Encoder.frame);
    try std.testing.expectEqual(0.5, Encoder.mix);
    try Encoder.expectCommits(&.{});
}
