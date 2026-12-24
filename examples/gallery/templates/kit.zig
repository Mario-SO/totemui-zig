//! What the templates share: a few layouts, a log that owns its text, and time that respects reduced
//! motion. Copy this file along with a template.
const std = @import("std");
const totemui = @import("totemui");

const dvui = totemui.dvui;
const layout = totemui.kit.layout;
const SourceLocation = std.lang.SourceLocation;

/// From this width on, a template has columns side by side.
pub const wide = 760;

/// For components with a `width`: together with `.expand = .horizontal` they fill their parent.
pub const full = dvui.max_float_safe;

/// Space between panels.
pub const gap = 4;

/// The width that the current parent has for its children.
pub fn room() f32 {
    return @floor(dvui.parentGet().data().contentRect().w);
}

// Layouts.

/// A line with groups at both ends. They wrap when they do not fit.
pub fn bar(src: SourceLocation, opts: dvui.Options) *layout.Flex {
    const defaults: dvui.Options = .{ .expand = .horizontal };
    return layout.row(src, .{
        .gap = 16,
        .line_gap = 8,
        .cross = .center,
        .justify = .between,
        .wrap = true,
    }, defaults.override(opts));
}

/// Things that belong together, side by side.
pub fn row(src: SourceLocation, opts: dvui.Options) *layout.Flex {
    return layout.row(src, .{ .gap = 16, .line_gap = 8, .cross = .center, .wrap = true, .hug = true }, opts);
}

/// Panels beside each other and equally tall, or in a column without the room.
pub fn cells(src: SourceLocation, beside: bool) *layout.Flex {
    const options: layout.Init = .{ .gap = gap, .cross = .stretch };
    const place: dvui.Options = .{ .expand = .horizontal };
    return if (beside) layout.row(src, options, place) else layout.column(src, options, place);
}

/// Widths of the cells of a row. `null` is an equal share of what the fixed ones leave.
pub fn share(comptime count: usize, width: f32, wanted: [count]?f32) [count]f32 {
    var left = width - gap * (count - 1);
    var sharing: f32 = 0;
    for (wanted) |fixed| {
        left -= fixed orelse 0;
        sharing += @floatFromInt(@intFromBool(fixed == null));
    }
    var widths: [count]f32 = undefined;
    for (&widths, wanted) |*to, fixed| to.* = fixed orelse @max(0, @floor(left / sharing));
    return widths;
}

/// A panel that fills its cell. Whatever is drawn before `deinit` goes inside it, in a column.
pub fn panel(src: SourceLocation, title: []const u8, width: f32) Panel {
    const cell = layout.column(src, .{}, .{
        .min_size_content = .width(width),
        .max_size_content = .width(width),
    });
    const box = totemui.panel(@src(), .{ .title = title, .margin = .all(8) }, .{ .expand = .both });
    const content = layout.column(@src(), .{ .gap = 10 }, .{ .expand = .both });
    return .{ .cell = cell, .box = box, .content = content };
}

pub const Panel = struct {
    cell: *layout.Flex,
    box: *totemui.readouts.panel.Panel,
    content: *layout.Flex,

    pub fn deinit(self: Panel) void {
        self.content.deinit();
        self.box.deinit();
        self.cell.deinit();
    }
};

/// Something wide, such as a table. It scrolls sideways in a narrow parent.
pub fn sideways(src: SourceLocation) *dvui.ScrollAreaWidget {
    return dvui.scrollArea(src, .{
        .vertical = .none,
        .horizontal = .auto,
        .horizontal_bar = .auto_overlay,
    }, .{ .expand = .horizontal, .background = false });
}

/// Text to read, as tall as its content up to `height`. It takes the keyboard to scroll:
///
///     const page = kit.reader(@src(), &state.scroll, .{ .label = .{ .text = "Conversation" } });
///     defer page.deinit();
pub fn reader(src: SourceLocation, scroll: *dvui.ScrollInfo, opts: dvui.Options) Reader {
    const defaults: dvui.Options = .{ .role = .group, .expand = .horizontal };
    const frame = layout.column(src, .{}, defaults.override(opts));
    const wd = &frame.wd;
    dvui.tabIndexSet(wd.id, null, wd.borderRectScale().r);
    totemui.kit.control.Keys.set(wd.id, .{ .travel = true });
    return .{ .frame = frame, .scroll = scroll, .area = dvui.scrollArea(@src(), .{
        .scroll_info = scroll,
        .vertical_bar = .auto_overlay,
        .horizontal_bar = .auto_overlay,
        .focus_id = wd.id,
    }, .{ .role = .none, .expand = .both, .background = false }) };
}

