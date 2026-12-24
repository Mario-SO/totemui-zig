//! Country codes around the top of a globe, with the chosen country named in the middle.
const std = @import("std");
const dvui = @import("dvui");
const theme = @import("../theme.zig");
const access = @import("access.zig");
const anchor = @import("anchor.zig");
const controls = @import("../kit/control.zig");
const countries = @import("../countries.zig").all;
const fold = @import("fold.zig");
const identity = @import("identity.zig");
const keys = @import("keys.zig");
const pick = @import("pick.zig");
const range = @import("range.zig");
const text = @import("../kit/text.zig");
const Painter = @import("../kit/pixels.zig").Painter;

/// Letters are 8 pixels apart, and a code needs this much of the rim to itself.
const letter = 8;
const room = 56;

/// How far outside the rim the codes are.
const out = 27;

/// The size of a code's box: the padding around its letters, and its height.
const padding_left = 4;
const padding = 7;
const padding_top = 5;
const slot_height = 23;

/// The country at the top of the dial.
pub const Top = struct {
    /// Its place among the countries on offer.
    index: usize,
    /// Whether it was chosen. Otherwise it is only the one that the globe faces.
    chosen: bool,
};

pub const Shape = struct {
    radius: i32,
    /// The middle of the globe on the stage.
    x: f32,
    y: f32,
    /// The size of the stage.
    size: dvui.Size,
};

/// Letters typed in quick succession spell the start of a name.
pub const Search = struct {
    typed: [32]u8 = undefined,
    len: usize = 0,
    /// When the last letter came.
    at: i128 = 0,

    const pause = 800 * std.time.ns_per_ms;

    fn find(search: *Search, offered: []const usize, from: usize, letters: []const u8) ?usize {
        const now = dvui.frameTimeNS();
        if (now - search.at >= pause) search.len = 0;
        if (search.len == 0 and std.mem.eql(u8, letters, " ")) return null;
        // Half a letter would match nothing.
        if (letters.len <= search.typed.len - search.len) {
            @memcpy(search.typed[search.len..][0..letters.len], letters);
            search.len += letters.len;
        }
        search.at = now;
        return lookup(offered, from, search.typed[0..search.len]);
    }
};

/// The country that typing leads to. One letter moves on to the next match, and more letters narrow
/// the one in hand.
fn lookup(offered: []const usize, from: usize, typed: []const u8) ?usize {
    const skip = @intFromBool((std.unicode.utf8CountCodepoints(typed) catch return null) == 1);
    for (0..offered.len) |i| {
        const index = (from + skip + i) % offered.len;
        if (fold.startsWith(countries[offered[index]].label, typed)) return index;
    }
    return null;
}

