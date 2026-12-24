//! The index beside the catalog: where it leads, and how the keyboard travels over it.
const std = @import("std");
const totemui = @import("totemui");
const gallery = @import("gallery");
const support = @import("support.zig");

const dvui = totemui.dvui;

const Scene = struct {
    var app: gallery.App = .{};

    fn frame() !dvui.App.Result {
        gallery.frame(&app);
        return .ok;
    }
};

fn open() !dvui.testing {
    const stage = try support.open();
    gallery.init();
    Scene.app = .{ .view = .catalog };
    try support.settle(Scene.frame);
    return stage;
}

fn expectFocus(tag: []const u8) !void {
    try std.testing.expectEqual((try dvui.testing.tagGet(tag)).id, dvui.focusedWidgetId());
}

test "arrow keys travel over the specimens and stop at the recipes" {
    var stage = try open();
    defer stage.deinit();
    try support.focus("index-btn", Scene.frame);
    try support.tap(.down, Scene.frame);
    try expectFocus("index-switch");
    try support.tap(.left, Scene.frame);
    try support.tap(.up, Scene.frame);
    try expectFocus("index-btn");
    try support.tap(.end, Scene.frame);
    try expectFocus("index-Recipes");
    try support.tap(.down, Scene.frame);
    try expectFocus("index-Recipes");
    // The index scrolled along, so its last links are in the window now.
    try support.settle(Scene.frame);
    try std.testing.expect((try dvui.testing.tagGet("index-Recipes")).visible);
    try support.tap(.home, Scene.frame);
    try expectFocus("index-btn");
}

test "links lead to the compositions and back to a specimen" {
    var stage = try open();
    defer stage.deinit();
    try support.click("gallery-zoom", Scene.frame);
    try std.testing.expect(Scene.app.enlarged);
    try support.focus("index-Recipes", Scene.frame);
    try support.tap(.enter, Scene.frame);
    try std.testing.expectEqual(.recipes, Scene.app.view);
    _ = try support.step(Scene.frame);
    try std.testing.expect(!Scene.app.enlarged);

    try support.focus("index-Parallax", Scene.frame);
    try support.tap(.enter, Scene.frame);
    try std.testing.expectEqual(.parallax, Scene.app.view);

    try support.focus("index-pad", Scene.frame);
    try support.tap(.enter, Scene.frame);
    try std.testing.expectEqual(.catalog, Scene.app.view);
    try std.testing.expectEqual(gallery.registry.find("pad").?, Scene.app.index.selected);
    try support.settle(Scene.frame);
    const cell = try dvui.testing.tagGet("component-pad");
    try std.testing.expectApproxEqAbs(Scene.app.index.stage_top, cell.rect.y, 2);
}

test "a reset keeps the view" {
    var stage = try open();
    defer stage.deinit();
    Scene.app.view = .recipes;
    _ = try support.step(Scene.frame);
    Scene.app.views.recipes.own.level.gain = 12;
    Scene.app.shared.clock.fps = .fps60;
    try support.click("gallery-reset", Scene.frame);
    try std.testing.expectEqual(.recipes, Scene.app.view);
    try std.testing.expectEqual(70, Scene.app.views.recipes.own.level.gain);
    try std.testing.expectEqual(.fps15, Scene.app.shared.clock.fps);
}
