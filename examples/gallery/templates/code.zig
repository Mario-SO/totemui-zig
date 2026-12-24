//! Zig source to read and copy, in the colors of the theme.
const std = @import("std");
const totemui = @import("totemui");
const kit = @import("kit.zig");

const dvui = totemui.dvui;
const text = totemui.kit.text;
const Tag = std.zig.Token.Tag;

pub const File = struct { name: []const u8, source: [:0]const u8 };

pub const State = struct {
    file: usize = 0,
    /// The file that went to the clipboard last.
    copied: ?usize = null,
    scroll: dvui.ScrollInfo = .{ .vertical = .given, .horizontal = .given },

    fn open(state: *State, file: usize) void {
        state.file = file;
        state.scroll.scrollToOffset(.vertical, 0);
        state.scroll.scrollToOffset(.horizontal, 0);
    }
};

const face: text.Face = .{ .size = 13 };
const line_height = 19.5;
/// Border and padding.
const rim: dvui.Rect = .{ .x = 15, .y = 13, .w = 15, .h = 13 };

/// Every file on a tab of its own.
pub fn draw(state: *State, files: []const File) void {
    const tabs = dvui.currentWindow().arena().alloc(totemui.signals.tabs.Tab, files.len) catch return;
    for (tabs, files) |*tab, file| tab.* = .{ .id = file.name, .label = file.name };
    var name = files[state.file].name;
    const panel = totemui.tabs(@src(), .{ .label = "Files", .tabs = tabs, .value = &name }, .{
        .expand = .horizontal,
        .tag = "template files",
    });
    defer panel.deinit();
    if (panel.changed) for (files, 0..) |file, i| {
        if (std.mem.eql(u8, file.name, name)) state.open(i);
    };
    const file = files[state.file];
    const copy = totemui.button(@src(), .{
        .action = if (state.copied == state.file) "COPIED" else "COPY",
    }, .{ .tag = "template copy" });
    if (copy.clicked != null) {
        dvui.clipboardTextSet(file.source);
        state.copied = state.file;
    }
    drawSource(state, file);
}

fn drawSource(state: *State, file: File) void {
    const size = measure(file.source);
    const whole: dvui.Size = .{
        .w = @as(f32, @floatFromInt(size.columns)) * face.width("0") + rim.x + rim.w,
        .h = @as(f32, @floatFromInt(size.lines)) * line_height + rim.y + rim.h,
    };
    const height = @min(whole.h, @floor(dvui.windowRect().h * 0.7));
    state.scroll.virtual_size = .{ .w = @max(whole.w, kit.room()), .h = whole.h };

    const reader = kit.reader(@src(), &state.scroll, .{
        .label = .{ .text = file.name },
        .margin = .{ .y = 8, .h = 24 },
        .min_size_content = .height(height),
        .max_size_content = .height(height),
        .tag = "template source",
    });
    defer reader.deinit();
    const frame = reader.frame.wd.borderRect().size();
    var painter: totemui.kit.pixels.Painter = .init(reader.frame.wd.borderRectScale());
    painter.rect(0, 0, frame.w, frame.h, totemui.theme.current().panel);
    painter.border(0, 0, frame.w, frame.h, 1, totemui.theme.current().line);
    painter.finish();

    var page: dvui.WidgetData = .init(@src(), .{}, .{
        .name = "Source",
        .role = .paragraph,
        .label = .{ .text = file.source },
        .rect = .{ .w = whole.w, .h = whole.h },
        .padding = rim,
    });
    page.register();
    const inside = reader.frame.wd.contentRectScale().r.insetAll(dvui.windowNaturalScale());
    const clip = dvui.clip(inside);
    defer dvui.clipSet(clip);
    // The window shows a few dozen lines of hundreds.
    const top = @max(0, state.scroll.viewport.y - rim.y);
    paint(page.contentRectScale(), file.source, .{
        .first = @intFromFloat(@floor(top / line_height)),
        .count = @intFromFloat(@ceil(height / line_height) + 1),
    });
    page.minSizeReportToParent();
}

const Lines = struct { first: usize, count: usize };

