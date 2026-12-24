//! The bar at the top of every view.
const std = @import("std");
const totemui = @import("totemui");
const chrome = @import("chrome.zig");
const App = @import("root.zig").App;
const View = @import("views.zig").View;

const dvui = totemui.dvui;
const layout = totemui.kit.layout;

const sites = [_]struct { name: []const u8, url: []const u8 }{
    .{ .name = "FIGMA", .url = "https://www.figma.com/design/tuosG9NRmJjFBGFJ4oTAMQ" },
    .{ .name = "GITHUB", .url = "https://github.com/Mario-SO/totemui-react" },
};

/// Room for all links on one line.
const links_width = 600;

pub fn draw(app: *App) void {
    const line = layout.row(@src(), .{ .gap = 12 }, .{ .expand = .horizontal });
    defer line.deinit();
    drawBar(app);
    const reset = totemui.button(@src(), .{ .action = "RESET" }, .{
        .label = .{ .text = "Reset catalog" },
        .tag = "gallery-reset",
    });
    if (reset.clicked != null) app.reset();
}

/// All but the reset, which stays at the end of the line.
fn drawBar(app: *App) void {
    const bar = layout.row(@src(), .{ .gap = 12, .line_gap = 12, .cross = .center, .wrap = true }, .{ .expand = .horizontal });
    defer bar.deinit();
    drawTitle();
    drawLegend(8);
    {
        // On a narrow window the links wrap one by one, as part of the bar.
        const together = bar.wd.contentRect().w >= links_width;
        const links = if (together) layout.row(@src(), .{ .gap = 8, .cross = .center }, .{}) else null;
        defer if (links) |row| row.deinit();
        for (std.enums.values(View), 0..) |view, i| {
            if (chrome.link(@src(), .{ .text = view.title(), .current = app.view == view }, .{ .id_extra = i })) app.view = view;
        }
        inline for (sites, 0..) |site, i| {
            if (chrome.link(@src(), .{ .text = site.name }, .{ .id_extra = i })) _ = dvui.openURL(.{ .url = site.url });
        }
    }
    if (app.view == .catalog) {
        const action = if (app.enlarged) "2×" else "1×";
        const zoom = totemui.button(@src(), .{ .action = action }, .{ .label = .{ .text = "Preview magnification" }, .tag = "gallery-zoom" });
        if (zoom.clicked != null) app.enlarged = !app.enlarged;
    }
    chrome.fps(@src(), "Catalog motion FPS", &app.shared.clock);
}

pub fn drawTitle() void {
    var twice: f32 = 2;
    const scale = dvui.scale(@src(), .{ .scale = &twice }, .{});
    defer scale.deinit();
    totemui.value(@src(), .{ .value = .{ .text = "TOTEMui" } }, .{});
}

pub fn drawLegend(gap: f32) void {
    const legend = layout.row(@src(), .{ .gap = gap, .cross = .center }, .{});
    defer legend.deinit();
    totemui.marker(@src(), .{ .shape = .cross, .tone = .blue }, .{});
    totemui.marker(@src(), .{ .shape = .rise, .tone = .green }, .{});
    totemui.marker(@src(), .{ .shape = .diamond, .tone = .red }, .{});
    totemui.marker(@src(), .{ .shape = .outline }, .{});
}
