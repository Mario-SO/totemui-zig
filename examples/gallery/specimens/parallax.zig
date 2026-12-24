//! ParallaxContext: a field whose layers shift under the pointer.
const std = @import("std");
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

const dvui = totemui.dvui;
const layout = totemui.kit.layout;
const Painter = totemui.kit.pixels.Painter;

pub const State = struct {
    input: enum { pointer, manual } = .pointer,
    motion: enum { on, off } = .on,
    disabled: bool = false,
};

pub fn draw(state: *State, shared: *Shared) void {
    chrome.choices(@src(), "Input", &state.input);
    chrome.choices(@src(), "Motion", &state.motion);
    _ = totemui.toggle(@src(), .{
        .label = "DISABLED",
        .checked = &state.disabled,
        .regions = .{ .leading = .plain(chrome.settingLabel) },
    }, .{});
    {
        const field = totemui.parallax(@src(), .{
            .clock = &shared.clock,
            .disabled = state.motion == .off or state.disabled,
            .input = switch (state.input) {
                .pointer => .pointer,
                .manual => .{ .manual = .{ .x = 0.6, .y = -0.4 } },
            },
        }, .{ .min_size_content = .{ .w = 220, .h = 88 }, .max_size_content = .width(220) });
        defer field.deinit();
        {
            const back = totemui.layer(@src(), .{ .depth = -1 }, .{ .rect = field.bounds() });
            defer back.deinit();
            picture(@src(), drawBackdrop);
        }
        {
            const still = layout.column(@src(), .{ .gap = 4 }, .{ .margin = .all(10) });
            defer still.deinit();
            totemui.label(@src(), .{ .text = "FIXED", .tone = .muted }, .{});
            totemui.value(@src(), .{
                .value = .{ .number = 70 },
                .treatment = .plain,
                .om = .{ .unit = .{ .text = "%" } },
            }, .{});
        }
        const front = totemui.layer(@src(), .{ .depth = 1 }, .{ .rect = field.bounds() });
        defer front.deinit();
        picture(@src(), drawCorners);
    }
    chrome.remark(@src(), "Hover the field. Unwrapped children stay put. Decorative layers shift by whole pixels.");
    if (chrome.link(@src(), .{ .text = "Open parallax trial", .current = true, .underlined = true }, .{})) shared.open = .parallax;
}

/// A widget that fills its parent and is nothing but pixels.
fn picture(src: std.lang.SourceLocation, comptime paint: fn (*Painter, dvui.Size) void) void {
    var wd: dvui.WidgetData = .init(src, .{}, .{ .expand = .both });
    wd.register();
    var painter: Painter = .init(wd.contentRectScale());
    paint(&painter, wd.contentRect().size());
    painter.finish();
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

fn drawBackdrop(painter: *Painter, size: dvui.Size) void {
    const color = totemui.theme.current().line.opacity(0.4);
    painter.border(0, 0, size.w, size.h, 1, color);
    var x: f32 = 1;
    while (x < size.w - 1) : (x += 12) painter.rect(x, 1, 1, size.h - 2, color);
    var y: f32 = 1;
    while (y < size.h - 1) : (y += 12) painter.rect(1, y, size.w - 2, 1, color);
}

fn drawCorners(painter: *Painter, size: dvui.Size) void {
    const color = totemui.theme.tone(.pink);
    const arm = 8;
    for ([_]f32{ 0, size.w - arm }, [_]f32{ 0, size.w - 1 }) |x, edge| {
        painter.rect(x, 0, arm, 1, color);
        painter.rect(x, size.h - 1, arm, 1, color);
        painter.rect(edge, 0, 1, arm, color);
        painter.rect(edge, size.h - arm, 1, arm, color);
    }
}
