//! The small readouts of plots and wheels have the size of their React originals.
const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;
const layout = totemui.kit.layout;
const items = [_]totemui.readouts.idea_wheel.Item{ .{ .id = "n", .label = "N" }, .{ .id = "s", .label = "S" } };

const Scene = struct {
    var replaced: usize = 0;

    fn frame() !dvui.App.Result {
        const column = layout.column(@src(), .{}, .{});
        defer column.deinit();
        totemui.blip(@src(), .{ .kind = .tick }, .{ .tag = "tick" });
        totemui.blip(@src(), .{ .kind = .chevron }, .{ .tag = "chevron" });
        totemui.blip(@src(), .{ .kind = .cross, .tone = .blue }, .{ .tag = "cross" });
        totemui.wheelSlot(@src(), .{ .label = "FORK" }, .{ .tag = "slot" });
        totemui.wheelSlot(@src(), .{ .label = "SYNTH", .state = .idle, .om = .{ .pinned = true } }, .{ .tag = "pinned" });
        totemui.dataTag(@src(), .{ .title = "IDEA 05", .value = .{ .number = 85 } }, .{ .tag = "selected" });
        totemui.dataTag(@src(), .{ .title = "IDEA 05", .value = .{ .number = 85 }, .state = .idle }, .{ .tag = "idle" });
        totemui.dataTag(@src(), .{ .title = "ZERO", .om = .{ .leader = false } }, .{ .tag = "bare" });
        totemui.dataTag(@src(), .{ .title = "OWN", .om = .{ .value = .{ .custom = .plain(replaceValue) } } }, .{});
        totemui.frequencyTag(@src(), .{ .frequency = "120.10" }, .{ .tag = "frequency" });
        totemui.frequencyTag(@src(), .{ .frequency = "1200.100", .state = .live, .om = .{ .leader = false } }, .{ .tag = "live" });
        totemui.callout(@src(), .{ .lines = .{ .first = "NOW", .second = "0" } }, .{ .tag = "callout" });
        totemui.callout(@src(), .{
            .lines = .{ .first = "A LONG SIGNAL", .second = "0", .third = "HIDDEN" },
            .om = .{ .third = .{ .custom = .plain(replaceLine) } },
        }, .{ .tag = "long" });
        totemui.ideaWheel(@src(), .{ .items = &items, .selection = "s" }, .{ .tag = "wheel" });
        totemui.ideaWheel(@src(), .{ .items = &items, .selection = "", .om = .{ .caption = false } }, .{ .tag = "dial" });
        return .ok;
    }

    fn replaceValue(_: totemui.readouts.data_tag.Reading) void {
        replaced += 1;
    }

    fn replaceLine(_: totemui.readouts.callout.Reading) void {
        replaced += 1;
    }
};

fn expectSize(tag: []const u8, w: f32, h: f32) !void {
    const size = try support.sizeOf(tag);
    std.testing.expectEqual(dvui.Size{ .w = w, .h = h }, size) catch |err| {
        std.debug.print("in {s}\n", .{tag});
        return err;
    };
}

test "tags, slots and dials have the size of their React originals" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.replaced = 0;
    try support.settle(Scene.frame);
    try expectSize("tick", 1, 7);
    try expectSize("chevron", 8, 6);
    try expectSize("cross", 10, 10);
    try expectSize("slot", 36, 15);
    try expectSize("pinned", 52, 15);
    // The state of a tag does not change its width.
    try expectSize("selected", 78, 26);
    try expectSize("idle", 78, 28);
    try expectSize("bare", 38, 13);
    try expectSize("frequency", 70, 14);
    try expectSize("live", 85, 15);
    try expectSize("callout", 72, 56);
    try expectSize("long", 112, 56);
    try expectSize("wheel", 112, 127);
    try expectSize("dial", 112, 112);
    try std.testing.expect(Scene.replaced >= 2);
}
