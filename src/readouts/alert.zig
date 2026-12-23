//! A message that asks for attention.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const access = @import("../internal/access.zig");
const button = @import("../signals/button.zig");
const fit = @import("../internal/fit.zig");
const layout = @import("../internal/layout.zig");
const levels = @import("../internal/levels.zig");
const text = @import("../internal/text.zig");
const wrap = @import("../internal/wrap.zig");
const Frame = @import("../internal/frame.zig").Frame;
const Painter = @import("../internal/pixels.zig").Painter;

pub const LogLevel = levels.LogLevel;

pub const Reading = struct { title: []const u8, level: LogLevel };

pub const Props = struct {
    title: []const u8,
    level: LogLevel = .info,
    /// What it is about, under the title.
    content: union(enum) { off, text: []const u8, custom: types.Region(Reading) } = .off,
    /// A button or link after the message.
    action: ?types.Region(Reading) = null,
    /// Show a close button. `dismissed` in the result says when it was used.
    dismissible: bool = false,
    /// With `.expand = .horizontal` it shrinks to the parent's.
    width: f32 = 320,
    regions: types.Regions(Reading) = .{},
};

pub const Result = struct {
    /// How the alert was dismissed this frame, if it was. It stays until you stop drawing it.
    dismissed: ?types.Source,
    reading: Reading,
};

/// Errors interrupt a screen reader. The other levels wait their turn.
pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) Result {
    const reading: Reading = .{ .title = props.title, .level = props.level };
    var frame: Frame(Reading) = .init(src, "Alert", props.regions, reading, fit.shell(opts));
    defer frame.deinit();
    const urgent = props.level == .@"error";
    const tone = theme.tone(props.level.tone());
    const inner = @max(0, fit.width(props.width, opts) - 2);
    const box = layout.row(@src(), .{}, .{
        .role = if (urgent) .alert else .status,
        .label = .{ .text = props.title },
        .padding = .all(1),
        .min_size_content = .width(inner),
        .max_size_content = .width(inner),
    });
    defer box.deinit();
    access.announce(&box.wd, urgent);
    const size = box.wd.borderRect().size();
    var painter: Painter = .init(box.wd.borderRectScale());
    painter.rect(0, 0, size.w, size.h, theme.current().ink);
    painter.border(0, 0, size.w, size.h, 1, tone);
    painter.finish();

    text.draw(@src(), props.level.word(), .{ .color = theme.current().ink, .background = tone }, .{
        .expand = .vertical,
        .padding = .{ .x = 5, .y = 5, .w = 5, .h = 3 },
    });
    {
        const message = layout.column(@src(), .{ .gap = 2 }, .{
            .expand = .horizontal,
            .padding = .{ .x = 8, .y = 5, .w = 8, .h = 3 },
        });
        defer message.deinit();
        wrap.draw(@src(), props.title, .{ .color = theme.tone(.paper) }, .{});
        switch (props.content) {
            .off => {},
            .text => |content| wrap.draw(@src(), content, .{ .color = theme.tone(.muted) }, .{}),
            .custom => |region| region.draw(reading),
        }
    }
    if (props.action) |action| action.draw(reading);
    if (!props.dismissible) return .{ .dismissed = null, .reading = reading };
    const name = dvui.currentWindow().arena().print("Dismiss {s}", .{props.title}) catch "Dismiss";
    const closed = button.draw(@src(), .{ .action = "×" }, .{
        .label = .{ .text = name },
        .tag = if (opts.tag) |tag| dvui.currentWindow().arena().print("{s} dismiss", .{tag}) catch null else null,
    });
    return .{ .dismissed = closed.clicked, .reading = reading };
}
