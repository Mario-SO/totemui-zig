//! Text in CSS-sized line boxes.
//!
//! DVUI measures a font by the height of its capital M and lays lines out from the font's own
//! metrics. The components were drawn against CSS metrics, where a line box has a fixed height and
//! the glyphs sit at a known baseline inside it. `Face` converts between the two, and `draw`
//! places a line exactly where the browser would.
const std = @import("std");
const dvui = @import("dvui");
const theme = @import("../theme.zig");
const Painter = @import("pixels.zig").Painter;

/// A font family with the metrics needed to place it, in fractions of its em square.
pub const Face = struct {
    /// Null means the theme's font.
    family: ?[]const u8 = null,
    /// Font size in CSS pixels.
    size: f32 = 11,
    cap: f32 = 400.0 / 550.0,
    ascent: f32 = 1,
    descent: f32 = 150.0 / 550.0,
    /// Space after each character, in whole pixels.
    tracking: f32 = 1,

    pub fn font(face: Face) dvui.Font {
        const cap = face.size * face.cap;
        const family = face.family orelse theme.current().font;
        return dvui.Font.find(.{ .family = family, .size = cap }).withLetterSpacing(face.tracking / cap);
    }

    /// Distance from the top of a line box to its baseline, rounded the way browsers do.
    pub fn baseline(face: Face, line: f32) f32 {
        const ascent = @round(face.size * face.ascent);
        const descent = @round(face.size * face.descent);
        return ascent + @floor((line - ascent - descent) / 2);
    }

    /// Width of a line, including the tracking after its last character. `Font.textSize` leaves out
    /// one letter space, but not for a single character, so this adds the advances up itself.
    pub fn width(face: Face, string: []const u8) f32 {
        return face.prefix(string, std.math.inf(f32)).width;
    }

    const Prefix = struct { len: usize, width: f32 };

    /// The longest start of a line that is no wider than `limit`. Text without glyphs or a scale
    /// has no width, so all of it fits.
    fn prefix(face: Face, string: []const u8, limit: f32) Prefix {
        const s = dvui.parentGet().screenRectScale(.{}).s;
        if (string.len == 0 or s == 0) return .{ .len = string.len, .width = 0 };
        const sized = face.font();
        const window = dvui.currentWindow();
        const entry = dvui.fontCacheGet(sized.withSize(sized.size * s)) catch return .{ .len = string.len, .width = 0 };
        var total: f32 = 0;
        var codepoints = (std.unicode.Utf8View.init(string) catch return .{ .len = string.len, .width = 0 }).iterator();
        var end: usize = 0;
        while (codepoints.nextCodepoint()) |codepoint| : (end = codepoints.i) {
            const glyph = entry.glyphInfoGetOrReplacement(window.gpa, codepoint) catch return .{ .len = string.len, .width = total / s };
            const next = total + @round(glyph.advance + face.tracking * s);
            if (next / s > limit) break;
            total = next;
        }
        return .{ .len = end, .width = total / s };
    }

    /// The most of a line that fits in `room`: all of it, or as much as leaves room for an ellipsis.
    pub fn fit(face: Face, string: []const u8, room: f32) []const u8 {
        // The tracking after the last character may hang over the edge.
        if (face.width(string) - face.tracking <= room) return string;
        return string[0..face.prefix(string, room - face.width(ellipsis) + face.tracking).len];
    }
};

/// What stands in for text without room.
pub const ellipsis = "…";

/// The 11px pixel font that the whole library is set in.
pub const body: Face = .{};

pub const Style = struct {
    color: dvui.Color,
    background: ?dvui.Color = null,
    face: Face = body,
    /// Height of the line box.
    line: f32 = 13,
    /// Move the glyphs without moving the box, like `position: relative` in CSS.
    dx: f32 = 0,
    dy: f32 = 0,
};