pub const Reader = struct {
    frame: *layout.Flex,
    scroll: *dvui.ScrollInfo,
    area: *dvui.ScrollAreaWidget,

    /// Pixels that an arrow key scrolls.
    const stride = 40;

    pub fn deinit(self: Reader) void {
        self.area.deinit();
        const wd = &self.frame.wd;
        // Focus from the pointer shows no ring.
        const quiet = dvui.dataGetPtrDefault(null, wd.id, "_quiet", bool, false);
        // The content had the first chance at these.
        for (dvui.events()) |*event| {
            if (!dvui.eventMatchSimple(event, wd)) continue;
            switch (event.evt) {
                .mouse => |mouse| if (mouse.action == .focus) {
                    event.handle(@src(), wd);
                    dvui.focusWidget(wd.id, null, event.num);
                    quiet.* = true;
                },
                .key => |key| {
                    quiet.* = false;
                    if (key.action == .up or !self.travel(key)) continue;
                    event.handle(@src(), wd);
                    dvui.refresh(null, @src(), wd.id);
                },
                else => {},
            }
        }
        if (wd.id == dvui.focusedWidgetId() and !quiet.*) {
            const size = wd.borderRect().size();
            var painter: totemui.kit.pixels.Painter = .init(wd.borderRectScale());
            painter.border(-3, -3, size.w + 6, size.h + 6, 1, totemui.theme.tone(.blue));
            painter.finish();
        }
        self.frame.deinit();
    }

    fn travel(self: Reader, key: dvui.Event.Key) bool {
        if (key.mod.control() or key.mod.command() or key.mod.alt()) return false;
        switch (key.code) {
            .up => self.scroll.scrollByOffset(.vertical, -stride),
            .down => self.scroll.scrollByOffset(.vertical, stride),
            .left => self.scroll.scrollByOffset(.horizontal, -stride),
            .right => self.scroll.scrollByOffset(.horizontal, stride),
            .page_up => self.scroll.scrollPageUp(.vertical),
            .page_down => self.scroll.scrollPageDown(.vertical),
            .home => self.scroll.scrollToOffset(.vertical, 0),
            .end => self.scroll.scrollToOffset(.vertical, std.math.floatMax(f32)),
            else => return false,
        }
        return true;
    }
};

// Time.

/// Seconds to advance in this frame. Call it only while something moves, because it keeps the window
/// awake. For people who asked for less motion, time stands still.
pub fn seconds(clock: *totemui.Clock) f64 {
    return if (dvui.reduce_motion) 0 else clock.tick(.motion) / std.time.ms_per_s;
}

// Text.

/// `print` that lasts until the end of the frame.
pub fn print(comptime format: []const u8, arguments: anytype) []const u8 {
    return dvui.currentWindow().arena().print(format, arguments) catch "";
}

/// Numbers without decimals, for a chart.
pub fn whole(arena: std.mem.Allocator, value: f64) std.mem.Allocator.Error![]const u8 {
    return arena.print("{d:.0}", .{value});
}

/// The latest entries of a log, with their text. It needs no allocator: the oldest entry makes room.
pub const Journal = struct {
    lines: [capacity]Line = undefined,
    count: usize = 0,
    /// Number of the next entry.
    next: u64 = 0,

    const capacity = 60;
    const Line = struct {
        id: u64,
        time: [8]u8,
        time_length: usize,
        /// Not copied, so use a name that lives as long as the journal.
        source: []const u8,
        text: [64]u8,
        text_length: usize,
        level: totemui.LogLevel,
    };

    pub const Head = struct {
        /// Up to eight characters. Empty leaves it out.
        time: []const u8 = "",
        source: []const u8,
        level: totemui.LogLevel = .info,
    };

    /// Add an entry. Text beyond 64 bytes is cut.
    pub fn write(journal: *Journal, head: Head, comptime format: []const u8, arguments: anytype) void {
        if (journal.count == capacity) {
            @memmove(journal.lines[0 .. capacity - 1], journal.lines[1..]);
            journal.count -= 1;
        }
        const line = &journal.lines[journal.count];
        line.* = .{
            .id = journal.next,
            .time = undefined,
            .time_length = @min(head.time.len, line.time.len),
            .source = head.source,
            .text = undefined,
            .text_length = undefined,
            .level = head.level,
        };
        @memcpy(line.time[0..line.time_length], head.time[0..line.time_length]);
        line.text_length = if (std.fmt.bufPrint(&line.text, format, arguments)) |text| text.len else |_| line.text.len;
        journal.count += 1;
        journal.next += 1;
    }

    /// The entries as a `Log` takes them, oldest first. They point into the journal.
    pub fn entries(journal: *const Journal, arena: std.mem.Allocator) []const totemui.readouts.log.Entry {
        const list = arena.alloc(totemui.readouts.log.Entry, journal.count) catch return &.{};
        for (list, journal.lines[0..journal.count]) |*entry, *line| entry.* = .{
            .id = line.id,
            .time = if (line.time_length > 0) .{ .text = line.time[0..line.time_length] } else null,
            .source = line.source,
            .text = line.text[0..line.text_length],
            .level = line.level,
        };
        return list;
    }

    /// What the latest entry says.
    pub fn latest(journal: *const Journal) []const u8 {
        if (journal.count == 0) return "";
        const line = &journal.lines[journal.count - 1];
        return line.text[0..line.text_length];
    }
};

test "cells share what the fixed ones leave" {
    try std.testing.expectEqual([_]f32{ 210, 1010 }, share(2, 1224, .{ 210, null }));
    try std.testing.expectEqual([_]f32{ 610, 610 }, share(2, 1224, .{ null, null }));
    try std.testing.expectEqual([_]f32{ 210, 0, 230 }, share(3, 100, .{ 210, null, 230 }));
}

test "a journal keeps the latest entries and their text" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var journal: Journal = .{};
    for (0..Journal.capacity + 3) |i| journal.write(.{ .time = "13:02:10", .source = "API" }, "ENTRY {d}", .{i});
    const list = journal.entries(arena.allocator());
    try std.testing.expectEqual(Journal.capacity, list.len);
    try std.testing.expectEqual(3, list[0].id);
    try std.testing.expectEqualStrings("ENTRY 3", list[0].text);
    try std.testing.expectEqualStrings("13:02:10", list[0].time.?.text);
    try std.testing.expectEqualStrings("ENTRY 62", journal.latest());
}

test "a journal cuts long text" {
    var journal: Journal = .{};
    journal.write(.{ .source = "API" }, "{s}", .{@as([100]u8, @splat('A'))});
    try std.testing.expectEqual(64, journal.latest().len);
}
