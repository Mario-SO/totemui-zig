//! Recent samples, small enough to sit beside the value they explain.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const contract = @import("../internal/contract.zig");
const label = @import("label.zig");
const layout = @import("../internal/layout.zig");
const part = @import("../internal/part.zig");
const range = @import("../internal/range.zig");
const trace = @import("../internal/trace.zig");
const value = @import("value.zig");
const frames = @import("../internal/frame.zig");
const Painter = @import("../internal/pixels.zig").Painter;

pub const Plot = trace.Plot;

pub const Reading = struct {
    samples: []const f64,
    plot: Plot,
    min: f64,
    max: f64,
    latest: ?f64,
    low: ?f64,
    high: ?f64,
};

pub const ValueProps = types.Owned(value.Props, &.{"value"});

pub const Om = struct {
    /// Seconds that the samples span.
    window: types.Figure(Reading) = .off,
    /// Null shows the last sample, unless a parent component has a better default.
    latest: ?types.Part(Reading, ValueProps) = null,
    /// Mark the lowest and highest samples and print them.
    extrema: union(enum) { off, on, custom: types.Region(Reading) } = .off,
};

pub const Props = struct {
    samples: []const f64,
    /// Null is a line, unless a parent component has a better default.
    plot: ?Plot = null,
    min: f64 = 0,
    max: f64 = 100,
    /// Plot size in whole pixels. Null is 165, or the length of the control that owns the plot.
    width: ?f64 = null,
    height: f64 = 47,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const arena = dvui.currentWindow().arena();
    const width = contract.check("sparkline", range.pixels(props.width orelse 165, 16));
    const height = contract.check("sparkline", range.pixels(props.height, 12));
    const plot = contract.check("sparkline", trace.project(arena, props.samples, props.plot orelse .line, .{
        .min = props.min,
        .max = props.max,
        .width = width,
        .height = height,
    }));
    const reading: Reading = .{
        .samples = props.samples,
        .plot = props.plot orelse .line,
        .min = props.min,
        .max = props.max,
        .latest = if (plot.latest) |dot| dot.value else null,
        .low = if (plot.low) |dot| dot.value else null,
        .high = if (plot.high) |dot| dot.value else null,
    };
    var frame: frames.Frame(Reading) = .init(src, "Sparkline", props.regions, reading, frames.outside(opts));
    defer frame.deinit();

    const stack = layout.column(@src(), .{}, .{});
    defer stack.deinit();
    drawPlot(@src(), props, plot, width, height, frames.inside(opts, summary(arena, reading, plot.count)));

    const row = layout.row(@src(), .{ .wrap = true, .justify = .end, .gap = theme.current().gap }, .{
        .min_size_content = .{ .w = @floatFromInt(width) },
        .max_size_content = .width(@floatFromInt(width)),
    });
    defer row.deinit();
    const group: layout.Init = .{ .gap = 4, .cross = .center };
    const below: dvui.Options = .{ .padding = .{ .y = 6 } };
    if (props.om.window != .off) {
        const window = layout.row(@src(), group, below);
        defer window.deinit();
        switch (props.om.window) {
            .off => unreachable,
            .value => |seconds| label.draw(@src(), .{
                .text = arena.print("{d}s", .{seconds}) catch "",
                .tone = .muted,
            }, .{}),
            .custom => |region| region.draw(reading),
        }
    }
    if (reading.low != null and props.om.extrema != .off) {
        const extrema = layout.row(@src(), group, below);
        defer extrema.deinit();
        if (props.om.extrema == .custom) {
            props.om.extrema.custom.draw(reading);
        } else {
            label.draw(@src(), .{ .text = "L", .tone = .pink }, .{});
            value.draw(@src(), .{ .value = .{ .number = reading.low.? }, .treatment = .plain }, .{});
            label.draw(@src(), .{ .text = "H", .tone = .green }, .{});
            value.draw(@src(), .{ .value = .{ .number = reading.high.? }, .treatment = .plain }, .{});
        }
    }
    const latest = props.om.latest orelse .on;
    if (reading.latest != null and latest != .off) {
        const block = layout.row(@src(), group, below);
        defer block.deinit();
        if (part.resolve(latest, reading)) |partial| {
            value.draw(@src(), types.complete(value.Props, partial, .{
                .value = value.Content{ .number = reading.latest.? },
            }), .{});
        }
    }
}

fn drawPlot(src: std.lang.SourceLocation, props: Props, plot: trace.Trace, width: i32, height: i32, opts: dvui.Options) void {
    const defaults: dvui.Options = .{
        .name = "Sparkline plot",
        .role = .image,
        .min_size_content = .{ .w = @floatFromInt(width), .h = @floatFromInt(height) },
    };
    var wd: dvui.WidgetData = .init(src, .{}, defaults.override(opts));
    wd.register();
    var painter: Painter = .init(wd.contentRectScale());
    painter.dots(0, @divFloor(height - 1, 2), width, 4, theme.current().line);

    const color = theme.tone(switch (props.plot orelse .line) {
        .line => .blue,
        .stepped => .green,
        .bars => .pink,
        .filled => .red,
    });
    const dither = theme.tone(.red).opacity(0.56);
    for (plot.columns, 0..) |column, i| {
        const x: i32 = @intCast(i);
        if (column.empty()) continue;
        var y = column.fill + @mod(column.fill + x, 2);
        while (y < height - 1) : (y += 2) painter.rect(x, y, 1, 1, dither);
        painter.rect(x, column.top, 1, column.end - column.top, color);
    }
    if (plot.latest) |dot| painter.rect(dot.x - 1, dot.y - 1, 3, 3, theme.tone(.paper));
    if (props.om.extrema != .off) {
        for ([_]?trace.Dot{ plot.low, plot.high }, [_]types.Tone{ .pink, .green }) |extreme, tone| {
            const dot = extreme orelse continue;
            // A ring of ink keeps the mark apart from the trace.
            painter.rect(dot.x - 2, dot.y - 2, 5, 5, theme.current().ink);
            painter.rect(dot.x - 1, dot.y - 1, 3, 3, theme.tone(tone));
        }
    }
    painter.finish();
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

fn summary(arena: std.mem.Allocator, reading: Reading, count: usize) []const u8 {
    if (count == 0) return "No samples";
    return arena.print("{d} samples, low {d}, high {d}, latest {d}", .{
        count, reading.low.?, reading.high.?, reading.latest.?,
    }) catch "Samples";
}
