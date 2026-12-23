//! Components with a width of their own that give way in a narrower parent: `width: 320px` with
//! `max-width: 100%`.
//!
//! A child that expands takes the parent's width, so `.expand = .horizontal` is how a caller says
//! that the parent decides. Without it the component keeps its width, whatever the parent does.
//!
//!     var frame: Frame(Reading) = .init(src, "Alert", props.regions, reading, fit.shell(opts));
//!     const width = fit.width(320, opts);
const std = @import("std");
const dvui = @import("dvui");
const Face = @import("text.zig").Face;

/// Options for the outermost widget. One that expands asks for no width, or it could not shrink.
pub fn shell(opts: dvui.Options) dvui.Options {
    if (!opts.expandGet().isHorizontal() or opts.max_size_content != null) return opts;
    return opts.override(.{ .max_size_content = .width(0) });
}

/// The width to use inside the current parent.
pub fn width(wanted: f32, opts: dvui.Options) f32 {
    if (!opts.expandGet().isHorizontal()) return wanted;
    return @min(wanted, dvui.parentGet().data().contentRect().w);
}

/// As much of a line of text as there is room for, with an ellipsis for the rest. The tracking after
/// the last character may hang over the edge.
pub fn text(string: []const u8, face: Face, room: f32) []const u8 {
    if (face.width(string) - face.tracking <= room) return string;
    const ellipsis = "…";
    const left = room + face.tracking - face.width(ellipsis);
    var end: usize = 0;
    var used: f32 = 0;
    var codepoints = (std.unicode.Utf8View.init(string) catch return string).iterator();
    while (codepoints.nextCodepointSlice()) |codepoint| {
        used += face.width(codepoint);
        if (used > left) break;
        end += codepoint.len;
    }
    return dvui.currentWindow().arena().print("{s}{s}", .{ string[0..end], ellipsis }) catch string;
}