pub const Dial = struct {
    /// Indices of the countries on offer.
    offered: []const usize,
    shape: Shape,
    /// Draw the dial. Without it the control still works from the keyboard.
    show: bool,
    control: controls.Control = undefined,
    /// The country under the pointer.
    hovered: ?usize = null,

    /// The control covers the stage, for assistive technology.
    pub fn open(dial: *Dial, src: std.lang.SourceLocation, label: []const u8) void {
        dial.control.init(src, .{ .size = .{}, .keys = .{ .activate = false, .travel = true } }, .{
            .name = "Dial",
            .role = .slider,
            .rect = .{ .w = dial.shape.size.w, .h = dial.shape.size.h },
            .label = .{ .text = label },
        });
    }

    /// Handle the pointer and the keyboard. Returns the place of the country that was picked.
    pub fn next(dial: *Dial, top: Top, search: *Search) ?usize {
        var at = top;
        var picked: ?usize = null;
        if (dial.show) for (0..slots_max) |i| {
            const slot = slotAt(dial.shape.radius, dial.offered.len, nameOf(dial.offered, top), i) orelse continue;
            const index = around(top.index, slot.offset, dial.offered.len);
            const country = countries[dial.offered[index]];
            var wd: dvui.WidgetData = .init(@src(), .{}, .{
                .id_extra = identity.extra(country.id),
                .role = .none,
                .rect = dial.rectOf(slot, if (slot.offset == 0) nameOf(dial.offered, top) else null),
            });
            wd.register();
            const touch = pick.touch(&wd, false);
            if (touch.hovered) dial.hovered = dial.offered[index];
            if (touch.clicked) {
                picked = index;
                dvui.focusWidget(dial.control.wd.id, null, null);
                controls.setQuiet(dial.control.wd.id, true);
            }
        };
        if (picked) |index| at = .{ .index = index, .chosen = true };

        // It leaves the pointer to what is on the globe.
        const clip = dvui.clip(.{});
        defer dvui.clipSet(clip);
        while (dial.control.next()) |input| {
            const index = switch (input) {
                .key => |key| press(key, at, dial.offered.len),
                .text => |letters| search.find(dial.offered, at.index, letters),
                else => null,
            } orelse continue;
            if (input == .key) dial.control.consume();
            at = .{ .index = index, .chosen = true };
            picked = index;
        }
        return picked;
    }

    pub fn describe(dial: *const Dial, top: Top) void {
        const count = dial.offered.len;
        access.valueText(&dial.control.wd, if (top.chosen) countries[dial.offered[top.index]].label else "None");
        access.range(&dial.control.wd, .{
            .value = @floatFromInt(@max(1, @min(top.index + 1, count))),
            .min = 1,
            .max = @floatFromInt(@max(1, count)),
        });
    }

    /// Paint it over the stage.
    pub fn draw(dial: *const Dial, rs: dvui.RectScale, top: Top) void {
        const shape = dial.shape;
        const focused = dial.control.ring();
        var painter: Painter = .init(rs);
        defer painter.finish();
        if (dial.show and dial.offered.len > 0) {
            ticks(&painter, shape);
            painter.finish();
            const arena = dvui.currentWindow().arena();
            const name = nameOf(dial.offered, top);
            for (0..slots_max) |i| {
                const slot = slotAt(shape.radius, dial.offered.len, name, i) orelse continue;
                const named = if (slot.offset == 0) name else null;
                const country = dial.offered[around(top.index, slot.offset, dial.offered.len)];
                const area = dial.rectOf(slot, named);
                const x = area.x + padding_left;
                const y = area.y + padding_top;
                const lit = named != null or dial.hovered == country;
                const color = theme.tone(if (lit) .paper else .muted);
                if (named) |label| {
                    const bracket = theme.tone(if (focused) .blue else .pink);
                    text.paint(rs, "[", x, y, .{ .color = bracket });
                    text.paint(rs, capitals(arena, label), x + 2 * letter, y, .{ .color = color });
                    text.paint(rs, "]", x + letter * (lengthOf(label) + 3), y, .{ .color = bracket });
                } else text.paint(rs, countries[country].id, x, y, .{ .color = color });
            }
        }
        if (focused) painter.border(0, 0, shape.size.w, shape.size.h, 1, theme.tone(.blue));
    }

    fn rectOf(dial: *const Dial, slot: Slot, name: ?[]const u8) dvui.Rect {
        const width = letter * (if (name) |label| lengthOf(label) + 4 else 3) + padding;
        const far: f32 = @floatFromInt(dial.shape.radius + out - slot.drop);
        return .{
            .x = anchor.start(dial.shape.x + @as(f32, @floatFromInt(slot.x)), width),
            .y = anchor.start(dial.shape.y - far, slot_height),
            .w = width,
            .h = slot_height,
        };
    }
};

fn nameOf(offered: []const usize, top: Top) ?[]const u8 {
    return if (top.chosen) countries[offered[top.index]].label else null;
}

/// Where a key leads, if it is one that moves the dial.
fn press(key: dvui.Event.Key, top: Top, count: usize) ?usize {
    if (count == 0 or !keys.plain(key)) return null;
    // The first press takes the country at the top.
    const step: i32 = @intFromBool(top.chosen);
    return switch (key.code) {
        .right, .up => around(top.index, step, count),
        .left, .down => around(top.index, -step, count),
        .page_up => around(top.index, 10, count),
        .page_down => around(top.index, -10, count),
        .home => 0,
        .end => count - 1,
        else => null,
    };
}

/// The place some steps on, in a list that goes around.
fn around(index: usize, steps: i32, count: usize) usize {
    return @intCast(@mod(@as(i64, @intCast(index)) + steps, @as(i64, @intCast(count))));
}

/// A code or the chosen name, at a place on the rim.
const Slot = struct { offset: i32, x: i32, drop: i32 };

/// The codes are at least 16 degrees apart, and at most 80 from the top.
const least_spacing = 16;
const furthest = 80;
const slots_max = 2 * (furthest / least_spacing) + 1;

/// The degrees between two codes.
fn spacingOf(radius: i32) i32 {
    const angle = @as(f64, room) / @as(f64, @floatFromInt(radius + out)) * 180 / std.math.pi;
    return @max(least_spacing, @as(i32, @intFromFloat(@ceil(angle))));
}

