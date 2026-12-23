//! A lamp for something that is on, off, selected or on its way.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const art = @import("../internal/art.zig");
const text = @import("../internal/text.zig");
const time = @import("time.zig");
const Frame = @import("../internal/frame.zig").Frame;
const Painter = @import("../internal/pixels.zig").Painter;

pub const State = enum {
    on,
    off,
    selected,
    pending,

    fn picture(state: State) art.Art {
        return switch (state) {
            .on => art.lamp_on,
            .off => art.lamp_off,
            .selected => art.lamp_selected,
            .pending => art.lamp_pending,
        };
    }

    fn tone(state: State) types.Tone {
        return switch (state) {
            .on => .green,
            .off => .muted,
            .selected => .blue,
            .pending => .pink,
        };
    }

    fn word(state: State) []const u8 {
        return switch (state) {
            inline else => |tag| comptime word: {
                const name = @tagName(tag);
                var upper: [name.len]u8 = undefined;
                _ = std.ascii.upperString(&upper, name);
                const final = upper;
                break :word &final;
            },
        };
    }
};

pub const Reading = struct { state: State };

pub const Om = struct {
    word: bool = true,
    /// Seconds in this state.
    elapsed: types.Figure(Reading) = .off,
};

pub const Props = struct {
    state: State,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

const gap = 6;

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const reading: Reading = .{ .state = props.state };
    var frame: Frame(Reading) = .init(src, "StateLamp", props.regions, reading, opts);
    defer frame.deinit();
    frame.core.options.gap = gap;

    const picture = props.state.picture();
    const word = if (props.om.word) props.state.word() else "";
    const word_width: f32 = if (props.om.word) gap + text.body.width(word) else 0;
    {
        var wd: dvui.WidgetData = .init(@src(), .{}, .{
            .name = "Lamp",
            .role = .image,
            .label = .{ .text = @tagName(props.state) },
            .min_size_content = .{ .w = @as(f32, @floatFromInt(picture.width)) + word_width, .h = 13 },
        });
        wd.register();
        const rs = wd.contentRectScale();
        const color = theme.tone(props.state.tone());
        var painter: Painter = .init(rs);
        painter.art(picture, 0, 0, color);
        painter.finish();
        text.paint(rs, word, @floatFromInt(picture.width + gap), 0, .{ .color = color, .dy = 1 });
        wd.minSizeSetAndRefresh();
        wd.minSizeReportToParent();
    }
    switch (props.om.elapsed) {
        .off => {},
        .value => |seconds| time.draw(@src(), .{ .value = .{ .elapsed = seconds } }, .{}),
        .custom => |region| region.draw(reading),
    }
}

test "words are capitals" {
    try std.testing.expectEqualStrings("PENDING", State.pending.word());
}
