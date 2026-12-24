//! The catalog: an index beside a grid with every specimen, or beside a page of compositions.
const std = @import("std");
const totemui = @import("totemui");
const chrome = @import("chrome.zig");
const registry = @import("registry.zig");
const views = @import("views.zig");
const App = @import("root.zig").App;
const View = views.View;

const dvui = totemui.dvui;
const layout = totemui.kit.layout;
const theme = totemui.theme;

const index_width = 188;
/// Space between the index and the stage. The bar that scrolls the index is in it.
const gap = 28;
const bar_width = 14;
/// Below this width the index folds away.
const narrow = 752;
const cell_min_width = 220;

const Group = struct { stream: registry.Stream, title: []const u8, tone: totemui.Tone };
const groups = [_]Group{
    .{ .stream = .signal, .title = "SIGNALS", .tone = .blue },
    .{ .stream = .readout, .title = "READOUTS", .tone = .green },
    .{ .stream = .helper, .title = "HELPERS", .tone = .pink },
};

/// Pages that the index leads to after the specimens, in the order of totemui-react.
const compositions = [_]struct { view: View, name: []const u8 }{
    .{ .view = .recipes, .name = "Recipes" },
    .{ .view = .parallax, .name = "Parallax" },
    .{ .view = .templates, .name = "Templates" },
};
/// The arrow keys travel over the specimens and the recipes.
const stops = registry.entries.len + 1;

/// Where the reader is in the catalog.
pub const Index = struct {
    selected: usize = 0,
    /// Scroll to the selected specimen once its place is known.
    reveal: bool = false,
    /// Where the selected specimen was in the last frame of scrolling to it.
    place: ?f32 = null,
    /// On a narrow window, whether the index is unfolded.
    open: bool = false,
    scroll: dvui.ScrollInfo = .{},
    /// Physical position of the top of the visible stage.
    stage_top: f32 = 0,
    /// The link that an arrow key moves the focus to.
    focus: ?usize = null,
    /// The view of the last frame. Changing it ends the magnification.
    view: View = .catalog,
};

pub fn draw(app: *App) void {
    defer if (app.shared.open) |view| {
        app.view = view;
        app.shared.open = null;
    };
    if (app.index.view != app.view) {
        app.index.view = app.view;
        app.enlarged = false;
    }
    if (dvui.parentGet().data().contentRect().w >= narrow) {
        const columns = layout.row(@src(), .{ .gap = gap - bar_width, .cross = .stretch }, .{ .expand = .both });
        defer columns.deinit();
        drawIndex(app, .{ .min_size_content = .{ .w = index_width + bar_width }, .max_size_content = .width(index_width + bar_width), .expand = .vertical });
        drawStage(app);
    } else {
        const action = if (app.index.open) "INDEX -" else "INDEX +";
        const fold = totemui.button(@src(), .{ .action = action }, .{ .label = .{ .text = "Catalog index" } });
        if (fold.clicked != null) app.index.open = !app.index.open;
        if (app.index.open) drawIndex(app, .{
            .min_size_content = .{ .h = 200 },
            .max_size_content = .height(200),
            .expand = .horizontal,
        });
        drawStage(app);
    }
}

