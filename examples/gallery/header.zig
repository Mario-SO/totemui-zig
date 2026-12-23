//! The bar at the top of every view.
const std = @import("std");
const totemui = @import("totemui");
const chrome = @import("chrome.zig");
const App = @import("root.zig").App;
const View = @import("views.zig").View;

const dvui = totemui.dvui;
const layout = totemui.layout;

pub fn draw(app: *App) void {
    const bar = layout.row(@src(), .{ .gap = 12, .line_gap = 12, .cross = .center, .wrap = true }, .{ .expand = .horizontal });
    defer bar.deinit();
    drawTitle();
    drawLegend();
    {
        const links = layout.row(@src(), .{ .gap = 8, .cross = .center }, .{});
        defer links.deinit();
        for (std.enums.values(View), 0..) |view, i| {
            if (chrome.link(@src(), .{ .text = view.title(), .current = app.view == view }, .{ .id_extra = i })) app.view = view;
        }
    }
    if (app.view == .catalog) {
        const action = if (app.enlarged) "2×" else "1×";
        const zoom = totemui.button(@src(), .{ .action = action }, .{ .label = .{ .text = "Preview magnification" } });
        if (zoom.clicked != null) app.enlarged = !app.enlarged;
    }
    drawFps(&app.shared.clock);
    const reset = totemui.button(@src(), .{ .action = "RESET" }, .{ .label = .{ .text = "Reset catalog" } });
    if (reset.clicked != null) app.reset();
}

fn drawTitle() void {
    var twice: f32 = 2;
    const scale = dvui.scale(@src(), .{ .scale = &twice }, .{});
    defer scale.deinit();
    totemui.value(@src(), .{ .value = .{ .text = "TOTEMui" } }, .{});
}

fn drawLegend() void {
    const legend = layout.row(@src(), .{ .gap = 8, .cross = .center }, .{});
    defer legend.deinit();
    totemui.marker(@src(), .{ .shape = .cross, .tone = .blue }, .{});
    totemui.marker(@src(), .{ .shape = .rise, .tone = .green }, .{});
    totemui.marker(@src(), .{ .shape = .diamond, .tone = .red }, .{});
    totemui.marker(@src(), .{ .shape = .outline }, .{});
}

fn drawFps(clock: *totemui.Clock) void {
    const options = comptime options: {
        var list: [totemui.Fps.choices.len]totemui.signals.dropdown.Option = undefined;
        for (&list, totemui.Fps.choices) |*option, fps| option.* = .{
            .id = @tagName(fps),
            .label = std.fmt.comptimePrint("{d} FPS", .{fps.rate()}),
        };
        break :options list;
    };
    var id: []const u8 = @tagName(clock.fps);
    const result = totemui.dropdown(@src(), .{ .label = "Catalog motion FPS", .value = &id, .options = &options }, .{});
    if (result.changed) clock.fps = std.meta.stringToEnum(totemui.Fps, id).?;
}
