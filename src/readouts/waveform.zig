//! The loudness of a recording over its whole length.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const contract = @import("../internal/contract.zig");
const frames = @import("../internal/frame.zig");
const range = @import("../internal/range.zig");
const timeline = @import("../internal/timeline.zig");
const Painter = @import("../internal/pixels.zig").Painter;

pub const Reading = struct {
    duration: f64,
    position: ?f64,
    selection: ?types.Interval,
    /// The loudest sample, from 0 up.
    peak: f64,
};

pub const Props = struct {
    /// Amplitudes from -1 to 1, such as a channel of an audio buffer.
    samples: []const f32,
    /// Seconds that the samples cover.
    duration: f64 = 1,
    /// Seconds already played. That part lights up.
    position: ?f64 = null,
    /// Seconds to light. The rest dims.
    selection: ?types.Interval = null,
    /// Plot size in whole pixels.
    width: f64 = 240,
    height: f64 = 48,
    /// Width of each bar, with a gap of one. 0 joins them.
    bar: f64 = 1,
    /// Color of what has not played yet.
    tone: types.Tone = .blue,
    regions: types.Regions(Reading) = .{},
};

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    contract.require("waveform", props.duration > 0 and std.math.isFinite(props.duration), "expected a positive duration");
    const arena = dvui.currentWindow().arena();
    const width = contract.check("waveform", range.pixels(props.width, 16));
    const height = contract.check("waveform", range.pixels(props.height, 9));
    const bar = contract.check("waveform", range.pixels(props.bar, 0));
    const step: u31 = if (bar > 0) bar + 1 else 1;
    const bars = arena.alloc(Bar, width / step) catch return dvui.log.err("totemui ran out of memory for a waveform", .{});
    const peak = measure(props.samples, height, bars);
    const reading: Reading = .{
        .duration = props.duration,
        .position = props.position,
        .selection = props.selection,
        .peak = peak,
    };
    var frame: frames.Frame(Reading) = .init(src, "Waveform", props.regions, reading, frames.outside(opts));
    defer frame.deinit();

    const defaults: dvui.Options = .{
        .name = "Waveform plot",
        .role = .image,
        .min_size_content = .{ .w = @floatFromInt(width), .h = @floatFromInt(height) },
    };
    var wd: dvui.WidgetData = .init(@src(), .{}, defaults.override(frames.inside(opts, summary(arena, props))));
    wd.register();
    var painter: Painter = .init(wd.contentRectScale());
    const tokens = theme.current();
    const selected: ?[2]i32 = if (props.selection) |selection|
        .{ place(selection.start, props.duration, width), place(selection.end, props.duration, width) }
    else
        null;
    const head = if (props.position) |position| place(position, props.duration, width) else null;
    if (selected) |ends| painter.rect(ends[0], 0, @max(1, ends[1] - ends[0] + 1), height, tokens.panel);
    for (bars, 0..) |shape, i| {
        const x: i32 = @intCast(i * step);
        const outside = if (selected) |ends| x < ends[0] or x > ends[1] else false;
        const played = if (head) |at| x <= at else false;
        const color = if (outside) tokens.line else if (played) tokens.paper else tokens.tone(props.tone);
        painter.rect(x, shape.top, @max(1, bar), shape.bottom - shape.top, color);
    }
    if (head) |x| painter.rect(x, 0, 1, height, tokens.pink);
    painter.finish();
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

const Bar = struct { top: i32, bottom: i32 };

/// Keep the highest and lowest sample under each bar, so that no spike disappears. Returns the
/// loudest sample.
fn measure(samples: []const f32, height: i32, bars: []Bar) f64 {
    const middle = @divFloor(height, 2);
    var peak: f64 = 0;
    for (bars, 0..) |*bar, i| {
        const from = i * samples.len / bars.len;
        const to = @max(from + 1, (i + 1) * samples.len / bars.len);
        var low: f64 = 0;
        var high: f64 = 0;
        for (samples[@min(from, samples.len)..@min(to, samples.len)]) |sample| {
            if (sample > high) high = sample;
            if (sample < low) low = sample;
        }
        peak = @max(peak, high, -low);
        bar.* = .{
            .top = middle - reach(high, middle),
            .bottom = middle + 1 + reach(-low, height - middle - 1),
        };
    }
    return peak;
}

fn reach(level: f64, room: i32) i32 {
    return @intFromFloat(range.round(@min(1, level) * @as(f64, @floatFromInt(room))));
}

fn place(seconds: f64, duration: f64, width: u31) i32 {
    return contract.check("waveform", timeline.timePixel(seconds, .{ .start = 0, .end = duration }, width));
}

fn summary(arena: std.mem.Allocator, props: Props) []const u8 {
    const length = contract.check("waveform", timeline.durationText(arena, props.duration));
    const position = props.position orelse return arena.print("Waveform, {s}", .{length}) catch "Waveform";
    const at = contract.check("waveform", timeline.durationText(arena, position));
    return arena.print("Waveform, {s}, at {s}", .{ length, at }) catch "Waveform";
}

test "a single loud sample out of a thousand still shows" {
    var samples: [1000]f32 = @splat(0);
    samples[505] = 1;
    var bars: [50]Bar = undefined;
    try std.testing.expectEqual(1, measure(&samples, 41, &bars));
    try std.testing.expectEqual(Bar{ .top = 0, .bottom = 21 }, bars[25]);
    try std.testing.expectEqual(Bar{ .top = 20, .bottom = 21 }, bars[24]);
}

test "a waveform without samples is a flat line" {
    var bars: [4]Bar = undefined;
    try std.testing.expectEqual(0, measure(&.{}, 9, &bars));
    try std.testing.expectEqual(Bar{ .top = 4, .bottom = 5 }, bars[3]);
}
