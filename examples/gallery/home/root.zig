//! The first thing to see: a panel with most of the library on one face, and the consoles under it.
//! Port of totemui-react's `src/demo/landing`, without its README.
//!
//! `panel.zig` and `spiral.zig` hold what moves, and `place.zig` where things go. They draw nothing.
const std = @import("std");
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const consoles = @import("../consoles/root.zig");
const header = @import("../header.zig");
const panel = @import("panel.zig");
const places = @import("place.zig");
const sections = @import("sections.zig");
const Shared = @import("../shared.zig").Shared;
const View = @import("../views.zig").View;

const dvui = totemui.dvui;
const layout = totemui.kit.layout;

pub const State = panel.State;

const side = 6;

/// The consoles are the ones of the `consoles` view, with the same state.
pub fn draw(state: *State, instruments: *consoles.State, shared: *Shared) void {
    state.open(dvui.reduce_motion);
    const page = layout.column(@src(), .{}, .{ .expand = .horizontal });
    defer page.deinit();
    const room = page.wd.contentRect().w;
    var scale: f32 = if (state.twice) 2 else 1;
    const width = @min(places.full * scale + 2 * side, room);
    {
        const main = layout.column(@src(), .{}, .{
            .min_size_content = .width(width - 2 * side),
            .max_size_content = .width(width - 2 * side),
            .gravity_x = 0.5,
            .padding = .{ .x = side, .y = 8, .w = side, .h = 8 },
            .role = .main,
        });
        defer main.deinit();
        drawHeader(state, shared, room);
        const stage = dvui.scale(@src(), .{ .scale = &scale }, .{});
        defer stage.deinit();
        drawPanel(state, &shared.clock, @floor((width - 2 * side) / scale));
    }
    inline for (panel.triggers, 0..) |trigger, i| if (totemui.shortcut(trigger.key, .{})) state.hit(i);

    const list = layout.column(@src(), .{}, .{
        .min_size_content = .width(@min(consoles.width, room)),
        .max_size_content = .width(@min(consoles.width, room)),
        .gravity_x = 0.5,
    });
    defer list.deinit();
    consoles.draw(instruments, shared);
}

fn drawPanel(state: *State, clock: *totemui.Clock, room: f32) void {
    const plan = places.plan(room);
    // The narrowest panel scrolls sideways.
    var scroll = dvui.scrollArea(@src(), .{ .vertical = .none, .horizontal = .auto, .horizontal_bar = .auto_overlay }, .{
        .min_size_content = .{ .w = room, .h = plan.size.h },
        .max_size_content = .size(.{ .w = room, .h = plan.size.h }),
        .background = false,
    });
    defer scroll.deinit();
    const field = layout.column(@src(), .{}, .{
        .min_size_content = .{ .w = plan.size.w, .h = plan.size.h },
        .gravity_x = 0.5,
        .tag = "home-field",
    });
    defer field.deinit();
    move(state, clock, field.wd.visible());
    var iterator = @constCast(&plan.places).iterator();
    while (iterator.next()) |entry| {
        const section = entry.key;
        const size = section.size();
        const title = sections.title(section);
        const box = layout.column(@src(), .{}, .{
            .id_extra = @backingInt(section),
            .rect = .{ .x = entry.value.x, .y = entry.value.y, .w = size.w, .h = size.h },
            .role = if (title != null) .region else null,
            .label = if (title) |text| .{ .text = text } else null,
        });
        defer box.deinit();
        sections.draw(section, state, clock);
    }
}

/// Off screen, the panel holds its place and picks up from there: nothing asks the clock, so the
/// app comes to rest.
fn move(state: *State, clock: *totemui.Clock, visible: bool) void {
    if (!visible) return;
    if (state.scanning and !dvui.reduce_motion and clock.tick(.readout) > 0) state.frame += 1;
    if (state.timeline.playback == .playing) state.advance(clock.tick(.motion));
}

const links = [_]struct { text: []const u8, to: union(enum) { view: View, url: []const u8 } }{
    .{ .text = "CATALOG", .to = .{ .view = .catalog } },
    .{ .text = "RECIPES", .to = .{ .view = .recipes } },
    .{ .text = "TEMPLATES", .to = .{ .view = .templates } },
    .{ .text = "PARALLAX", .to = .{ .view = .parallax } },
    .{ .text = "FIGMA", .to = .{ .url = "https://www.figma.com/design/tuosG9NRmJjFBGFJ4oTAMQ" } },
    .{ .text = "GITHUB", .to = .{ .url = "https://github.com/Mario-SO/totemui-react" } },
};

const magnifications = [_]totemui.signals.selector.Option{ .{ .id = "1", .label = "1×" }, .{ .id = "2", .label = "2×" } };

fn drawHeader(state: *State, shared: *Shared, room: f32) void {
    const compact = room <= 727;
    var links_width: f32 = 4 * (links.len - 1);
    for (links) |link| links_width += totemui.kit.text.body.width(link.text);
    const row = layout.row(@src(), .{ .gap = 4, .line_gap = 4, .cross = .center, .wrap = true }, .{
        .expand = .horizontal,
        .margin = .{ .h = if (compact) 10 else 7 },
    });
    defer row.deinit();
    header.drawTitle();
    if (!compact) header.drawLegend(4);
    {
        const nav = layout.row(@src(), .{ .gap = 4, .line_gap = 4, .cross = .center, .justify = .center, .wrap = true }, .{
            .min_size_content = .width(@min(links_width, row.wd.contentRect().w - 6)),
            .margin = .{ .x = 6 },
            .role = .navigation,
        });
        defer nav.deinit();
        for (links, 0..) |link, i| {
            const followed = chrome.link(@src(), .{ .text = link.text, .lights_up = true }, .{ .id_extra = i, .tag = chrome.print("home-link-{s}", .{link.text}) });
            if (followed) switch (link.to) {
                .view => |view| shared.open = view,
                .url => |url| _ = dvui.openURL(.{ .url = url }),
            };
        }
    }
    const settings = layout.row(@src(), .{ .gap = 8, .cross = .center, .justify = .end }, .{ .expand = .horizontal });
    defer settings.deinit();
    var id: []const u8 = if (state.twice) "2" else "1";
    const zoom = totemui.selector(@src(), .{ .label = "Demo magnification", .options = &magnifications, .value = &id }, .{ .tag = "home-magnification" });
    if (zoom.changed) state.twice = std.mem.eql(u8, id, "2");
    chrome.fpsWith(@src(), .{ .label = "Motion FPS", .fill = .blue, .face = .{ .size = 13 } }, &shared.clock);
}

test {
    _ = panel;
    _ = places;
    _ = @import("spiral.zig");
}
