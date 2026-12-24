//! The board: the parts of the instrument at twice their size, set in the fonts of the original.
const std = @import("std");
const totemui = @import("totemui");
const channel = @import("channel.zig");
const data = @import("data.zig");
const fonts = @import("../root.zig").fonts;
const scanner = @import("scanner.zig");
const tracking = @import("tracking.zig");
const Shared = @import("../shared.zig").Shared;

const dvui = totemui.dvui;
const layout = totemui.kit.layout;
const theme = totemui.theme;
const Face = totemui.kit.text.Face;
const Item = totemui.readouts.idea_wheel.Item;

pub const State = struct { direction: []const u8 = "expand" };

pub const width = 1248;
/// Width of the board with its panels below each other, for a page without room for half of it.
const slim_width = 640;

const title_face: Face = .{ .family = fonts.dot_gothic, .size = 32, .cap = 0.787, .ascent = 1.16, .descent = 0.288 };
const plate_face: Face = .{ .family = fonts.dot_gothic, .size = 16, .cap = 0.787, .ascent = 1.16, .descent = 0.288 };
const small_face: Face = .{ .family = fonts.plex_mono, .size = 12, .cap = 0.698, .ascent = 1.025, .descent = 0.275 };
const edition_face: Face = .{ .family = fonts.plex_mono, .size = 14, .cap = 0.698, .ascent = 1.025, .descent = 0.275, .tracking = 0 };

pub fn draw(state: *State, shared: *Shared) void {
    const room = dvui.parentGet().data().contentRect().w;
    const slim = room < width / 2;
    var zoom: f32 = if (room >= width) 1 else 0.5;
    const scale = dvui.scale(@src(), .{ .scale = &zoom }, .{ .gravity_x = 0.5 });
    defer scale.deinit();
    const padding: f32 = if (slim) 8 else 32;
    const content = (if (slim) @as(f32, slim_width) else width) - 2 * padding;
    const board = layout.column(@src(), .{ .gap = 20 }, .{
        .tag = "board",
        .padding = .all(padding),
        .min_size_content = .width(content),
        .max_size_content = .width(content),
    });
    defer board.deinit();

    drawTitle(slim);
    drawBlock(@src(), theme.current().line, .{ .expand = .horizontal, .min_size_content = .height(1) });
    {
        const settings = bar(@src(), slim, 0);
        defer settings.deinit();
        {
            const twice: Twice = .init(@src());
            defer twice.deinit();
            var om = data.header;
            om.readouts = .{ .with = .{ .simulation = .{ .number = 15 }, .motion = .{ .number = 14 } } };
            totemui.header(@src(), .{ .title = "TOTEMUI", .om = om }, .{});
        }
        const twice: Twice = .init(@src());
        defer twice.deinit();
        totemui.controls(@src(), .{ .layout = .@"inline", .palette = "GLACIER", .motion = "15 FPS", .variants = "PX 5" }, .{});
    }
    drawPanels(state, &shared.clock, slim);

    const footer = bar(@src(), slim, 0);
    defer footer.deinit();
    {
        const twice: Twice = .init(@src());
        defer twice.deinit();
        totemui.faceKeys(@src(), .{ .title = "TOTEMUI", .keys = &data.keys }, .{});
    }
    const selection = layout.row(@src(), .{ .gap = 16, .cross = .center }, .{});
    defer selection.deinit();
    drawNote("SELECTED");
    const twice: Twice = .init(@src());
    defer twice.deinit();
    const index = Item.find(&data.directions, state.direction) orelse 0;
    totemui.wheelSlot(@src(), .{ .label = data.directions[index].label }, .{ .tag = "board-selected" });
}

/// Things at both ends of a line. A slim board breaks it.
fn bar(src: std.lang.SourceLocation, slim: bool, height: f32) *layout.Flex {
    return layout.row(src, .{ .gap = 16, .line_gap = 16, .cross = .center, .justify = .between, .wrap = slim }, .{
        .expand = .horizontal,
        .min_size_content = .height(height),
    });
}

/// The components were drawn at half the size of the board.
const Twice = struct {
    scale: *dvui.ScaleWidget,

    var factor: f32 = 2;

    fn init(src: std.lang.SourceLocation) Twice {
        factor = 2;
        return .{ .scale = dvui.scale(src, .{ .scale = &factor }, .{}) };
    }

    fn deinit(twice: Twice) void {
        twice.scale.deinit();
    }
};

