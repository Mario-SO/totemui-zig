//! Breaking text into lines as CSS does with `overflow-wrap: anywhere`: between words, and inside a
//! word only when it is longer than a line. `text.LineIterator` is simpler and leaves long words be.
const std = @import("std");
const dvui = @import("dvui");
const text = @import("../kit/text.zig");
const Face = text.Face;

pub const Wrapped = struct { cells: []const Cell, lines: []const Line };

/// Break strings that follow one another without a gap, such as runs of different colors.
pub fn wrap(arena: std.mem.Allocator, strings: []const []const u8, face: Face, limit: f32) !Wrapped {
    const cells = try split(arena, strings, face);
    var breaker: Breaker = .{ .cells = cells, .limit = limit + face.tracking };
    var lines: std.ArrayList(Line) = .empty;
    while (breaker.next()) |line| try lines.append(arena, line);
    return .{ .cells = cells, .lines = lines.items };
}

/// The lines of one string.
pub fn linesOf(arena: std.mem.Allocator, string: []const u8, face: Face, limit: f32) ![]const []const u8 {
    const wrapped = try wrap(arena, &.{string}, face, limit);
    const result = try arena.alloc([]const u8, wrapped.lines.len);
    for (result, wrapped.lines) |*slice, line| {
        const start = if (line.start < wrapped.cells.len) wrapped.cells[line.start].start else string.len;
        const last = if (line.end > line.start) wrapped.cells[line.end - 1] else null;
        slice.* = string[start..if (last) |cell| cell.start + cell.len else start];
    }
    return result;
}

/// Text that wraps to the width its parent gives it. It asks for no width of its own.
pub fn draw(src: std.lang.SourceLocation, string: []const u8, style: text.Style, opts: dvui.Options) void {
    const defaults: dvui.Options = .{
        .name = "Wrapped text",
        .role = .label,
        .label = .{ .text = string },
        .expand = .horizontal,
    };
    var wd: dvui.WidgetData = .init(src, .{}, defaults.override(opts));
    wd.register();
    const all = linesOf(dvui.currentWindow().arena(), string, style.face, wd.contentRect().w) catch &.{};
    const rs = wd.contentRectScale();
    for (all, 0..) |line, i| text.paint(rs, line, 0, @as(f32, @floatFromInt(i)) * style.line, style);
    wd.minSizeMax(wd.options.padSize(.{ .w = 0, .h = @as(f32, @floatFromInt(all.len)) * style.line }));
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

/// One character.
pub const Cell = struct {
    /// The string it belongs to.
    run: usize,
    start: usize,
    len: usize,
    width: f32,
    kind: enum { letter, space, hyphen, digit, newline },
};

fn split(arena: std.mem.Allocator, runs: []const []const u8, face: Face) ![]const Cell {
    var cells: std.ArrayList(Cell) = .empty;
    for (runs, 0..) |run, index| {
        var codepoints = (try std.unicode.Utf8View.init(run)).iterator();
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
pub const Line = struct { start: usize, end: usize, blank: bool = false };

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
fn expectLines(expected: []const []const u8, runs: []const []const u8, limit: f32) !void {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var cells: std.ArrayList(Cell) = .empty;
    for (runs, 0..) |run, index| for (run, 0..) |character, i| try cells.append(arena, .{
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
            try string.appendSlice(arena, runs[cell.run][cell.start..][0..cell.len]);
        }
        try std.testing.expectEqualStrings(line, string.items);
        try std.testing.expectEqual(line.len == 0, actual.blank);
    }
    try std.testing.expectEqual(null, breaker.next());
}

test "lines break between words, not between runs" {
    const runs = [_][]const u8{ "a buzz at ", "100Hz", ". Then" };
    try expectLines(&.{ "a buzz at", "100Hz.", "Then" }, &runs, 10);
    try expectLines(&.{"a buzz at 100Hz. Then"}, &runs, 21);
}

test "a long word breaks anywhere, and a hyphen lets go of letters only" {
    try expectLines(&.{ "abcd", "efgh", "ij" }, &.{"abcdefghij"}, 4);
    try expectLines(&.{ "well-", "known" }, &.{"well-known"}, 7);
    try expectLines(&.{ "at", "-10dB" }, &.{"at -10dB"}, 6);
}

test "a blank line may lie across two runs" {
    try expectLines(&.{ "one", "", "two" }, &.{ "one\n", "\ntwo" }, 10);
}
