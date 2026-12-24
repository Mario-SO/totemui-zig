//! The gallery as a module: the app in `main.zig`, the screenshot tool and the tests all draw it.
const std = @import("std");
const totemui = @import("totemui");
const catalog = @import("catalog.zig");
const header = @import("header.zig");

const dvui = totemui.dvui;
const layout = totemui.kit.layout;

pub const registry = @import("registry.zig");
pub const shared = @import("shared.zig");
pub const views = @import("views.zig");
pub const View = views.View;
pub const Template = @import("templates/root.zig").Template;

/// Everything the gallery remembers. Its defaults are the state after a reset.
pub const App = struct {
    view: View = .home,
    /// Magnify the catalog.
    enlarged: bool = false,
    shared: shared.Shared = .{},
    specimens: registry.States = .{},
    views: views.States = .{},
    index: catalog.Index = .{},

    pub fn reset(app: *App) void {
        app.* = .{ .view = app.view, .index = app.index };
    }
};

const padding = 12;
const page_width = 1120 + 2 * padding;
const instrument_width = @import("instrument/root.zig").width;
const consoles_width = @import("consoles/root.zig").width;
const templates_width = @import("templates/root.zig").width;

/// Fonts for the compositions, beyond the one that the library bundles.
pub const fonts = struct {
    pub const dot_gothic = "DotGothic16";
    pub const plex_mono = "IBM Plex Mono";
};

/// Call once, when the window exists.
pub fn init() void {
    totemui.theme.install();
    addFont(fonts.dot_gothic, @embedFile("fonts/DotGothic16-Regular.ttf"));
    addFont(fonts.plex_mono, @embedFile("fonts/IBMPlexMono-Regular.ttf"));
}

fn addFont(family: []const u8, bytes: []const u8) void {
    dvui.addFont(family, bytes, null) catch |err| dvui.logError(@src(), err, "could not load {s}", .{family});
}

/// Draw one frame into the whole window.
pub fn frame(app: *App) void {
    drawPage(app, dvui.windowRect());
}

/// Draw one frame of the page into part of the window.
pub fn drawPage(app: *App, area: dvui.Rect.Natural) void {
    const back = background(@src(), area);
    defer back.deinit();

    // Some compositions are wider than the other pages. They get their width where the window has it.
    const wanted: f32 = switch (app.view) {
        .instrument => instrument_width + 2 * padding,
        .consoles => consoles_width + 2 * padding,
        .templates => templates_width + 2 * padding,
        else => page_width,
    };
    if (app.view == .home) return drawHome(app);
    const width = @min(wanted, area.w);
    const page = layout.column(@src(), .{ .gap = 16 }, .{
        .rect = .{ .x = @floor((area.w - width) / 2), .y = 0, .w = width, .h = area.h },
        .padding = .all(padding),
    });
    defer page.deinit();
    header.draw(app);
    switch (app.view) {
        .catalog, .recipes, .parallax => catalog.draw(app),
        else => {
            const scroll = dvui.scrollArea(@src(), .{ .vertical_bar = .auto_overlay }, .{
                .expand = .both,
                .background = false,
                .id_extra = @backingInt(app.view),
            });
            defer scroll.deinit();
            views.draw(app.view, &app.views, &app.shared);
        },
    }
}

/// The first view has a header of its own and takes the whole window.
fn drawHome(app: *App) void {
    const scroll = dvui.scrollArea(@src(), .{ .vertical_bar = .auto_overlay }, .{ .expand = .both, .background = false });
    defer scroll.deinit();
    views.draw(.home, &app.views, &app.shared);
    if (app.shared.open) |view| app.view = view;
    app.shared.open = null;
}

fn background(src: std.lang.SourceLocation, area: dvui.Rect.Natural) *dvui.BoxWidget {
    return dvui.box(src, .{}, .{
        .rect = .{ .x = area.x, .y = area.y, .w = area.w, .h = area.h },
        .background = true,
        .color_fill = .{ .color = totemui.theme.current().ink },
    });
}

/// Draw a single specimen, at the width it has in the catalog.
pub fn drawSpecimen(app: *App, index: usize, area: dvui.Rect.Natural) void {
    const back = background(@src(), area);
    defer back.deinit();
    catalog.drawAlone(app, index);
}

/// The tag of a specimen's cell.
pub const cellTag = catalog.cellTag;

test {
    _ = @import("chrome.zig");
    _ = registry;
    _ = shared;
    _ = views;
}