fn paint(rs: dvui.RectScale, source: [:0]const u8, visible: Lines) void {
    const advance = face.width("0");
    var pieces: Pieces = .init(source);
    var line: usize = 0;
    var column: usize = 0;
    while (pieces.next()) |piece| {
        // Only comments and blanks, between tokens, span several lines.
        var rows = std.mem.splitScalar(u8, piece.text, '\n');
        var row = rows.first();
        while (true) {
            if (line >= visible.first and std.mem.trim(u8, row, " ").len > 0) {
                const x = @as(f32, @floatFromInt(column)) * advance;
                const y = @as(f32, @floatFromInt(line)) * line_height;
                text.paint(rs, row, x, y, .{ .face = face, .line = line_height, .color = totemui.theme.tone(piece.tone) });
            }
            column += std.unicode.utf8CountCodepoints(row) catch row.len;
            row = rows.next() orelse break;
            line += 1;
            column = 0;
        }
        if (line >= visible.first + visible.count) return;
    }
}

/// Lines, and characters in the longest one.
fn measure(source: []const u8) struct { lines: usize, columns: usize } {
    var lines = std.mem.splitScalar(u8, std.mem.trimEnd(u8, source, "\n"), '\n');
    var count: usize = 0;
    var longest: usize = 0;
    while (lines.next()) |line| : (count += 1) longest = @max(longest, std.unicode.utf8CountCodepoints(line) catch line.len);
    return .{ .lines = count, .columns = longest };
}

const Piece = struct { text: []const u8, tone: totemui.Tone };

/// All of a source in order: its tokens, and the comments and blanks between them.
const Pieces = struct {
    source: [:0]const u8,
    tokenizer: std.zig.Tokenizer,
    end: usize = 0,
    /// The token after a gap.
    waiting: ?std.zig.Token = null,

    fn init(source: [:0]const u8) Pieces {
        return .{ .source = source, .tokenizer = .init(source) };
    }

    fn next(pieces: *Pieces) ?Piece {
        const token = pieces.waiting orelse pieces.tokenizer.next();
        pieces.waiting = null;
        if (token.loc.start > pieces.end) {
            pieces.waiting = token;
            defer pieces.end = token.loc.start;
            return .{ .text = pieces.source[pieces.end..token.loc.start], .tone = .muted };
        }
        if (token.tag == .eof) return null;
        pieces.end = token.loc.end;
        return .{ .text = pieces.source[token.loc.start..token.loc.end], .tone = toneOf(token.tag) };
    }
};

fn toneOf(tag: Tag) totemui.Tone {
    return switch (tag) {
        .identifier => .paper,
        .builtin => .blue,
        .number_literal => .red,
        .string_literal, .multiline_string_literal_line, .char_literal => .green,
        else => if (std.mem.startsWith(u8, @tagName(tag), "keyword_")) .pink else .muted,
    };
}

test "the pieces add up to the source" {
    const source = "//! A note.\nconst a = 1; // why\n\npub fn b() void {}\n";
    var pieces: Pieces = .init(source);
    var length: usize = 0;
    while (pieces.next()) |piece| {
        try std.testing.expectEqualStrings(source[length..][0..piece.text.len], piece.text);
        length += piece.text.len;
    }
    try std.testing.expectEqual(source.len, length);
}

test "tokens have tones, and comments between them are muted" {
    var pieces: Pieces = .init("const a = @min(1, \"b\"); // why");
    const expected = [_]Piece{
        .{ .text = "const", .tone = .pink }, .{ .text = "a", .tone = .paper },       .{ .text = "=", .tone = .muted },
        .{ .text = "@min", .tone = .blue },  .{ .text = "(", .tone = .muted },       .{ .text = "1", .tone = .red },
        .{ .text = ",", .tone = .muted },    .{ .text = "\"b\"", .tone = .green },   .{ .text = ")", .tone = .muted },
        .{ .text = ";", .tone = .muted },    .{ .text = " // why", .tone = .muted },
    };
    for (expected) |piece| {
        var actual = pieces.next().?;
        if (std.mem.eql(u8, actual.text, " ")) actual = pieces.next().?;
        try std.testing.expectEqualStrings(piece.text, actual.text);
        try std.testing.expectEqual(piece.tone, actual.tone);
    }
}

test "lines and columns count characters" {
    const size = measure("ab\n×−×−\n");
    try std.testing.expectEqual(2, size.lines);
    try std.testing.expectEqual(4, size.columns);
}
