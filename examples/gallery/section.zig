//! The frame of a composition: titled sections, two to a row while there is room.
const std = @import("std");
const totemui = @import("totemui");
const chrome = @import("chrome.zig");

const dvui = totemui.dvui;
const layout = totemui.kit.layout;

/// With less room than this the sections go below each other. The widest pair fits exactly.
pub const two_columns = 684;

pub fn narrow() bool {
    return dvui.parentGet().data().contentRect().w < two_columns;
}

/// A title with room for settings at the other end of its line. Draw them before `deinit`.
pub fn heading(src: std.lang.SourceLocation, title: []const u8, tone: totemui.Tone) *layout.Flex {
    const row = layout.row(src, .{ .gap = 8, .cross = .center }, .{
        .expand = .horizontal,
        .min_size_content = .height(28),
        .margin = .{ .h = 8 },
        .role = .heading,
        .label = .{ .text = title },
    });
    totemui.label(@src(), .{ .text = title, .tone = tone, .om = .{ .rule = true } }, .{});
    _ = dvui.spacer(@src(), .{ .expand = .horizontal });
    return row;
}

/// A switch in a heading, with its name in front of it.
pub fn setting(src: std.lang.SourceLocation, name: []const u8, tag: []const u8, value: *bool) void {
    _ = totemui.toggle(src, .{
        .label = name,
        .checked = value,
        .regions = .{ .leading = .plain(chrome.settingLabel) },
    }, .{ .tag = tag });
}

/// Pairs of sections that belong together, below the margin that sets them apart.
pub fn group(src: std.lang.SourceLocation, gap: f32, margin: f32) *layout.Flex {
    const stacked = narrow();
    return layout.column(src, .{ .gap = if (stacked) 36 else gap }, .{
        .expand = .horizontal,
        .margin = .{ .y = if (stacked) 36 else margin },
    });
}

/// A share of the height of the window, within bounds, as `clamp(36px, 6vh, 72px)` in CSS.
pub fn ofWindow(least: f32, share: f32, most: f32) f32 {
    return @round(std.math.clamp(dvui.windowRect().h * share, least, most));
}

/// Two sections of fixed width at both ends of a line, or below each other on a narrow page.
pub const Pair = struct {
    line: *layout.Flex,
    stacked: bool,

    pub fn init(src: std.lang.SourceLocation) Pair {
        const across: dvui.Options = .{ .expand = .horizontal };
        const stacked = narrow();
        return .{
            .stacked = stacked,
            .line = if (stacked)
                layout.column(src, .{ .gap = 36 }, across)
            else
                layout.row(src, .{ .justify = .between }, across),
        };
    }

    pub fn deinit(pair: Pair) void {
        pair.line.deinit();
    }

    /// A section of the pair. Draw its content before its own `deinit`.
    pub fn section(pair: Pair, src: std.lang.SourceLocation, name: []const u8, width: f32) *layout.Flex {
        return layout.column(src, .{}, .{
            .role = .group,
            .label = .{ .text = name },
            .expand = if (pair.stacked) .horizontal else .none,
            .min_size_content = .width(if (pair.stacked) 0 else width),
            .max_size_content = .width(if (pair.stacked) dvui.max_float_safe else width),
        });
    }
};
