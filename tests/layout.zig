const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;

const layout = totemui.kit.layout;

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

const Hug = struct {
    var width: f32 = 200;

    fn frame() !dvui.App.Result {
        const page = layout.column(@src(), .{}, .{ .rect = .{ .w = width, .h = 300 } });
        defer page.deinit();
        const bar = layout.row(@src(), .{ .gap = 10, .line_gap = 4, .justify = .between, .wrap = true }, .{ .expand = .horizontal });
        defer bar.deinit();
        for ([_][]const u8{ "left", "right" }, 0..) |tag, i| {
            const group = layout.row(@src(), .{ .gap = 5, .line_gap = 3, .wrap = true, .hug = true }, .{ .tag = tag, .id_extra = i });
            defer group.deinit();
            for (0..2) |k| _ = dvui.spacer(@src(), .{ .id_extra = k, .min_size_content = .{ .w = 40, .h = 10 } });
        }
        return .ok;
    }
};

test "groups that hug their content share a line, then take one each, then wrap inside" {
    var stage = try support.open();
    defer stage.deinit();
    Hug.width = 200;
    try support.settle(Hug.frame);
    try std.testing.expectEqual(dvui.Rect{ .x = 0, .y = 0, .w = 85, .h = 10 }, try place("left"));
    try std.testing.expectEqual(dvui.Rect{ .x = 115, .y = 0, .w = 85, .h = 10 }, try place("right"));
    Hug.width = 100;
    try support.settle(Hug.frame);
    try std.testing.expectEqual(dvui.Rect{ .x = 0, .y = 14, .w = 85, .h = 10 }, try place("right"));
    Hug.width = 60;
    try support.settle(Hug.frame);
    try std.testing.expectEqual(dvui.Rect{ .x = 0, .y = 0, .w = 60, .h = 23 }, try place("left"));
    try std.testing.expectEqual(dvui.Rect{ .x = 0, .y = 27, .w = 60, .h = 23 }, try place("right"));
}

const Breaks = struct {
    var width: f32 = 200;

    fn frame() !dvui.App.Result {
        const page = layout.column(@src(), .{}, .{ .rect = .{ .w = width, .h = 300 } });
        defer page.deinit();
        {
            const row = layout.row(@src(), .{ .gap = 10, .justify = .center, .wrap = true }, .{ .expand = .horizontal });
            defer row.deinit();
            block(@src(), "first", 60, 10, .none);
            block(@src(), "second", 60, 10, .none);
        }
        const row = layout.row(@src(), .{ .gap = 10, .wrap = true }, .{ .expand = .horizontal });
        defer row.deinit();
        block(@src(), "grower", 60, 10, .horizontal);
        block(@src(), "last", 60, 10, .none);
        return .ok;
    }
};

test "a line breaks by what its children ask for, not by where they were" {
    var stage = try support.open();
    defer stage.deinit();
    for ([_]f32{ 100, 130, 100, 200 }) |width| {
        Breaks.width = width;
        try support.settle(Breaks.frame);
        const whole = width >= 130;
        try std.testing.expectEqual(whole, (try place("first")).y == (try place("second")).y);
        try std.testing.expectEqual(whole, (try place("grower")).y == (try place("last")).y);
        try std.testing.expectEqual(if (whole) width - 70 else width, (try place("grower")).w);
    }
}
