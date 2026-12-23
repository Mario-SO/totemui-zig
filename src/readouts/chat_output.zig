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
    const cells = split(arena, props.runs, measure.face) catch &.{};
    var breaker: Breaker = .{ .cells = cells, .limit = width };
    var lines: std.ArrayList(Line) = .empty;
    var height: f32 = 0;
    while (breaker.next()) |line| {
        lines.append(arena, line) catch break;
        height += if (line.blank) measure.space else measure.line;
    }

    var wd: dvui.WidgetData = .init(src, .{}, .{
        .name = "Response",
        .role = .paragraph,
        .label = .{ .text = joined(arena, props.runs) catch "" },
        .min_size_content = .{ .w = width, .h = height },
    });
    wd.register();
    const rs = wd.contentRectScale();
    var painter: Painter = .init(rs);
    // The bands go under all of the text: glyphs may reach into the next one.
    for ([_]bool{ true, false }) |bands| {
        var y: f32 = 0;
        for (lines.items) |line| {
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

fn joined(arena: std.mem.Allocator, runs: []const Run) std.mem.Allocator.Error![]const u8 {
    var all: std.ArrayList(u8) = .empty;
    for (runs) |run| try all.appendSlice(arena, run.text);
    return all.items;
}

/// One character of a run.
const Cell = struct {
    run: usize,
    start: usize,
    len: usize,
    width: f32,
    kind: enum { letter, space, hyphen, digit, newline },
};

fn split(arena: std.mem.Allocator, runs: []const Run, face: text.Face) ![]const Cell {
    var cells: std.ArrayList(Cell) = .empty;
    for (runs, 0..) |run, index| {
        var codepoints = (try std.unicode.Utf8View.init(run.text)).iterator();
        while (codepoints.nextCodepointSlice()) |slice| {
            if (slice[0] == '\r') continue;
            const newline = slice[0] == '\n';
            try cells.append(arena, .{
                .run = index,
                .start = codepoints.i - slice.len,
                .len = slice.len,
                .width = if (newline) 0 else face.width(slice),
                .kind = switch (slice[0]) {
                    '\n' => .newline,
                    ' ' => .space,
                    '-' => .hyphen,
                    '0'...'9' => .digit,
                    else => .letter,
                },
            });
        }
    }
    return cells.items;
}

/// Cells `start` to `end`, without the space or newline that ended the line.
const Line = struct { start: usize, end: usize, blank: bool = false };

/// Breaks between words, across runs. A word that is longer than a line breaks anywhere.
const Breaker = struct {
    cells: []const Cell,
    limit: f32,
    position: usize = 0,

    const Break = struct { end: usize, next: usize };

    fn next(breaker: *Breaker) ?Line {
        const cells = breaker.cells;
        const start = breaker.position;
        if (start >= cells.len) return null;
        var width: f32 = 0;
        // Where the last word that fits ends, and where the one after it begins.
        var fits: ?Break = null;
        var i = start;
        while (i < cells.len) : (i += 1) switch (cells[i].kind) {
            .newline => {
                breaker.position = i + 1;
                return .{ .start = start, .end = i, .blank = i == start and start > 0 and cells[start - 1].kind == .newline };
            },
            .space => {
                // Spaces hang over the edge.
                if (fits == null or fits.?.next != i) fits = .{ .end = i, .next = i + 1 } else fits.?.next = i + 1;
                width += cells[i].width;
            },
            .letter, .digit, .hyphen => {
                width += cells[i].width;
                if (width > breaker.limit + 0.01 and i > start) {
                    const at: Break = fits orelse .{ .end = i, .next = i };
                    breaker.position = at.next;
                    return .{ .start = start, .end = at.end };
                }
                const breaks = cells[i].kind == .hyphen and i + 1 < cells.len and cells[i + 1].kind == .letter;
                if (breaks) fits = .{ .end = i + 1, .next = i + 1 };
            },
        };
        breaker.position = cells.len;
        return .{ .start = start, .end = cells.len };
    }
};

/// The lines of runs in a font whose characters are all 1 wide.
fn expectLines(expected: []const []const u8, runs: []const Run, limit: f32) !void {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var cells: std.ArrayList(Cell) = .empty;
    for (runs, 0..) |run, index| for (run.text, 0..) |character, i| try cells.append(arena, .{
        .run = index,
        .start = i,
        .len = 1,
        .width = 1,
        .kind = switch (character) {
            '\n' => .newline,
            ' ' => .space,
            '-' => .hyphen,
            '0'...'9' => .digit,
            else => .letter,
        },
    });
    var breaker: Breaker = .{ .cells = cells.items, .limit = limit };
    for (expected) |line| {
        const actual = breaker.next().?;
        var string: std.ArrayList(u8) = .empty;
        for (cells.items[actual.start..actual.end]) |cell| {
            try string.appendSlice(arena, runs[cell.run].text[cell.start..][0..cell.len]);
        }
        try std.testing.expectEqualStrings(line, string.items);
        try std.testing.expectEqual(line.len == 0, actual.blank);
    }
    try std.testing.expectEqual(null, breaker.next());
}

test "lines break between words, not between runs" {
    const runs = [_]Run{ .{ .text = "a buzz at " }, .{ .text = "100Hz", .highlight = .green }, .{ .text = ". Then" } };
    try expectLines(&.{ "a buzz at", "100Hz.", "Then" }, &runs, 10);
    try expectLines(&.{"a buzz at 100Hz. Then"}, &runs, 21);
}

test "a long word breaks anywhere, and a hyphen lets go of letters only" {
    try expectLines(&.{ "abcd", "efgh", "ij" }, &.{.{ .text = "abcdefghij" }}, 4);
    try expectLines(&.{ "well-", "known" }, &.{.{ .text = "well-known" }}, 7);
    try expectLines(&.{ "at", "-10dB" }, &.{.{ .text = "at -10dB" }}, 6);
}

test "a blank line may lie across two runs" {
    try expectLines(&.{ "one", "", "two" }, &.{ .{ .text = "one\n" }, .{ .text = "\ntwo" } }, 10);
}