/// One line of text as a widget.
pub fn draw(src: std.lang.SourceLocation, string: []const u8, style: Style, opts: dvui.Options) void {
    const defaults: dvui.Options = .{
        .name = "Text",
        .role = .label,
        .label = .{ .text = string },
        .min_size_content = .{ .w = style.face.width(string), .h = style.line },
    };
    var wd: dvui.WidgetData = .init(src, .{}, defaults.override(opts));
    wd.register();
    if (style.background) |color| fill(wd.backgroundRectScale(), color);
    paint(wd.contentRectScale(), string, 0, 0, style);
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

/// Paint a line at a logical position inside a widget that already has its place.
pub fn paint(rs: dvui.RectScale, string: []const u8, x: f32, y: f32, style: Style) void {
    if (string.len == 0) return;
    const font = style.face.font();
    const entry = dvui.fontCacheGet(font.withSize(font.size * rs.s)) catch |err| {
        dvui.logError(@src(), err, "totemui could not load {f}", .{&font});
        return;
    };
    // Snap once, from the widget's corner, so that text keeps its distance from pixel art.
    const top = @round(rs.r.y) + (y + style.dy + style.face.baseline(style.line)) * rs.s - entry.ascent;
    const left = @round(rs.r.x) + (x + style.dx) * rs.s;
    dvui.renderText(.{
        .font = font,
        .text = string,
        .rs = .{ .r = .{ .x = left, .y = @round(top), .w = rs.r.w, .h = rs.r.h }, .s = rs.s },
        .color = style.color,
    }) catch |err| dvui.logError(@src(), err, "totemui could not render text", .{});
}

/// Paint a line that ends in an ellipsis where it would run past `room`.
pub fn paintClipped(rs: dvui.RectScale, string: []const u8, x: f32, y: f32, room: f32, style: Style) void {
    const shown = style.face.fit(string, room);
    paint(rs, shown, x, y, style);
    if (shown.len < string.len) paint(rs, ellipsis, x + style.face.width(shown), y, style);
}

/// Text that wraps between words to the width its parent gives it. Newlines start a new line.
pub fn paragraph(src: std.lang.SourceLocation, string: []const u8, style: Style, opts: dvui.Options) void {
    const defaults: dvui.Options = .{
        .name = "Paragraph",
        .role = .label,
        .label = .{ .text = string },
        .expand = .horizontal,
    };
    var wd: dvui.WidgetData = .init(src, .{}, defaults.override(opts));
    wd.register();
    const rs = wd.contentRectScale();
    const limit = wd.contentRect().w;
    var lines: LineIterator = .{ .text = string, .face = style.face, .limit = limit };
    var count: f32 = 0;
    while (lines.next()) |line| : (count += 1) paint(rs, line, 0, count * style.line, style);
    wd.minSizeMax(wd.options.padSize(.{ .w = 0, .h = count * style.line }));
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

/// A paragraph that also breaks a word longer than a line, for text that nobody has written yet.
pub const wrapped = @import("../internal/wrap.zig").draw;

/// Greedy line breaking. A word longer than the limit keeps a line of its own.
pub const LineIterator = struct {
    text: []const u8,
    face: Face,
    limit: f32,
    position: usize = 0,

    pub fn next(lines: *LineIterator) ?[]const u8 {
        if (lines.position >= lines.text.len) return null;
        const start = lines.position;
        const rest = lines.text[start..];
        const hard = std.mem.findScalar(u8, rest, '\n') orelse rest.len;
        var end: usize = 0;
        while (end < hard) {
            const word = std.mem.findScalarPos(u8, rest[0..hard], end + 1, ' ') orelse hard;
            // The tracking after the last character may hang over the edge.
            if (end > 0 and lines.face.width(rest[0..word]) - lines.face.tracking > lines.limit) {
                lines.position = start + end + 1;
                return rest[0..end];
            }
            end = word;
        }
        lines.position = start + hard + @intFromBool(hard < rest.len);
        return rest[0..hard];
    }
};

fn fill(rs: dvui.RectScale, color: dvui.Color) void {
    var painter: Painter = .init(rs);
    painter.rect(0, 0, rs.r.w / rs.s, rs.r.h / rs.s, color);
    painter.finish();
}

test "the baseline sits where a browser puts it" {
    try std.testing.expectEqual(10, body.baseline(13));
    try std.testing.expectEqual(9, body.baseline(11));
}