/// The places on the rim, counted from left to right. A long name pushes out the neighbors that it
/// would run into.
fn slotAt(radius: i32, count: usize, name: ?[]const u8, i: usize) ?Slot {
    if (count == 0) return null;
    const spacing = spacingOf(radius);
    const reach = @min(@divFloor(furthest, spacing), @as(i32, @intCast((count - 1) / 2)));
    const offset = @as(i32, @intCast(i)) - reach;
    if (offset > reach) return null;
    const far: f64 = @floatFromInt(radius + out);
    const angle = @as(f64, @floatFromInt(offset * spacing)) * std.math.pi / 180;
    const slot: Slot = .{
        .offset = offset,
        .x = @intFromFloat(range.round(far * @sin(angle))),
        .drop = @intFromFloat(range.round(far * (1 - @cos(angle)))),
    };
    const middle = (if (name) |label| (lengthOf(label) + 4) * letter else room) / 2;
    const clear = @as(f32, @floatFromInt(@abs(slot.x))) - letter * 1.5 >= middle;
    return if (offset == 0 or slot.drop >= 14 or clear) slot else null;
}

/// The scale between the globe and the codes. Every fourth mark is longer.
fn ticks(painter: *Painter, shape: Shape) void {
    const spacing: f64 = @floatFromInt(spacingOf(shape.radius));
    var degrees: f64 = -furthest;
    while (degrees <= furthest) : (degrees += spacing / 4) {
        const turns = degrees / spacing;
        const long = @abs(turns - @round(turns)) < 1e-6;
        const angle = degrees * std.math.pi / 180;
        const color = theme.tone(.muted);
        for (0..if (long) 7 else 3) |dot| {
            const far: f64 = @floatFromInt(shape.radius + 7 + @as(i32, @intCast(dot)));
            const x = range.round(shape.x + far * @sin(angle));
            const y = range.round(shape.y - far * @cos(angle));
            painter.rect(x, y, 1, 1, if (long) color else theme.current().line);
        }
    }
}

fn lengthOf(string: []const u8) f32 {
    return @floatFromInt(std.unicode.utf8CountCodepoints(string) catch string.len);
}

/// A name in capitals. The names use nothing beyond the letters of Western Europe, whose two forms
/// are 32 apart and equally long.
fn capitals(arena: std.mem.Allocator, string: []const u8) []const u8 {
    const result = arena.dupe(u8, string) catch return string;
    var i: usize = 0;
    while (i < result.len) {
        const length = std.unicode.utf8ByteSequenceLength(result[i]) catch return string;
        const last = &result[i + length - 1];
        const small = switch (length) {
            1 => std.ascii.isLower(last.*),
            // From à to þ, without the division sign.
            2 => result[i] == 0xC3 and last.* >= 0xA0 and last.* != 0xB7 and last.* != 0xBF,
            else => false,
        };
        if (small) last.* -= 32;
        i += length;
    }
    return result;
}

test "a long name pushes its neighbors out" {
    const offsets = struct {
        fn expect(wanted: []const i32, count: usize, name: ?[]const u8) !void {
            var found: usize = 0;
            for (0..slots_max) |i| {
                const slot = slotAt(178, count, name, i) orelse continue;
                try std.testing.expectEqual(wanted[found], slot.offset);
                found += 1;
            }
            try std.testing.expectEqual(wanted.len, found);
        }
    };
    try offsets.expect(&.{ -5, -4, -3, -2, -1, 0, 1, 2, 3, 4, 5 }, 236, null);
    try offsets.expect(&.{ -5, -4, -3, -2, 0, 2, 3, 4, 5 }, 236, "South Georgia and the Islands of it");
    // A short list is on the dial only once.
    try offsets.expect(&.{0}, 2, null);
    try offsets.expect(&.{}, 0, null);
}

test "typing goes on with one letter and narrows with more" {
    const find = @import("sphere.zig").find;
    const offered = [_]usize{ find("BRA").?, find("ESP").?, find("EGY").?, find("SGP").?, find("JPN").? };
    try std.testing.expectEqual(1, lookup(&offered, 0, "s").?);
    try std.testing.expectEqual(3, lookup(&offered, 1, "s").?);
    try std.testing.expectEqual(1, lookup(&offered, 3, "sp").?);
    try std.testing.expectEqual(null, lookup(&offered, 0, "x"));
}

test "every name has capitals" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const cases = [_][2][]const u8{
        .{ "Curaçao", "CURAÇAO" },
        .{ "Côte d'Ivoire", "CÔTE D'IVOIRE" },
        .{ "Åland Islands", "ÅLAND ISLANDS" },
        .{ "São Tomé and Principe", "SÃO TOMÉ AND PRINCIPE" },
    };
    for (cases) |case| try std.testing.expectEqualStrings(case[1], capitals(arena.allocator(), case[0]));
    for (countries) |country| {
        var characters = (try std.unicode.Utf8View.init(country.label)).iterator();
        while (characters.nextCodepoint()) |character| try std.testing.expect(character < 0x100);
    }
}