fn drawIndex(app: *App, opts: dvui.Options) void {
    const bare: dvui.Options = .{ .background = false, .role = .navigation, .label = .{ .text = "Catalog" } };
    const scroll = dvui.scrollArea(@src(), .{ .vertical_bar = .auto_overlay }, bare.override(opts));
    defer scroll.deinit();
    const list = layout.column(@src(), .{ .gap = 1 }, .{ .expand = .horizontal, .margin = .{ .w = bar_width } });
    defer list.deinit();
    for (groups, 0..) |group, g| {
        const counted = layout.row(@src(), .{ .justify = .between }, .{
            .id_extra = g,
            .expand = .horizontal,
            .margin = .{ .y = 10, .h = 3 },
        });
        chrome.note(@src(), group.title);
        chrome.note(@src(), chrome.print("{d}", .{countOf(group.stream)}));
        counted.deinit();
        inline for (registry.entries, 0..) |entry, i| if (entry.stream == group.stream) {
            var wd: dvui.WidgetData = undefined;
            const followed = chrome.link(@src(), .{
                .text = entry.name,
                .code = entry.code,
                .current = app.view == .catalog and app.index.selected == i,
            }, .{ .id_extra = i, .expand = .horizontal, .tag = "index-" ++ entry.id, .data_out = &wd });
            travel(&app.index, i, &wd);
            if (followed) {
                app.view = .catalog;
                app.index.selected = i;
                app.index.reveal = true;
                app.index.open = false;
                app.enlarged = false;
            }
        };
    }
    totemui.kit.text.draw(@src(), "COMPOSITIONS", .{ .color = theme.tone(.muted) }, .{ .margin = .{ .y = 10, .h = 3 } });
    inline for (compositions, 0..) |composition, i| {
        var wd: dvui.WidgetData = undefined;
        const followed = chrome.link(@src(), .{
            .text = composition.name,
            .current = app.view == composition.view,
        }, .{ .id_extra = i, .expand = .horizontal, .tag = "index-" ++ composition.name, .data_out = &wd });
        if (composition.view == .recipes) travel(&app.index, stops - 1, &wd);
        if (followed) {
            app.view = composition.view;
            app.index.open = false;
        }
    }
}

/// Move the focus between links with the keyboard. Every stop of the index calls this after it drew.
fn travel(index: *Index, stop: usize, wd: *dvui.WidgetData) void {
    if (index.focus == stop) {
        index.focus = null;
        dvui.focusWidget(wd.id, null, null);
        dvui.scrollTo(.{ .screen_rect = wd.borderRectScale().r });
    }
    if (dvui.focusedWidgetId() != wd.id) return;
    for (dvui.events()) |*event| {
        if (event.evt != .key or !dvui.eventMatchSimple(event, wd)) continue;
        const key = event.evt.key;
        if (key.action == .up) continue;
        index.focus = switch (key.code) {
            .down, .right => @min(stop + 1, stops - 1),
            .up, .left => stop -| 1,
            .home => 0,
            .end => stops - 1,
            else => continue,
        };
        event.handle(@src(), wd);
        dvui.refresh(null, @src(), wd.id);
    }
}

fn countOf(stream: registry.Stream) usize {
    return switch (stream) {
        inline else => |known| comptime registry.count(known),
    };
}

fn drawStage(app: *App) void {
    switch (app.view) {
        .recipes, .parallax => {
            const scroll = dvui.scrollArea(@src(), .{ .vertical_bar = .auto_overlay }, .{
                .expand = .both,
                .background = false,
                .id_extra = @backingInt(app.view),
            });
            defer scroll.deinit();
            views.draw(app.view, &app.views, &app.shared);
        },
        .home, .catalog, .templates, .instrument, .consoles => drawSpecimens(app),
    }
}

fn drawSpecimens(app: *App) void {
    const scroll = dvui.scrollArea(@src(), .{
        .scroll_info = &app.index.scroll,
        .vertical_bar = .auto_overlay,
    }, .{ .expand = .both, .background = false });
    defer scroll.deinit();
    app.index.stage_top = scroll.data().contentRectScale().r.y;

    var magnification: f32 = if (app.enlarged) 2 else 1;
    const scale = dvui.scale(@src(), .{ .scale = &magnification }, .{ .expand = .horizontal });
    defer scale.deinit();
    const stage = layout.column(@src(), .{}, .{ .expand = .horizontal });
    defer stage.deinit();
    inline for (groups, 0..) |group, i| {
        totemui.label(@src(), .{ .text = group.title, .tone = group.tone, .om = .{ .rule = true } }, .{
            .id_extra = i,
            .margin = .{ .y = 6, .h = 4 },
        });
        drawGrid(app, group.stream);
    }
}

