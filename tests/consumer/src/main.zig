const std = @import("std");
const totemui = @import("totemui");
const dvui = totemui.dvui;

pub const dvui_app: dvui.App = .{
    .config = .{ .options = .{ .size = .{ .w = 400, .h = 200 }, .title = "Gain", .app = "gain", .org = "com.example" } },
    .initFn = init,
    .frameFn = frame,
};
pub const main = dvui.App.main;
pub const panic = dvui.App.panic;
pub const std_options: std.Options = .{ .logFn = dvui.App.logFn };

var gain: f64 = 70;

fn init(_: *dvui.Window) !void {
    totemui.theme.install();
}

fn frame() !dvui.App.Result {
    const result = totemui.fader(@src(), .{
        .label = "GAIN",
        .value = &gain,
        .om = .{ .label = .on, .value = .on, .scale = .on },
    }, .{});
    if (result.commit) |commit| std.log.info("settled on {d}", .{commit.value});
    return .ok;
}
