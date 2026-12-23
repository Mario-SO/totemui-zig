//! An answer as it streams in, with its key facts marked.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const contract = @import("../internal/contract.zig");
const fit = @import("../internal/fit.zig");
const layout = @import("../internal/layout.zig");
const live = @import("live.zig");
const text = @import("../internal/text.zig");
const timeline = @import("../internal/timeline.zig");
const wrap = @import("../internal/wrap.zig");
const Frame = @import("../internal/frame.zig").Frame;
const Painter = @import("../internal/pixels.zig").Painter;

pub const Highlight = enum {
    /// Ink on a band of color.
    marker,
    /// Colored text.
    ink,
    off,
};
pub const Size = enum { reading, compact };

pub const Run = struct { text: []const u8, highlight: ?types.Face = null };

pub const Reading = struct {
    runs: []const Run,
    highlight: Highlight,
    size: Size,
};

pub const Om = struct {
    header: union(enum) { off, text: []const u8, custom: types.Region(Reading) } = .off,
    /// Seconds since the answer began.
    time: types.Figure(Reading) = .off,
    streaming: union(enum) { off, on, custom: types.Region(Reading) } = .off,
};

pub const Props = struct {
    runs: []const Run,
    highlight: Highlight = .marker,
    size: Size = .reading,
    /// Null is 768 for reading and 392 for compact. With `.expand = .horizontal` it shrinks to the
    /// parent's.
    width: ?f32 = null,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

/// The measures of a size.
const Measure = struct {
    width: f32,
    padding: f32,
    /// Space between the parts, and the height of a blank line.
    space: f32,
    line: f32,
    /// Place of a marker in its line.
    marker_y: f32,
    marker_height: f32,
    face: text.Face,

    fn of(size: Size) Measure {
        return switch (size) {
            .reading => .{
                .width = 768,
                .padding = 16,
                .space = 16,
                .line = 34,
                .marker_y = 3,
                .marker_height = 26,
                .face = .{ .size = 22, .tracking = 0 },
            },
            .compact => .{
                .width = 392,
                .padding = 12,
                .space = 8,
                .line = 18,
                .marker_y = 2,
                .marker_height = 13,
                .face = .{ .size = 11, .tracking = 0 },
            },
        };
    }
};

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const reading: Reading = .{ .runs = props.runs, .highlight = props.highlight, .size = props.size };
    var frame: Frame(Reading) = .init(src, "ChatOutput", props.regions, reading, fit.shell(opts));
    defer frame.deinit();
    const measure: Measure = .of(props.size);
    const inner = @max(0, fit.width(props.width orelse measure.width, opts) - 2 * measure.padding);
    const stack = layout.column(@src(), .{ .gap = measure.space }, .{
        .padding = .all(measure.padding),
        .min_size_content = .width(inner),
        .max_size_content = .width(inner),
    });
    defer stack.deinit();

    if (props.om.header != .off or props.om.time != .off) drawTop(props.om, reading, inner);
    drawResponse(@src(), props, measure, inner);
    switch (props.om.streaming) {
        .off => {},
        .on => live.draw(@src(), .{ .state = .live }, .{}),
        .custom => |region| region.draw(reading),
    }
}

fn drawTop(om: Om, reading: Reading, width: f32) void {
    const gap = 10;
    const row = layout.row(@src(), .{ .gap = gap, .cross = .center }, .{
        .min_size_content = .{ .w = width, .h = 15 },
        .max_size_content = .width(width),
    });
    defer row.deinit();
    const elapsed = if (om.time == .value)
        contract.check("chat output", timeline.durationText(dvui.currentWindow().arena(), om.time.value))
    else
        "";
    switch (om.header) {
        .off => {},
        .text => |header| {
            const taken = if (elapsed.len > 0) text.body.width(elapsed) + 2 * gap else gap;
            text.draw(@src(), fit.text(header, text.body, width - taken - 2 * 4), .{
                .line = 11,
                .color = theme.current().ink,
                .background = theme.tone(.paper),
            }, .{ .label = .{ .text = header }, .padding = .{ .x = 4, .y = 2, .w = 4, .h = 2 } });
        },
        .custom => |region| region.draw(reading),
    }
    {
        var divider: dvui.WidgetData = .init(@src(), .{}, .{
            .name = "Divider",
            .expand = .horizontal,
            .min_size_content = .height(1),
        });
        divider.register();
        var painter: Painter = .init(divider.contentRectScale());
        painter.rect(0, 0, divider.contentRect().w, 1, theme.current().line);
        painter.finish();
        divider.minSizeSetAndRefresh();
        divider.minSizeReportToParent();
    }
    switch (om.time) {
        .off => {},
        .value => text.draw(@src(), elapsed, .{ .color = theme.tone(.muted), .dy = 1 }, .{}),
        .custom => |region| region.draw(reading),
    }
}

fn drawResponse(src: std.lang.SourceLocation, props: Props, measure: Measure, width: f32) void {
    const arena = dvui.currentWindow().arena();
    const strings = arena.alloc([]const u8, props.runs.len) catch return;
    for (strings, props.runs) |*string, run| string.* = run.text;
    const wrapped = wrap.wrap(arena, strings, measure.face, width) catch return;
    const cells = wrapped.cells;
    var height: f32 = 0;
    for (wrapped.lines) |line| height += if (line.blank) measure.space else measure.line;

    var wd: dvui.WidgetData = .init(src, .{}, .{
        .name = "Response",
        .role = .paragraph,
        .label = .{ .text = std.mem.concat(arena, u8, strings) catch "" },
        .min_size_content = .{ .w = width, .h = height },
    });
    wd.register();
    const rs = wd.contentRectScale();
    var painter: Painter = .init(rs);
    // The bands go under all of the text: glyphs may reach into the next one.
    for ([_]bool{ true, false }) |bands| {
        var y: f32 = 0;
        for (wrapped.lines) |line| {
            var x: f32 = 0;
            var i = line.start;
            while (i < line.end) {
                const run = props.runs[cells[i].run];
                const first = i;
                var piece: f32 = 0;
                while (i < line.end and cells[i].run == cells[first].run) : (i += 1) piece += cells[i].width;
                const marked = run.highlight != null and props.highlight == .marker;
                if (bands) {
                    if (marked) painter.rect(x, y + measure.marker_y, piece, measure.marker_height, theme.tone(run.highlight.?.tone()));
                } else {
                    const string = run.text[cells[first].start .. cells[i - 1].start + cells[i - 1].len];
                    text.paint(rs, string, x, y, .{ .face = measure.face, .line = measure.line, .color = colorOf(run, props.highlight) });
                }
                x += piece;
            }
            y += if (line.blank) measure.space else measure.line;
        }
        if (bands) painter.finish();
    }
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

fn colorOf(run: Run, highlight: Highlight) dvui.Color {
    const face = run.highlight orelse return theme.tone(.paper);
    return switch (highlight) {
        .marker => theme.current().ink,
        .ink => theme.tone(face.tone()),
        .off => theme.tone(.paper),
    };
}
