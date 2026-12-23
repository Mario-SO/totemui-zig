const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;
const Release = totemui.signals.trigger_pad.Release;

const Pad = struct {
    var hits: std.ArrayList(totemui.Source) = .empty;
    var releases: std.ArrayList(Release) = .empty;
    var disabled = false;
    var active = false;

    fn frame() !dvui.App.Result {
        const result = totemui.triggerPad(@src(), .{
            .action = "HIT",
            .shortcut = "K",
            .disabled = disabled,
        }, .{ .tag = "pad" });
        if (result.hit) |hit| try hits.append(std.testing.allocator, hit.source);
        if (result.released) |released| try releases.append(std.testing.allocator, released);
        active = result.reading.active;
        _ = totemui.button(@src(), .{ .action = "OTHER" }, .{ .tag = "other" });
        return .ok;
    }

    fn start() !dvui.testing {
        disabled = false;
        const stage = try support.open();
        try support.settle(frame);
        return stage;
    }

    fn finish(stage: *dvui.testing) void {
        hits.clearAndFree(std.testing.allocator);
        releases.clearAndFree(std.testing.allocator);
        stage.deinit();
    }

    fn expect(sources: []const totemui.Source, cancelled: []const bool) !void {
        try std.testing.expectEqualSlices(totemui.Source, sources, hits.items);
        try std.testing.expectEqual(cancelled.len, releases.items.len);
        for (cancelled, releases.items) |expected, released| try std.testing.expectEqual(expected, released.cancelled);
    }
};

test "a pad hits on the way down and reports how long it was held" {
    var stage = try Pad.start();
    defer Pad.finish(&stage);
    try std.testing.expectEqual(dvui.Size{ .w = 64, .h = 64 }, try support.sizeOf("pad"));
    try dvui.testing.moveTo("pad");
    try support.press();
    _ = try support.step(Pad.frame);
    try Pad.expect(&.{.pointer}, &.{});
    try std.testing.expect(Pad.active);
    _ = try support.step(Pad.frame);
    // Letting go outside is still a release.
    try support.moveTo("pad", 400, 300);
    try support.release();
    _ = try support.step(Pad.frame);
    try Pad.expect(&.{.pointer}, &.{false});
    try std.testing.expectApproxEqAbs(0.2, Pad.releases.items[0].held, 0.02);
    try std.testing.expect(!Pad.active);
}

test "keys strike a focused pad, and repeats do not" {
    var stage = try Pad.start();
    defer Pad.finish(&stage);
    try support.tap(.k, Pad.frame);
    try Pad.expect(&.{}, &.{});
    try support.focus("pad", Pad.frame);
    for ([_]dvui.enums.Key{ .k, .space, .enter }) |key| {
        try support.hold(key, .none);
        _ = try stage.window.addEventKey(.{ .code = key, .mod = .none, .action = .repeat });
        _ = try support.step(Pad.frame);
        try std.testing.expect(Pad.active);
        try support.letGo(key);
        _ = try support.step(Pad.frame);
    }
    try Pad.expect(&.{ .keyboard, .keyboard, .keyboard }, &.{ false, false, false });
}

test "a second strike waits for the first to end" {
    var stage = try Pad.start();
    defer Pad.finish(&stage);
    try support.focus("pad", Pad.frame);
    try support.hold(.k, .none);
    _ = try support.step(Pad.frame);
    try support.click("pad", Pad.frame);
    try support.tap(.space, Pad.frame);
    try Pad.expect(&.{.keyboard}, &.{});
    try support.letGo(.k);
    _ = try support.step(Pad.frame);
    try Pad.expect(&.{.keyboard}, &.{false});
}

test "losing focus or being disabled cancels a hold" {
    var stage = try Pad.start();
    defer Pad.finish(&stage);
    try support.focus("pad", Pad.frame);
    try support.hold(.k, .none);
    _ = try support.step(Pad.frame);
    try support.focus("other", Pad.frame);
    try Pad.expect(&.{.keyboard}, &.{true});

    try dvui.testing.moveTo("pad");
    try support.press();
    _ = try support.step(Pad.frame);
    Pad.disabled = true;
    _ = try support.step(Pad.frame);
    try Pad.expect(&.{ .keyboard, .pointer }, &.{ true, true });
    try support.release();
    _ = try support.step(Pad.frame);
    try support.click("pad", Pad.frame);
    try Pad.expect(&.{ .keyboard, .pointer }, &.{ true, true });
}
