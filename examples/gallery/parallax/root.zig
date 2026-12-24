//! Parallax: the same channel strip standing still, before a moving backdrop, and with every part
//! on a layer of its own.
const std = @import("std");
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const copies = @import("copies.zig");
const Shared = @import("../shared.zig").Shared;

const dvui = totemui.dvui;
const layout = totemui.kit.layout;

pub const State = struct {
    level: Shared.Level = .{},
    monitor: bool = true,
    motion: bool = true,
    view: enum { compare, still, decor, live } = .compare,
    source: enum { pointer, manual, tilt, pad } = .pointer,
    depth: copies.Depth = .full,
    pad: totemui.Point = .{ .x = 0, .y = 0 },
};

const travel = 4;
const manual: totemui.Point = .{ .x = 0.6, .y = -0.4 };
const note = "Still keeps every part fixed. Decorative moves only the backdrop and marks. Live puts " ++
    "Channel Strip controls and readouts on separate interactive layers. Drag the live gain fader or " ++
    "toggle its switch; pointer math stays on the stationary parent.";

/// The settings fit on one line from here.
const one_line = 692;
/// Two copies fit side by side from here.
const two_copies = 860;

pub fn draw(state: *State, shared: *Shared) void {
    // The backdrops hang over the edges of the page, and the scroll area would cut them off.
    const clip = dvui.clipGet();
    defer dvui.clipSet(clip);
    dvui.clipSet(clip.outset(.{ .x = dvui.windowNaturalScale() * 4, .w = dvui.windowNaturalScale() * 12 }));

    const page = layout.column(@src(), .{}, .{ .expand = .horizontal });
    defer page.deinit();
    const room = page.wd.contentRect().w;
    drawSettings(state, room);
    totemui.kit.text.paragraph(@src(), note, .{ .color = totemui.theme.tone(.muted) }, .{
        .expand = if (room < note_width) .horizontal else .none,
        .min_size_content = .width(if (room < note_width) 0 else note_width),
        .margin = .{ .h = 16 },
    });
    if (state.source == .pad) _ = totemui.xyPad(@src(), .{
        .label = "Parallax pad",
        .value = &state.pad,
        .om = .{ .axis_labels = .on, .coordinates = .on },
    }, .{ .tag = "parallax-pad" });

    const across = state.view == .compare and room >= two_copies;
    // Half of the page and its gap. The frame is wider, and only its padding overlaps.
    const half = @round((room - 28) / 2) + 28;
    const scene: copies.Scene = .{
        .strip = .{
            .level = &state.level,
            .monitor = &state.monitor,
            .room = (if (across) half else room) - 2 * copies.padding,
        },
        .depth = state.depth,
        .field = .{
            .clock = &shared.clock,
            .travel = travel,
            .disabled = !state.motion,
            .input = switch (state.source) {
                .pointer => .pointer,
                .manual => .{ .manual = manual },
                // The gallery has no sensor to read, like a browser on a desk.
                .tilt => .{ .tilt = .{ .gamma = null, .beta = null } },
                .pad => .{ .pad = .{ .point = state.pad } },
            },
        },
    };
    switch (state.view) {
        .compare => {
            const all = layout.column(@src(), .{ .gap = 28 }, .{ .expand = .horizontal });
            defer all.deinit();
            {
                const pair = if (across)
                    layout.row(@src(), .{}, .{})
                else
                    layout.column(@src(), .{ .gap = 28 }, .{ .expand = .horizontal });
                defer pair.deinit();
                {
                    const place = layout.column(@src(), .{}, if (across)
                        .{ .min_size_content = .width(half), .max_size_content = .width(half) }
                    else
                        .{ .expand = .horizontal });
                    defer place.deinit();
                    copies.still(@src(), scene);
                }
                copies.decorative(@src(), scene);
            }
            copies.live(@src(), scene);
        },
        .still => copies.still(@src(), scene),
        .decor => copies.decorative(@src(), scene),
        .live => copies.live(@src(), scene),
    }
}

/// 72 characters.
const note_width = 72 * 7;

fn drawSettings(state: *State, room: f32) void {
    const fits = room >= one_line;
    const row = layout.row(@src(), .{ .gap = 8, .line_gap = 8, .cross = .center, .wrap = !fits }, .{
        .expand = .horizontal,
        .min_size_content = .height(28),
        .margin = .{ .h = 8 },
    });
    defer row.deinit();
    totemui.label(@src(), .{ .text = "PARALLAX", .tone = .green, .om = .{ .rule = true } }, .{});
    if (fits) _ = dvui.spacer(@src(), .{ .expand = .horizontal });
    _ = totemui.toggle(@src(), .{
        .label = "MOTION",
        .checked = &state.motion,
        .regions = .{ .leading = .plain(chrome.settingLabel) },
    }, .{ .tag = "parallax-motion" });
    choose(@src(), "View", &state.view);
    choose(@src(), "Input", &state.source);
    choose(@src(), "Depth", &state.depth);
}

/// An option per tag of an enum, in capitals. Its tag is `parallax-<name>`.
fn choose(src: std.lang.SourceLocation, comptime name: []const u8, value: anytype) void {
    const Choice = @typeInfo(@TypeOf(value)).pointer.child;
    const options = comptime options: {
        const names = @typeInfo(Choice).@"enum".field_names;
        var list: [names.len]totemui.signals.selector.Option = undefined;
        for (&list, names) |*option, id| option.* = .{ .id = id, .label = chrome.capitals(id) };
        const final = list;
        break :options final;
    };
    var id: []const u8 = @tagName(value.*);
    const result = totemui.selector(src, .{ .label = name, .value = &id, .options = &options }, .{ .tag = "parallax-" ++ name });
    if (result.changed) value.* = std.meta.stringToEnum(Choice, id).?;
}
