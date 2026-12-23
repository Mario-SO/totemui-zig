const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;
const Shape = totemui.signals.envelope.Shape;

const Amp = struct {
    var shape: Shape = undefined;
    var disabled = false;
    var commits: std.ArrayList(totemui.Commit(Shape)) = .empty;

    const seed: Shape = .{ .attack = 0.5, .decay = 0.5, .sustain = 0.5, .release = 0.5 };

    fn frame() !dvui.App.Result {
        const result = totemui.envelope(@src(), .{
            .label = "Amp",
            .value = &shape,
            .width = 210,
            .height = 90,
            .disabled = disabled,
            .om = .{ .values = true },
        }, .{ .tag = "amp" });
        if (result.commit) |commit| try commits.append(std.testing.allocator, commit);
        return .ok;
    }

    fn start() !dvui.testing {
        shape = seed;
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

    fn drag(from: [2]f32, by: [2]f32) !void {
        try support.moveTo("amp", from[0], from[1]);
        try support.press();
        _ = try support.step(frame);
        try support.moveTo("amp", from[0] + by[0], from[1] + by[1]);
        _ = try support.step(frame);
    }

    fn release() !void {
        try support.release();
        _ = try support.step(frame);
    }
};

test "one handle carries decay and sustain" {
    var stage = try Amp.start();
    defer Amp.finish(&stage);
    try std.testing.expectEqual(dvui.Size{ .w = 210, .h = 90 }, try support.sizeOf("amp"));
    try Amp.drag(.{ 55, 45 }, .{ 10, -20 });
    try Amp.release();
    const expected: Shape = .{ .attack = 0.5, .decay = 0.98, .sustain = 0.75, .release = 0.5 };
    try std.testing.expectEqual(expected, Amp.shape);
    try std.testing.expectEqualSlices(totemui.Commit(Shape), &.{.{ .value = expected, .source = .pointer }}, Amp.commits.items);
}

test "Escape restores the envelope, and disabling does too" {
    var stage = try Amp.start();
    defer Amp.finish(&stage);
    try Amp.drag(.{ 30, 5 }, .{ 20, 0 });
    try std.testing.expectEqual(1.62, Amp.shape.attack);
    try support.tap(.escape, Amp.frame);
    try std.testing.expectEqual(Amp.seed, Amp.shape);
    try Amp.release();
    try Amp.drag(.{ 130, 85 }, .{ 20, 0 });
    try std.testing.expectEqual(1.62, Amp.shape.release);
    Amp.disabled = true;
    _ = try support.step(Amp.frame);
    try std.testing.expectEqual(Amp.seed, Amp.shape);
    try Amp.release();
    try std.testing.expectEqual(0, Amp.commits.items.len);
}

test "Shift drags a tenth as far" {
    var stage = try Amp.start();
    defer Amp.finish(&stage);
    try support.hold(.left_shift, .lshift);
    try Amp.drag(.{ 30, 5 }, .{ 50, 0 });
    try std.testing.expectEqual(0.72, Amp.shape.attack);
    try Amp.release();
}

test "keys move by percent of the travel, and each press commits" {
    var stage = try Amp.start();
    defer Amp.finish(&stage);
    try support.focus("amp", Amp.frame);
    try support.tap(.right, Amp.frame);
    try std.testing.expectEqual(0.52, Amp.shape.attack);
    try support.tap(.tab, Amp.frame);
    try support.tap(.tab, Amp.frame);
    try support.tap(.up, Amp.frame);
    try support.tap(.page_up, Amp.frame);
    try std.testing.expectEqual(0.61, Amp.shape.sustain);
    try support.tap(.end, Amp.frame);
    try support.tap(.end, Amp.frame);
    try std.testing.expectEqual(1, Amp.shape.sustain);
    try std.testing.expectEqual(4, Amp.commits.items.len);
    try std.testing.expectEqual(.keyboard, Amp.commits.items[3].source);
}