/// Cells in as many equal columns as fit. Cells of a row share the height of the tallest.
fn drawGrid(app: *App, comptime stream: registry.Stream) void {
    const grid = layout.column(@src(), .{}, .{
        .id_extra = @backingInt(stream),
        .expand = .horizontal,
        .margin = .{ .h = 8 },
        .padding = .{ .x = 1, .y = 1 },
    });
    defer grid.deinit();
    const room = grid.wd.contentRect().w;
    const columns: usize = @intFromFloat(@max(1, @floor(room / cell_min_width)));
    const column_width = @floor(room / @as(f32, @floatFromInt(columns)));

    var row: ?*layout.Flex = null;
    var used: usize = 0;
    inline for (registry.entries, 0..) |entry, i| if (entry.stream == stream) {
        const span = @min(columns, switch (entry.span) {
            .one => 1,
            .two => 2,
            .full => columns,
        });
        if (row == null or used + span > columns) {
            if (row) |done| done.deinit();
            row = layout.row(@src(), .{ .cross = .stretch }, .{ .id_extra = i });
            used = 0;
        }
        used += span;
        drawCell(app, entry, i, column_width * @as(f32, @floatFromInt(span)));
    };
    if (row) |done| done.deinit();
    drawEdges(&grid.wd, column_width * @as(f32, @floatFromInt(columns)));
}

/// The top and left borders of the grid. Every cell brings its right and bottom ones.
fn drawEdges(wd: *dvui.WidgetData, width: f32) void {
    var painter: totemui.kit.pixels.Painter = .init(wd.borderRectScale());
    painter.rect(0, 0, width + 1, 1, theme.current().line);
    painter.rect(0, 0, 1, wd.borderRect().h, theme.current().line);
    painter.finish();
}

pub fn cellTag(comptime entry: registry.Entry) []const u8 {
    return "component-" ++ entry.id;
}

fn drawCell(app: *App, comptime entry: registry.Entry, index: usize, width: f32) void {
    const padding: dvui.Rect = .{ .x = 8, .y = 6, .w = 9, .h = 9 };
    const content = width - padding.x - padding.w;
    const cell = layout.column(@src(), .{}, .{
        .id_extra = index,
        .tag = cellTag(entry),
        .role = .group,
        .label = .{ .text = entry.name },
        .padding = padding,
        .min_size_content = .{ .w = content },
        .max_size_content = .width(content),
    });
    defer cell.deinit();
    drawCellEdges(&cell.wd);
    if (app.index.reveal and app.index.selected == index) reveal(app, &cell.wd);
    {
        const heading = layout.row(@src(), .{ .gap = 4, .line_gap = 4, .justify = .between, .wrap = true }, .{
            .expand = .horizontal,
            .margin = .{ .h = 4 },
        });
        defer heading.deinit();
        {
            const name = layout.row(@src(), .{ .gap = 4 }, .{});
            defer name.deinit();
            totemui.kit.text.draw(@src(), comptime chrome.capitals(entry.name), .{ .color = theme.tone(.paper) }, .{});
            chrome.note(@src(), entry.code);
        }
        const reset = totemui.button(@src(), .{ .action = "RESET" }, .{ .label = .{ .text = "Reset " ++ entry.name } });
        if (reset.clicked != null) registry.reset(entry, &app.specimens, &app.shared);
    }
    const body = layout.column(@src(), .{ .gap = 6 }, .{ .expand = .horizontal });
    defer body.deinit();
    registry.draw(entry, &app.specimens, &app.shared);
}

fn drawCellEdges(wd: *dvui.WidgetData) void {
    const size = wd.borderRect().size();
    const line = theme.current().line;
    var painter: totemui.kit.pixels.Painter = .init(wd.borderRectScale());
    painter.rect(size.w - 1, 0, 1, size.h, line);
    painter.rect(0, size.h - 1, size.w, 1, line);
    painter.finish();
}

fn reveal(app: *App, wd: *dvui.WidgetData) void {
    const scroll = &app.index.scroll;
    const top = scroll.viewport.y + (wd.borderRectScale().r.y - app.index.stage_top) / dvui.windowNaturalScale();
    // A stage that just came back needs a few frames to know its size. Follow until the place holds.
    const settled = app.index.place == top and !dvui.firstFrame(wd.id);
    app.index.place = if (settled) null else top;
    app.index.reveal = !settled;
    scroll.scrollToOffset(.vertical, top);
    if (!settled) dvui.refresh(null, @src(), wd.id);
}

/// One specimen outside the grid, at the width it has on a page of full size.
pub fn drawAlone(app: *App, index: usize) void {
    inline for (registry.entries, 0..) |entry, i| if (i == index) drawCell(app, entry, i, switch (entry.span) {
        .one => 225,
        .two => 450,
        .full => 903,
    });
}
