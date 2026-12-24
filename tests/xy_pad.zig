const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;
const Point = totemui.Point;

const Pad = struct {
    var value: Point = .{ .x = 12, .y = 5 };
    var active = false;
    var disabled = false;
    var details = true;
    var replaced: usize = 0;
    var commits: std.ArrayList(totemui.Commit(Point)) = .empty;

    fn frame() !dvui.App.Result {
        const column = totemui.kit.layout.column(@src(), .{}, .{});
        defer column.deinit();
        const result = totemui.xyPad(@src(), .{
            .label = "Move",
            .value = &value,
            .x_range = .{ .min = -16, .max = 16, .step = 0.5 },
            .y_range = .{ .min = -8, .max = 8, .step = 0.25 },
            .default_value = .{ .x = 10, .y = -6 },
            .disabled = disabled,
            .om = if (details) .{
                .axis_labels = .on,
                .grid = .on,
                .coordinates = .on,
                .trail = .{ .with = .{ .points = &.{.{ .x = 0, .y = 5 }} } },
                .binding = .{ .with = .{ .input = .midi, .keys = &.{"CC 07"} } },
            } else .{},
        }, .{ .tag = "pad" });
        active = result.reading.active;
        if (result.commit) |commit| try commits.append(std.testing.allocator, commit);
        _ = totemui.xyPad(@src(), .{ .label = "Replace", .value = &value, .om = .{
            .axis_labels = .{ .custom = .plain(replace) },
            .grid = .{ .custom = .plain(replace) },
            .coordinates = .{ .custom = .plain(replace) },
            .trail = .{ .custom = .plain(replace) },
            .binding = .{ .custom = .plain(replace) },
        } }, .{ .tag = "replaced", .tab_index = 0 });
        return .ok;
    }

    fn replace(reading: totemui.signals.xy_pad.Reading) void {
        if (std.mem.eql(u8, reading.label, "Replace")) replaced += 1;
    }

    fn start() !dvui.testing {
        value = .{ .x = 12, .y = 5 };
        disabled = false;
        details = true;
        replaced = 0;
        const stage = try support.open();
        try support.settle(frame);
        return stage;
    }

    fn finish(stage: *dvui.testing) void {
        commits.deinit(std.testing.allocator);
        commits = .empty;
        stage.deinit();
    }

    fn expect(x: f64, y: f64) !void {
        try std.testing.expectEqual(Point{ .x = x, .y = y }, value);
    }

    fn expectCommits(expected: []const totemui.Commit(Point)) !void {
        try std.testing.expectEqualSlices(totemui.Commit(Point), expected, commits.items);
    }
};

test "a drag moves both axes, stays on the plot and commits when it ends" {
    var stage = try Pad.start();
    defer Pad.finish(&stage);
    try std.testing.expectEqual(dvui.Size.all(128), try support.sizeOf("pad"));
    try std.testing.expect(Pad.replaced >= 5);
    try support.moveTo("pad", 64, 64);
    try support.press();
    _ = try support.step(Pad.frame);
    try Pad.expect(0, 0);
    try std.testing.expect(Pad.active);
    // The parts may go away in the middle of a drag.
    Pad.details = false;
    _ = try support.step(Pad.frame);
    try support.moveTo("pad", 154, -12);
    _ = try support.step(Pad.frame);
    try Pad.expect(16, 8);
    try Pad.expectCommits(&.{});
    try support.release();
    _ = try support.step(Pad.frame);
    try std.testing.expect(!Pad.active);
    try Pad.expectCommits(&.{.{ .value = .{ .x = 16, .y = 8 }, .source = .pointer }});
}

