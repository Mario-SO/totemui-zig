const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;

const layout = totemui.layout;

fn block(src: std.lang.SourceLocation, tag: []const u8, w: f32, h: f32, expand: dvui.Options.Expand) void {
    _ = dvui.spacer(src, .{ .tag = tag, .min_size_content = .{ .w = w, .h = h }, .expand = expand });
}

const Scene = struct {
    fn frame() !dvui.App.Result {
        const page = layout.column(@src(), .{ .gap = 10 }, .{ .rect = .{ .w = 100, .h = 300 } });
        defer page.deinit();
        {
            const row = layout.row(@src(), .{ .gap = 5, .line_gap = 3, .wrap = true }, .{ .tag = "wrap", .expand = .horizontal });
            defer row.deinit();
            block(@src(), "a", 40, 10, .none);
            block(@src(), "b", 40, 20, .none);
            block(@src(), "c", 40, 10, .none);
        }
        {
            const row = layout.row(@src(), .{ .gap = 5, .cross = .center }, .{ .tag = "grow", .expand = .horizontal });
            defer row.deinit();
            block(@src(), "d", 20, 10, .none);
            block(@src(), "e", 500, 20, .horizontal);
        }
        return .ok;
    }
};

fn place(tag: []const u8) !dvui.Rect {
    const rect = (try dvui.testing.tagGet(tag)).rect;
    const s = dvui.windowNaturalScale();
    return .{ .x = rect.x / s, .y = rect.y / s, .w = rect.w / s, .h = rect.h / s };
}

test "rows wrap with gaps, and a growing child takes what is left" {
    var stage = try support.open();
    defer stage.deinit();
    try support.settle(Scene.frame);
    try std.testing.expectEqual(dvui.Rect{ .x = 0, .y = 0, .w = 40, .h = 10 }, try place("a"));
    try std.testing.expectEqual(dvui.Rect{ .x = 45, .y = 0, .w = 40, .h = 20 }, try place("b"));
    try std.testing.expectEqual(dvui.Rect{ .x = 0, .y = 23, .w = 40, .h = 10 }, try place("c"));
    // 33px of the first row, then the gap.
    try std.testing.expectEqual(dvui.Rect{ .x = 0, .y = 48, .w = 20, .h = 10 }, try place("d"));
    try std.testing.expectEqual(dvui.Rect{ .x = 25, .y = 43, .w = 75, .h = 20 }, try place("e"));
}
