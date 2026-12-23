//! The gallery app. Run it with `zig build gallery`.
const std = @import("std");
const gallery = @import("gallery");
const dvui = @import("totemui").dvui;

/// DVUI finds the app through this declaration.
pub const dvui_app: dvui.App = .{
    .config = .{ .options = .{
        .size = .{ .w = 1144, .h = 860 },
        .min_size = .{ .w = 320, .h = 320 },
        .title = "TOTEMui",
        .app = "totemui-gallery",
        .org = "dev.totemui",
    } },
    .initFn = init,
    .frameFn = frame,
};
pub const main = dvui.App.main;
pub const panic = dvui.App.panic;
pub const std_options: std.Options = .{ .logFn = dvui.App.logFn };

var app: gallery.App = .{};

fn init(_: *dvui.Window) !void {
    gallery.init();
}

fn frame() !dvui.App.Result {
    gallery.frame(&app);
    return .ok;
}
