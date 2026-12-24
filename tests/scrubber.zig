const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;

const Seek = struct {
    var time: f64 = 24;
    var disabled = false;
    var commits: std.ArrayList(totemui.Commit(f64)) = .empty;
    var reading: totemui.signals.scrubber.Reading = undefined;

    fn frame() !dvui.App.Result {
        const result = totemui.scrubber(@src(), .{
            .label = "SEEK",
            .value = &time,
            .duration = 60,
            .disabled = disabled,
            .om = .{
                .label = .on,
                .timecode = .on,
                .markers = .{ .with = &.{ .{ .time = 12, .shape = .square }, .{ .time = 99, .shape = .dot } } },
                .buffered_range = .{ .with = .{ .start = 0, .end = 48 } },
                .scale = .on,
                .binding = .{ .with = .{ .input = .key, .keys = &.{"K"} } },
            },
        }, .{ .tag = "seek" });
        if (result.commit) |commit| try commits.append(std.testing.allocator, commit);
        reading = result.reading;
        return .ok;
    }

    fn start() !dvui.testing {
        time = 24;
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

test "a drag seeks to the pixel under the pointer and commits once" {
    var stage = try Seek.start();
    defer Seek.finish(&stage);
    try std.testing.expectEqual(dvui.Size{ .w = 181, .h = 20 }, try support.sizeOf("seek"));
    try support.moveTo("seek", 90, 10);
    try support.press();
    _ = try support.step(Seek.frame);
    try std.testing.expectEqual(30, Seek.time);
    try std.testing.expect(Seek.reading.active);
    try std.testing.expectEqual(0.5, Seek.reading.fraction);
    try support.moveTo("seek", 700, 200);
    _ = try support.step(Seek.frame);
    try Seek.expectCommits(&.{});
    try support.release();
    _ = try support.step(Seek.frame);
    try Seek.expectCommits(&.{.{ .value = 60, .source = .pointer }});
    try std.testing.expect(!Seek.reading.active);
}

test "keys seek by a second, a page or to an end" {
    var stage = try Seek.start();
    defer Seek.finish(&stage);
    try support.focus("seek", Seek.frame);
    try support.hold(.right, .none);
    _ = try support.step(Seek.frame);
    try support.hold(.right, .none);
    _ = try support.step(Seek.frame);
    try Seek.expectCommits(&.{});
    try support.letGo(.right);
    _ = try support.step(Seek.frame);
    try support.tap(.page_up, Seek.frame);
    try support.tap(.home, Seek.frame);
    try support.tap(.home, Seek.frame);
    try Seek.expectCommits(&.{
        .{ .value = 26, .source = .keyboard },
        .{ .value = 32, .source = .keyboard },
        .{ .value = 0, .source = .keyboard },
    });
}

test "Escape restores the time, from the pointer and from the keyboard" {
    var stage = try Seek.start();
    defer Seek.finish(&stage);
    try support.moveTo("seek", 0, 10);
    try support.press();
    _ = try support.step(Seek.frame);
    // Keys do not interfere with a drag.
    try support.tap(.right, Seek.frame);
    try std.testing.expectEqual(0, Seek.time);
    try support.tap(.escape, Seek.frame);
    try std.testing.expectEqual(24, Seek.time);
    try support.moveTo("seek", 100, 10);
    try support.release();
    _ = try support.step(Seek.frame);
    try support.hold(.end, .none);
    _ = try support.step(Seek.frame);
    try std.testing.expectEqual(60, Seek.time);
    try support.tap(.escape, Seek.frame);
    try support.letGo(.end);
    _ = try support.step(Seek.frame);
    try std.testing.expectEqual(24, Seek.time);
    try Seek.expectCommits(&.{});
}

test "a disabled scrubber ignores the pointer, and drops the drag it was in" {
    var stage = try Seek.start();
    defer Seek.finish(&stage);
    try support.moveTo("seek", 0, 10);
    try support.press();
    _ = try support.step(Seek.frame);
    Seek.disabled = true;
    _ = try support.step(Seek.frame);
    try std.testing.expectEqual(24, Seek.time);
    try support.release();
    _ = try support.step(Seek.frame);
    try support.click("seek", Seek.frame);
    try std.testing.expectEqual(24, Seek.time);
    try Seek.expectCommits(&.{});
}

test "disabling in the middle of a held key restores the time" {
    var stage = try Seek.start();
    defer Seek.finish(&stage);
    try support.focus("seek", Seek.frame);
    try support.hold(.right, .none);
    _ = try support.step(Seek.frame);
    try std.testing.expectEqual(25, Seek.time);
    Seek.disabled = true;
    for (0..2) |_| _ = try support.step(Seek.frame);
    try std.testing.expectEqual(24, Seek.time);
    try Seek.expectCommits(&.{});
}
