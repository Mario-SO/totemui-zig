//! An instant or a duration.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const art = @import("../internal/art.zig");
const contract = @import("../internal/contract.zig");
const glyph = @import("../internal/glyph.zig");
const label = @import("label.zig");
const layout = @import("../internal/layout.zig");
const part = @import("../internal/part.zig");
const range = @import("../internal/range.zig");
const text = @import("../internal/text.zig");
const timeline = @import("../internal/timeline.zig");
const Frame = @import("../internal/frame.zig").Frame;

/// The value and how it reads. Clock instants display in UTC.
pub const Input = union(enum) {
    /// Milliseconds since the Unix epoch.
    clock: i64,
    /// Seconds ago.
    relative: f64,
    /// Seconds since a start.
    elapsed: f64,
    /// Seconds to an end.
    remaining: f64,

    fn caption(input: Input) []const u8 {
        return switch (input) {
            .clock => "AT",
            .relative => "SENT",
            .elapsed => "RUN",
            .remaining => "LEFT",
        };
    }
};

pub const Reading = struct {
    value: Input,
    text: []const u8,
    /// A point and hundredths of a second.
    fraction: []const u8,
};

pub const Om = struct {
    /// `.on` names the format: AT, SENT, RUN or LEFT.
    label: union(enum) { off, on, text: []const u8, with: label.Props, custom: types.Region(Reading) } = .off,
    fraction: union(enum) { off, on, custom: types.Region(Reading) } = .off,
};

pub const Props = struct {
    value: Input,
    /// Elapsed time starts with an arrow.
    arrow: bool = true,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const reading = contract.check("time", read(dvui.currentWindow().arena(), props.value));
    var frame: Frame(Reading) = .init(src, "Time", props.regions, reading, opts);
    defer frame.deinit();
    frame.core.options.gap = 6;

    const Caption = types.Caption(Reading, label.Props);
    part.caption(@src(), @as(Caption, switch (props.om.label) {
        .off => .off,
        .on => .{ .text = props.value.caption() },
        .text => |string| .{ .text = string },
        .with => |with| .{ .with = with },
        .custom => |region| .{ .custom = region },
    }), reading, .muted, .{});

    {
        const row = layout.row(@src(), .{ .cross = .center }, .{});
        defer row.deinit();
        if (props.value == .elapsed and props.arrow) glyph.draw(@src(), art.advance, theme.tone(.green), .{});
        text.draw(@src(), reading.text, .{
            .color = theme.tone(if (props.value == .remaining) .red else .paper),
            .dy = 1,
        }, .{});
        switch (props.om.fraction) {
            .off => {},
            .on => text.draw(@src(), reading.fraction, .{ .color = theme.tone(.muted), .dy = 1 }, .{}),
            .custom => |region| region.draw(reading),
        }
        if (props.value == .relative) label.draw(@src(), .{ .text = "s" }, .{});
    }
    if (props.value == .relative) label.draw(@src(), .{ .text = "AGO", .tone = .pink }, .{});
}

fn read(arena: std.mem.Allocator, value: Input) timeline.Error!Reading {
    switch (value) {
        .clock => |milliseconds| {
            const day = @mod(milliseconds, std.time.ms_per_day);
            const seconds: u64 = @intCast(@divFloor(day, 1000));
            return .{
                .value = value,
                .text = try arena.print("{d:0>2}:{d:0>2}:{d:0>2}", .{ seconds / 3600, seconds / 60 % 60, seconds % 60 }),
                .fraction = try arena.print(".{d:0>2}", .{@as(u64, @intCast(@divFloor(@mod(day, 1000), 10)))}),
            };
        },
        inline .relative, .elapsed, .remaining => |seconds, tag| {
            const duration = try timeline.durationText(arena, seconds);
            return .{
                .value = value,
                .text = switch (tag) {
                    .relative => try arena.print("{d}", .{@floor(@abs(seconds))}),
                    .remaining => try arena.print("-{s}", .{duration}),
                    else => duration,
                },
                .fraction = try arena.print(".{d:0>2}", .{hundredths(seconds)}),
            };
        },
    }
}

/// Truncate to hundredths without losing one at values like 0.29, which is stored a little low.
fn hundredths(seconds: f64) u64 {
    const size = @abs(seconds);
    return @intFromFloat(@floor(range.precise((size - @floor(size)) * 100)));
}

test "formats read as they should" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const clock = try read(arena.allocator(), .{ .clock = 1_797_685_472_050 });
    try std.testing.expectEqualStrings("13:04:32", clock.text);
    try std.testing.expectEqualStrings(".05", clock.fraction);
    const left = try read(arena.allocator(), .{ .remaining = 75.29 });
    try std.testing.expectEqualStrings("-01:15", left.text);
    try std.testing.expectEqualStrings(".29", left.fraction);
    const ago = try read(arena.allocator(), .{ .relative = 24 });
    try std.testing.expectEqualStrings("24", ago.text);
    try std.testing.expectError(error.NotFinite, read(arena.allocator(), .{ .elapsed = std.math.inf(f64) }));
}
