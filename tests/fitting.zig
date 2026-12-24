//! Props that fit a component into a tighter, wider or louder place than its own.
const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;
const layout = totemui.kit.layout;
const expectEqual = std.testing.expectEqual;

const Scene = struct {
    var rate: []const u8 = "15";
    var hits: usize = 0;

    const options = [_]totemui.signals.dropdown.Option{ .{ .id = "15", .label = "15 FPS" }, .{ .id = "30", .label = "30 FPS" } };
    const tracks = [_]totemui.readouts.event_lanes.Track{.{ .id = "a", .label = "BST", .events = &.{} }};

    fn frame() !dvui.App.Result {
        const column = layout.column(@src(), .{ .gap = 4 }, .{});
        defer column.deinit();
        totemui.chip(@src(), .{ .label = "LFO", .value = .{ .text = "40" }, .min_width = 0, .gap = 4 }, .{ .tag = "chip" });
        for ([_]f32{ 26, 44 }, [_][]const u8{ "lanes", "wide lanes" }, 0..) |width, tag, i| totemui.eventLanes(@src(), .{
            .tracks = &tracks,
            .window = .{ .start = 0, .end = 1 },
            .labels_width = width,
        }, .{ .tag = tag, .id_extra = i });
        {
            const panel = totemui.panel(@src(), .{ .title = "BARE", .margin = .{}, .title_fills = true }, .{ .tag = "panel" });
            defer panel.deinit();
            _ = dvui.spacer(@src(), .{ .tag = "content", .min_size_content = .{ .w = 200, .h = 50 } });
        }
        const pad = totemui.triggerPad(@src(), .{ .action = "CAPTURE", .width = 90, .face = .{ .tracking = 0 } }, .{ .tag = "pad" });
        if (pad.hit != null) hits += 1;
        for ([_]?totemui.Tone{ null, .blue }, [_]f32{ 11, 13 }, [_][]const u8{ "menu", "loud menu" }, 0..) |fill, size, tag, i| {
            _ = totemui.dropdown(@src(), .{
                .label = "RATE",
                .value = &rate,
                .options = &options,
                .fill = fill,
                .face = .{ .size = size },
            }, .{ .tag = tag, .id_extra = i });
        }
        return .ok;
    }
};

test "a chip shrinks to its text" {
    var stage = try support.open();
    defer stage.deinit();
    try support.settle(Scene.frame);
    const chip = try support.sizeOf("chip");
    try std.testing.expect(chip.w < 60);
    try expectEqual(15, chip.h);
}

test "lanes and pads take the width they are given" {
    var stage = try support.open();
    defer stage.deinit();
    try support.settle(Scene.frame);
    // The labels are beside the lanes, which keep their length.
    const lanes = (try dvui.testing.tagGet("lanes")).rect;
    const wide = (try dvui.testing.tagGet("wide lanes")).rect;
    try expectEqual(lanes.x + 18 * dvui.windowNaturalScale(), wide.x);
    try expectEqual(lanes.w, wide.w);
    try expectEqual(dvui.Size{ .w = 90, .h = 64 }, try support.sizeOf("pad"));
    // The far end is part of the pad.
    try support.moveTo("pad", 86, 32);
    try dvui.testing.click(.left);
    _ = try support.step(Scene.frame);
    try expectEqual(1, Scene.hits);
}

test "the content of a panel without a margin touches the rim" {
    var stage = try support.open();
    defer stage.deinit();
    try support.settle(Scene.frame);
    const panel = (try dvui.testing.tagGet("panel")).rect;
    const content = (try dvui.testing.tagGet("content")).rect;
    const s = dvui.windowNaturalScale();
    try expectEqual(204 * s, panel.w);
    try expectEqual(panel.x + 2 * s, content.x);
    try expectEqual(panel.y + panel.h - 2 * s, content.y + content.h);
}

test "a filled menu with larger letters still opens and picks" {
    var stage = try support.open();
    defer stage.deinit();
    try support.settle(Scene.frame);
    try std.testing.expect((try support.sizeOf("loud menu")).w > (try support.sizeOf("menu")).w);
    try support.focus("loud menu", Scene.frame);
    try support.tap(.down, Scene.frame);
    try support.settle(Scene.frame);
    try support.tap(.down, Scene.frame);
    try support.tap(.enter, Scene.frame);
    try std.testing.expectEqualStrings("30", Scene.rate);
}
