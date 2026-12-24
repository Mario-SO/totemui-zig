const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;
const Interval = totemui.Interval;

const Loop = struct {
    var loop: Interval = undefined;
    var min_span: f64 = 1;
    var disabled = false;
    var commits: std.ArrayList(totemui.Commit(Interval)) = .empty;
    var reading: totemui.signals.range_selector.Reading = undefined;

    fn frame() !dvui.App.Result {
        const result = totemui.rangeSelector(@src(), .{
            .label = "LOOP",
            .value = &loop,
            .max = 60,
            .min_span = min_span,
            .disabled = disabled,
            .om = .{ .label = .on, .endpoints = .on, .span = .on, .scale = .on },
        }, .{ .tag = "loop" });
        if (result.commit) |commit| try commits.append(std.testing.allocator, commit);
        reading = result.reading;
        return .ok;
    }

    fn start(least: f64) !dvui.testing {
        loop = .{ .start = 12, .end = 36 };
        min_span = least;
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

    fn press(x: f32) !void {
        try support.moveTo("loop", x, 10);
        try support.press();
        _ = try support.step(frame);
    }

    fn drag(x: f32) !void {
        try support.moveTo("loop", x, 10);
        _ = try support.step(frame);
    }

    fn release() !void {
        try support.release();
        _ = try support.step(frame);
    }

    fn expect(from: f64, to: f64) !void {
        try std.testing.expectEqual(Interval{ .start = from, .end = to }, loop);
    }
};

test "a press takes the nearest end, and the least span holds" {
    var stage = try Loop.start(1);
    defer Loop.finish(&stage);
    try std.testing.expectEqual(dvui.Size{ .w = 181, .h = 20 }, try support.sizeOf("loop"));
    try Loop.press(30);
    try Loop.expect(10, 36);
    try std.testing.expectEqual(26, Loop.reading.span);
    try std.testing.expect(Loop.reading.active);
    try Loop.drag(180);
    try Loop.expect(35, 36);
    try Loop.release();
    try Loop.press(150);
    try Loop.expect(35, 50);
    try Loop.release();
    try std.testing.expectEqualSlices(totemui.Commit(Interval), &.{
        .{ .value = .{ .start = 35, .end = 36 }, .source = .pointer },
        .{ .value = .{ .start = 35, .end = 50 }, .source = .pointer },
    }, Loop.commits.items);
}

test "the first movement chooses between ends in the same place" {
    var stage = try Loop.start(0);
    defer Loop.finish(&stage);
    Loop.loop = .{ .start = 30, .end = 30 };
    try Loop.press(90);
    try Loop.expect(30, 30);
    try Loop.drag(120);
    try Loop.expect(30, 40);
    try Loop.release();
    // The focus followed: the arrows move the end.
    try support.tap(.right, Loop.frame);
    try Loop.expect(30, 41);

    Loop.loop = .{ .start = 30, .end = 30 };
    try Loop.press(90);
    try Loop.drag(60);
    try Loop.expect(20, 30);
    try Loop.release();
}

test "each end takes keys inside its own travel" {
    var stage = try Loop.start(1);
    defer Loop.finish(&stage);
    try support.focus("loop", Loop.frame);
    try support.tap(.right, Loop.frame);
    try Loop.expect(13, 36);
    try support.tap(.end, Loop.frame);
    try Loop.expect(35, 36);
    try support.tap(.home, Loop.frame);
    try Loop.expect(0, 36);
    try support.tap(.tab, Loop.frame);
    try support.tap(.home, Loop.frame);
    try Loop.expect(0, 1);
    try support.hold(.end, .none);
    _ = try support.step(Loop.frame);
    try Loop.expect(0, 60);
    try support.tap(.escape, Loop.frame);
    try Loop.expect(0, 1);
}

test "Escape and disabling restore the interval" {
    var stage = try Loop.start(1);
    defer Loop.finish(&stage);
    try Loop.press(0);
    try Loop.expect(0, 36);
    try support.tap(.escape, Loop.frame);
    try Loop.expect(12, 36);
    try Loop.drag(60);
    try Loop.expect(12, 36);
    try Loop.release();
    try Loop.press(0);
    Loop.disabled = true;
    _ = try support.step(Loop.frame);
    try Loop.expect(12, 36);
    try Loop.release();
    try std.testing.expectEqual(0, Loop.commits.items.len);
}

test "disabling in the middle of a held key restores the interval" {
    var stage = try Loop.start(1);
    defer Loop.finish(&stage);
    try support.focus("loop", Loop.frame);
    try support.hold(.right, .none);
    _ = try support.step(Loop.frame);
    try Loop.expect(13, 36);
    Loop.disabled = true;
    for (0..2) |_| _ = try support.step(Loop.frame);
    try Loop.expect(12, 36);
    try std.testing.expectEqual(0, Loop.commits.items.len);
}
