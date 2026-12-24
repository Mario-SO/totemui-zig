//! A blip on a plot, with its tag kept inside the edges. It is a button when it can be picked.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const access = @import("access.zig");
const anchor = @import("anchor.zig");
const blip = @import("../readouts/blip.zig");
const fold = @import("fold.zig");
const identity = @import("identity.zig");
const text = @import("../kit/text.zig");
const Control = @import("../kit/control.zig").Control;
const Painter = @import("../kit/pixels.zig").Painter;
const Pixel = @import("position.zig").Pixel;

pub const Target = struct {
    id: []const u8,
    /// What assistive technology calls it.
    name: []const u8,
    kind: blip.Kind,
    tone: ?types.Tone,
    /// Empty when it does not show.
    tag: []const u8,
    at: Pixel,

    fn isSelected(target: Target, selected: ?[]const u8) bool {
        return if (selected) |id| std.mem.eql(u8, id, target.id) else false;
    }

    /// The name on its button. Speech control looks for the words on screen, so it contains the tag.
    fn spoken(target: Target, arena: std.mem.Allocator) []const u8 {
        if (target.tag.len == 0 or hasWords(target.name, target.tag)) {
            return arena.print("Select {s}", .{target.name}) catch target.name;
        }
        return arena.print("Select {s}, {s}", .{ target.name, target.tag }) catch target.name;
    }
};

/// The part of a widget that the targets are on.
pub const Plot = struct { x: f32 = 0, y: f32 = 0, width: i32, height: i32 };

const button_size = 17;
const tag_height = 15;

/// A button for every target. Let them handle the pointer and the keyboard with `click`, and close
/// each of them once everything is painted.
pub fn open(arena: std.mem.Allocator, targets: []const Target, plot: Plot) []Control {
    const buttons = arena.alloc(Control, targets.len) catch return &.{};
    for (buttons, targets) |*button, target| {
        var area = face(target.at);
        // The tag is a part of the button.
        if (target.tag.len > 0) area = area.unionWith(tagRect(plot, target.at, text.body.width(target.tag)));
        button.init(@src(), .{ .size = .{} }, .{
            .id_extra = identity.extra(target.id),
            .rect = area.offsetPoint(.{ .x = plot.x, .y = plot.y }),
            .label = .{ .text = target.spoken(arena) },
        });
    }
    return buttons;
}

/// Pick the target that was clicked. One on top of others comes first.
pub fn click(targets: []const Target, buttons: []Control, selection: *?[]const u8) void {
    var i = buttons.len;
    while (i > 0) {
        i -= 1;
        if (buttons[i].click() != null) selection.* = targets[i].id;
    }
    for (buttons, targets[0..buttons.len]) |*button, target| access.toggled(&button.wd, target.isSelected(selection.*));
}

fn hasWords(string: []const u8, words: []const u8) bool {
    for (0..string.len) |start| {
        if (start > 0 and string[start - 1] != ' ') continue;
        const end = start + words.len;
        if (end > string.len or (end < string.len and string[end] != ' ')) continue;
        if (fold.startsWith(string[start..], words)) return true;
    }
    return false;
}

fn face(at: Pixel) dvui.Rect {
    const reach = (button_size - 1) / 2;
    return .{ .x = @floatFromInt(at.x - reach), .y = @floatFromInt(at.y - reach), .w = button_size, .h = button_size };
}

/// A tag sits on the side of its blip that faces the middle, and stays on the plot.
fn tagRect(plot: Plot, at: Pixel, text_width: f32) dvui.Rect {
    const width = text_width + 4;
    const x: f32 = @floatFromInt(at.x);
    const left = 2 * at.x > plot.width;
    return .{
        .x = if (left) x - 7 - width else x + 8,
        .y = @floatFromInt(@max(1, @min(at.y - 8, plot.height - tag_height - 1))),
        .w = width,
        .h = tag_height,
    };
}

/// Paint a target. `rs` is that of the plot, and `button` is there when it can be picked.
pub fn draw(rs: dvui.RectScale, target: Target, plot: Plot, selected: ?[]const u8, button: ?*const Control) void {
    const at = target.at;
    const tone = theme.tone(target.tone orelse target.kind.tone());
    const picture = target.kind.picture();
    var painter: Painter = .init(rs);
    painter.art(
        picture,
        anchor.start(@as(f32, @floatFromInt(at.x)) + 0.5, @floatFromInt(picture.width)),
        anchor.start(@as(f32, @floatFromInt(at.y)) + 0.5, @floatFromInt(picture.height)),
        tone,
    );
    if (button) |control| {
        const ring: ?types.Tone = if (control.ring())
            .blue
        else if (target.isSelected(selected))
            .pink
        else if (control.hovered)
            .muted
        else
            null;
        const around = face(at).outsetAll(1);
        if (ring) |name| painter.border(around.x, around.y, around.w, around.h, 1, theme.tone(name));
    }
    if (target.tag.len > 0) {
        const area = tagRect(plot, at, text.body.width(target.tag));
        painter.rect(area.x, area.y, area.w, area.h, tone);
        painter.finish();
        text.paint(rs, target.tag, area.x + 2, area.y, .{ .color = theme.current().ink });
    }
    painter.finish();
}

test "a tag faces the middle and stays on the plot" {
    const plot: Plot = .{ .width = 128, .height = 128 };
    const right = tagRect(plot, .{ .x = 100, .y = 2 }, 16);
    try std.testing.expectEqual(dvui.Rect{ .x = 73, .y = 1, .w = 20, .h = 15 }, right);
    const left = tagRect(plot, .{ .x = 10, .y = 127 }, 16);
    try std.testing.expectEqual(dvui.Rect{ .x = 18, .y = 112, .w = 20, .h = 15 }, left);
}

test "a name contains the tag that shows" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const cases = [_][3][]const u8{
        .{ "Madrid", "MAD", "Select Madrid, MAD" },
        .{ "Madrid", "", "Select Madrid" },
        .{ "Mad city", "MAD", "Select Mad city" },
        .{ "Bravo", "BRAVO", "Select Bravo" },
    };
    for (cases) |case| {
        const target: Target = .{ .id = "a", .name = case[0], .kind = .dot, .tone = null, .tag = case[1], .at = .{ .x = 0, .y = 0 } };
        try std.testing.expectEqualStrings(case[2], target.spoken(arena.allocator()));
    }
}
