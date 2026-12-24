//! The frame around a console: its masthead, its shortcuts and its deck of panels.
const std = @import("std");
const totemui = @import("totemui");

const dvui = totemui.dvui;
const layout = totemui.kit.layout;
const theme = totemui.theme;

/// From this width on the panels of a deck form a grid. Below it they stack.
pub const wide = 1200;

const heading: totemui.kit.text.Face = .{ .size = 13.1 };

pub const Props = struct {
    number: []const u8,
    title: []const u8,
    /// The instrument that the console runs.
    instrument: []const u8,
    keys: []const totemui.readouts.face_keys.Key,
    status: []const u8,
    clock: *const totemui.Clock,
};

/// A console takes the focus when someone clicks between its controls, so that its shortcuts work.
pub const Console = struct {
    box: *layout.Flex,
    before: dvui.Id,

    pub fn init(src: std.lang.SourceLocation, tag: []const u8, title: []const u8) Console {
        const before = dvui.lastFocusedIdInFrame();
        return .{ .before = before, .box = layout.column(src, .{ .gap = 2 }, .{
            .expand = .horizontal,
            .role = .region,
            .label = .{ .text = title },
            .tag = tag,
        }) };
    }

    pub fn masthead(_: *const Console, props: Props) void {
        const row = layout.row(@src(), .{ .gap = 6, .line_gap = 2, .cross = .center, .wrap = true }, .{ .expand = .horizontal });
        defer row.deinit();
        {
            const name = layout.row(@src(), .{ .gap = heading.width(" ") }, .{ .expand = .horizontal, .gravity_y = 0.5 });
            defer name.deinit();
            totemui.kit.text.draw(@src(), props.number, .{
                .face = heading,
                .line = 16,
                .color = theme.current().ink,
                .background = theme.tone(.paper),
            }, .{ .padding = .{ .x = 2, .w = 2 } });
            totemui.kit.text.draw(@src(), props.title, .{ .face = heading, .line = 16, .color = theme.tone(.paper) }, .{ .role = .heading });
        }
        totemui.header(@src(), .{ .title = props.instrument, .om = .{
            .keys = .{ .with = .{ .keys = props.keys } },
            .status = .{ .text = props.status },
            .readouts = .{ .with = .{ .simulation = .{ .number = 15 }, .motion = .{ .number = props.clock.fps.rate() } } },
        } }, .{});
    }

    /// The index of the key that was pressed while the focus is inside. Call it after the controls,
    /// which come first.
    pub fn pressed(console: *const Console, keys: []const totemui.readouts.face_keys.Key) ?usize {
        const wd = &console.box.wd;
        for (dvui.events()) |*event| {
            if (event.evt != .mouse or event.evt.mouse.action != .focus or !dvui.eventMatchSimple(event, wd)) continue;
            event.handle(@src(), wd);
            dvui.focusWidget(wd.id, null, event.num);
        }
        const inside = totemui.focusWithin(console.before);
        for (keys, 0..) |key, i| {
            const chord = totemui.Chord.parse(key.key) catch continue;
            if (totemui.pressed(chord, .{ .when = inside })) return i;
        }
        return null;
    }

    pub fn deinit(console: *const Console) void {
        console.box.deinit();
    }
};

/// Panels in a grid, or stacked in the order that they are drawn.
pub const Deck = struct {
    box: *layout.Flex,
    grid: bool,

    pub fn init(src: std.lang.SourceLocation, grid: bool, height: f32) Deck {
        return .{ .grid = grid, .box = layout.column(src, .{ .gap = 1 }, .{
            .expand = .horizontal,
            .min_size_content = if (grid) .height(height) else null,
        }) };
    }

    pub fn deinit(deck: *const Deck) void {
        deck.box.deinit();
    }

    /// Open a panel. `area` is its place in the grid.
    pub fn cell(deck: *const Deck, src: std.lang.SourceLocation, title: []const u8, area: dvui.Rect) Cell {
        const place = layout.column(src, .{}, .{
            .rect = if (deck.grid) area else null,
            .expand = if (deck.grid) null else .horizontal,
        });
        const panel = totemui.panel(@src(), .{
            .title = title,
            .title_fills = true,
            // The content goes up to the right border.
            .margin = .{ .x = 1, .y = 2, .h = 1 },
        }, .{ .expand = .both });
        const content = layout.column(@src(), .{ .gap = 2 }, .{ .expand = .both });
        // Whatever is too large for its panel ends there.
        return .{ .place = place, .panel = panel, .content = content, .clip = dvui.clip(content.wd.contentRectScale().r) };
    }
};

pub const Cell = struct {
    place: *layout.Flex,
    panel: *totemui.readouts.panel.Panel,
    content: *layout.Flex,
    clip: dvui.Rect.Physical,

    pub fn deinit(cell: *const Cell) void {
        dvui.clipSet(cell.clip);
        cell.content.deinit();
        cell.panel.deinit();
        cell.place.deinit();
    }
};

/// A line that wraps in a narrow panel.
pub fn line(src: std.lang.SourceLocation, cross: layout.Align) *layout.Flex {
    return layout.row(src, .{ .gap = 2, .line_gap = 2, .cross = cross, .wrap = true }, .{ .expand = .horizontal });
}

/// `print` on the frame's arena.
pub const print = @import("../chrome.zig").print;

/// Wide enough for the longest action of the consoles.
pub const pad_width = 72;

/// A pad with its key beside it. Returns whether it was hit.
pub fn pad(src: std.lang.SourceLocation, action: []const u8, key: totemui.readouts.face_keys.Key, opts: dvui.Options) bool {
    return totemui.triggerPad(src, .{
        .action = action,
        .width = pad_width,
        .face = .{ .tracking = 0 },
        .om = .{ .binding = .{ .with = .{ .input = .key, .keys = &.{key.key}, .face = key.face } } },
    }, opts).hit != null;
}