test "Escape and a lock restore the point" {
    var stage = try Pad.start();
    defer Pad.finish(&stage);
    try support.moveTo("pad", 0, 127);
    try support.press();
    _ = try support.step(Pad.frame);
    try Pad.expect(-16, -8);
    try support.tap(.escape, Pad.frame);
    try Pad.expect(12, 5);
    try support.moveTo("pad", 64, 64);
    _ = try support.step(Pad.frame);
    try support.release();
    _ = try support.step(Pad.frame);
    try Pad.expect(12, 5);

    try support.press();
    _ = try support.step(Pad.frame);
    try Pad.expect(0, 0);
    Pad.disabled = true;
    _ = try support.step(Pad.frame);
    try Pad.expect(12, 5);
    try support.release();
    _ = try support.step(Pad.frame);
    try support.click("pad", Pad.frame);
    try Pad.expect(12, 5);
    try Pad.expectCommits(&.{});
}

test "each axis has its own keys, and Tab moves between them" {
    var stage = try Pad.start();
    defer Pad.finish(&stage);
    try support.focus("pad", Pad.frame);
    for (0..2) |_| {
        try support.hold(.left, .none);
        _ = try support.step(Pad.frame);
    }
    try Pad.expect(11, 5);
    try std.testing.expect(Pad.active);
    try Pad.expectCommits(&.{});
    try support.letGo(.left);
    _ = try support.step(Pad.frame);
    try support.tap(.tab, Pad.frame);
    try support.tap(.up, Pad.frame);
    try Pad.expect(11, 5.25);
    try Pad.expectCommits(&.{
        .{ .value = .{ .x = 11, .y = 5 }, .source = .keyboard },
        .{ .value = .{ .x = 11, .y = 5.25 }, .source = .keyboard },
    });
    try support.hold(.end, .none);
    _ = try support.step(Pad.frame);
    try Pad.expect(11, 8);
    try support.tap(.escape, Pad.frame);
    try support.letGo(.end);
    _ = try support.step(Pad.frame);
    try Pad.expect(11, 5.25);
    try support.tap(.delete, Pad.frame);
    try Pad.expect(10, -6);
    try std.testing.expectEqual(3, Pad.commits.items.len);
}

test "a press takes over from the other axis" {
    var stage = try Pad.start();
    defer Pad.finish(&stage);
    try support.focus("pad", Pad.frame);
    try support.hold(.left, .none);
    _ = try support.step(Pad.frame);
    try support.moveTo("pad", 64, 64);
    try support.press();
    _ = try support.step(Pad.frame);
    try std.testing.expect(Pad.active);
    try support.moveTo("pad", 96, 64);
    _ = try support.step(Pad.frame);
    try support.release();
    _ = try support.step(Pad.frame);
    try Pad.expectCommits(&.{
        .{ .value = .{ .x = 11.5, .y = 5 }, .source = .keyboard },
        .{ .value = .{ .x = 8, .y = 0 }, .source = .pointer },
    });
}

test "Shift drags a tenth as far, from where the point is" {
    var stage = try Pad.start();
    defer Pad.finish(&stage);
    try support.hold(.left_shift, .lshift);
    try support.moveTo("pad", 20, 20);
    try support.press();
    _ = try support.step(Pad.frame);
    try Pad.expect(12, 5);
    // Down and to the left, 80 pixels each way: 2 and 1 in the units of the axes.
    try support.moveTo("pad", -60, 100);
    _ = try support.step(Pad.frame);
    try Pad.expect(10, 4);
    try support.release();
    _ = try support.step(Pad.frame);
}

test "a double click returns to the default" {
    var stage = try Pad.start();
    defer Pad.finish(&stage);
    try support.moveTo("pad", 64, 64);
    for (0..2) |_| {
        try dvui.testing.click(.left);
        _ = try support.step(Pad.frame);
    }
    try Pad.expect(10, -6);
}

test "disabling in the middle of a held key restores the point" {
    var stage = try Pad.start();
    defer Pad.finish(&stage);
    try support.focus("pad", Pad.frame);
    try support.hold(.right, .none);
    _ = try support.step(Pad.frame);
    try Pad.expect(12.5, 5);
    Pad.disabled = true;
    for (0..2) |_| _ = try support.step(Pad.frame);
    try Pad.expect(12, 5);
    try Pad.expectCommits(&.{});
}