fn drawTitle(slim: bool) void {
    const row = bar(@src(), slim, if (slim) 0 else 58);
    defer row.deinit();
    totemui.kit.text.draw(@src(), "TOTEMUI  /  BOARD", .{ .face = title_face, .line = 40, .color = theme.tone(.paper) }, .{});
    const edition = layout.row(@src(), .{ .gap = 16, .cross = .center }, .{});
    defer edition.deinit();
    totemui.kit.text.draw(@src(), "01   INSTRUMENT     /     FACE", .{
        .face = edition_face,
        .line = 20,
        .color = theme.tone(.muted),
    }, .{});
    for ([_]totemui.Tone{ .blue, .green, .red, .pink }, 0..) |tone, i| {
        drawBlock(@src(), theme.tone(tone), .{ .id_extra = i, .min_size_content = .all(16) });
    }
}

/// A plain rectangle.
fn drawBlock(src: std.lang.SourceLocation, color: dvui.Color, opts: dvui.Options) void {
    var wd: dvui.WidgetData = .init(src, .{}, opts);
    wd.register();
    const size = wd.contentRect().size();
    var painter: totemui.kit.pixels.Painter = .init(wd.contentRectScale());
    painter.rect(0, 0, size.w, size.h, color);
    painter.finish();
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

fn drawNote(words: []const u8) void {
    totemui.kit.text.draw(@src(), words, .{ .face = small_face, .line = 16, .color = theme.tone(.muted) }, .{});
}

fn drawPanels(state: *State, clock: *totemui.Clock, slim: bool) void {
    const panels = layout.column(@src(), .{ .gap = 20 }, .{ .expand = .horizontal });
    defer panels.deinit();
    {
        const line = lineOf(@src(), slim);
        defer line.deinit();
        {
            const panel: Panel = .init(@src(), "01  IDEA WHEEL", slim, .first, 22);
            defer panel.deinit();
            drawNote("8 SLOTS");
            const sample = panel.sample(@src());
            defer sample.deinit();
            const twice: Twice = .init(@src());
            defer twice.deinit();
            _ = totemui.wheelSelector(@src(), .{
                .label = "Idea direction",
                .items = &data.directions,
                .value = &state.direction,
            }, .{ .tag = "board-wheel" });
        }
        const panel: Panel = .init(@src(), "02  SCOPE", slim, .second, 22);
        defer panel.deinit();
        drawNote("5 TARGETS");
        const sample = panel.sample(@src());
        defer sample.deinit();
        const twice: Twice = .init(@src());
        defer twice.deinit();
        tracking.draw(@src(), .{ .clock = clock, .angle = 0 }, .{});
    }
    const line = lineOf(@src(), slim);
    defer line.deinit();
    {
        const panel: Panel = .init(@src(), "03  SCANNER", slim, .first, 22);
        defer panel.deinit();
        totemui.live(@src(), .{ .state = .live }, .{});
        const sample = panel.sample(@src());
        defer sample.deinit();
        const twice: Twice = .init(@src());
        defer twice.deinit();
        scanner.draw(@src());
    }
    const panel: Panel = .init(@src(), "04  SIGNAL", slim, .second, 18);
    defer panel.deinit();
    drawNote("CH 03");
    const sample = panel.sample(@src());
    defer sample.deinit();
    const twice: Twice = .init(@src());
    defer twice.deinit();
    channel.draw(@src(), .{});
}

fn lineOf(src: std.lang.SourceLocation, slim: bool) *layout.Flex {
    const across: dvui.Options = .{ .expand = .horizontal };
    return if (slim) layout.column(src, .{ .gap = 20 }, across) else layout.row(src, .{ .gap = 20 }, across);
}

/// A plate with a title. Draw a note for the end of its line first, then the content in a `sample`.
const Panel = struct {
    plate: *layout.Flex,
    heading: *layout.Flex,

    const Column = enum { first, second };

    fn init(src: std.lang.SourceLocation, title: []const u8, slim: bool, column: Column, padding: f32) Panel {
        const content: f32 = (if (slim) slim_width - 2 * 8 else switch (column) {
            .first => @as(f32, 540),
            .second => 624,
        }) - 2 * 16;
        const plate = layout.column(src, .{ .gap = 12 }, .{
            .role = .group,
            .label = .{ .text = title },
            .padding = .{ .x = 16, .y = padding, .w = 16, .h = padding },
            .min_size_content = .width(content),
            .max_size_content = .width(content),
            .background = true,
            .color_fill = .{ .color = theme.current().panel },
        });
        const heading = bar(@src(), false, 28);
        totemui.kit.text.draw(@src(), title, .{
            .face = plate_face,
            .line = 20,
            .color = theme.current().ink,
            .background = theme.tone(.paper),
        }, .{ .padding = .{ .x = 6, .y = 2, .w = 5, .h = 2 } });
        return .{ .plate = plate, .heading = heading };
    }

    /// End the heading and start the content, in the middle of the plate.
    fn sample(panel: Panel, src: std.lang.SourceLocation) *layout.Flex {
        panel.heading.deinit();
        return layout.row(src, .{ .justify = .center }, .{ .expand = .horizontal });
    }

    fn deinit(panel: Panel) void {
        panel.plate.deinit();
    }
};
