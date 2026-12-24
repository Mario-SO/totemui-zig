//! Messages in the order they came. The newest stays in view until the reader scrolls up.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const access = @import("../internal/access.zig");
const contract = @import("../internal/contract.zig");
const controls = @import("../kit/control.zig");
const fit = @import("../internal/fit.zig");
const frames = @import("../internal/frame.zig");
const keys = @import("../internal/keys.zig");
const layout = @import("../kit/layout.zig");
const levels = @import("../internal/levels.zig");
const range = @import("../internal/range.zig");
const text = @import("../kit/text.zig");
const timeline = @import("../internal/timeline.zig");
const wrap = @import("../kit/wrap.zig");
const Layer = @import("../parallax.zig").Layer;
const Painter = @import("../kit/pixels.zig").Painter;

pub const LogLevel = levels.LogLevel;

pub const Entry = struct {
    /// Tells entries apart while older ones leave the list.
    id: u64,
    text: []const u8,
    time: ?Time = null,
    source: ?[]const u8 = null,
    level: LogLevel = .info,
};

/// When an entry came: seconds, or text of your own.
pub const Time = union(enum) { seconds: f64, text: []const u8 };

pub const Reading = struct {
    entries: []const Entry,
    latest: ?Entry,
};

pub const Om = struct {
    time: bool = true,
    level: bool = true,
    source: bool = true,
};

pub const Props = struct {
    label: []const u8,
    /// Oldest first. Every entry is laid out on every frame, also those out of view, so pass the last
    /// few hundred rather than all there ever were.
    entries: []const Entry,
    /// Visible lines. Older ones scroll.
    lines: f64 = 6,
    /// With `.expand = .horizontal` it shrinks to the parent's.
    width: f32 = 280,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

const line_height = 15;
const gap = 8;
/// Three letters without tracking.
const level_width = 21;
const bar_width = 10;
/// What an arrow key scrolls.
const stride = 40;

const State = struct {
    scroll: dvui.ScrollInfo = .{ .vertical = .given },
    /// Showing the end, and staying there as entries arrive.
    following: bool = true,
    /// Focus came from the pointer, so there is no ring.
    quiet: bool = false,
};

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const reading: Reading = .{
        .entries = props.entries,
        .latest = if (props.entries.len > 0) props.entries[props.entries.len - 1] else null,
    };
    var frame: frames.Frame(Reading) = .init(src, "Log", props.regions, reading, fit.shell(frames.outside(opts)));
    defer frame.deinit();
    const width = fit.width(props.width, opts);
    contract.require("log", std.math.isFinite(props.lines), "expected a finite number of lines");
    const height: f32 = @floatCast(@max(1, range.round(props.lines)) * line_height);

    const size: dvui.Size = .{ .w = width, .h = height };
    const defaults: dvui.Options = .{ .role = .log, .min_size_content = size, .max_size_content = .size(size) };
    const box = layout.row(@src(), .{}, defaults.override(frames.inside(opts, props.label)));
    defer box.deinit();
    access.announce(&box.wd, false);

    const state = dvui.dataGetPtrDefault(null, box.wd.id, "_log", State, .{});
    const scroll = &state.scroll;
    // Measure before drawing, so that a new entry is in view on the frame that brings it.
    // The full width gives up at the first entry below the viewport: then there is a scroll bar.
    const rows = measure(props, width, height) orelse measure(props, width - bar_width, std.math.inf(f32)).?;
    scroll.virtual_size.h = rows.height;
    scroll.viewport.h = height;
    if (state.following) scroll.scrollToOffset(.vertical, std.math.floatMax(f32));
    handle(box, state);

    {
        var area: dvui.ScrollAreaWidget = undefined;
        area.init(@src(), .{ .scroll_info = scroll, .vertical_bar = .hide, .process_events_after = !Layer.decorative() }, .{
            .expand = .both,
            .background = false,
            .role = .none,
        });
        defer area.deinit();
        for (props.entries, rows.entries) |entry, row| drawEntry(@src(), props, entry, row);
    }
    if (scroll.scrollMax(.vertical) > 0) {
        contain(box);
        drawBar(@src(), box, scroll);
    }
    state.following = scroll.offsetFromMax(.vertical) < 1;
}

/// Where a log stands, for a status line or a test. `id` is what `data_out` gives.
pub fn scrollOf(id: dvui.Id) ?dvui.ScrollInfo {
    const state = dvui.dataGet(null, id, "_log", State) orelse return null;
    return state.scroll;
}

const Row = struct {
    time: []const u8,
    lines: []const []const u8,
    /// Where the message starts, after the optional parts.
    x: f32,
    height: f32,
};
const Rows = struct { entries: []const Row, height: f32 };

/// Break every entry into lines. Null once they are higher than `limit`.
fn measure(props: Props, width: f32, limit: f32) ?Rows {
    const arena = dvui.currentWindow().arena();
    const rows = arena.alloc(Row, props.entries.len) catch return .{ .entries = &.{}, .height = 0 };
    var height: f32 = 0;
    for (rows, props.entries) |*row, entry| {
        row.* = .{ .time = "", .lines = &.{}, .x = 0, .height = line_height };
        if (props.om.time) if (entry.time) |time| {
            row.time = switch (time) {
                .seconds => |seconds| contract.check("log", timeline.durationText(arena, seconds)),
                .text => |string| string,
            };
            row.x += text.body.width(row.time) + gap;
        };
        if (props.om.level) row.x += level_width + gap;
        if (props.om.source) if (entry.source) |source| {
            row.x += text.body.width(source) + gap;
        };
        row.lines = wrap.linesOf(arena, entry.text, text.body, width - row.x) catch &.{};
        row.height = line_height * @as(f32, @floatFromInt(@max(1, row.lines.len)));
        height += row.height;
        if (height > limit) return null;
    }
    return .{ .entries = rows, .height = height };
}

fn drawEntry(src: std.lang.SourceLocation, props: Props, entry: Entry, row: Row) void {
    var wd: dvui.WidgetData = .init(src, .{}, .{
        .name = "Log entry",
        .id_extra = @truncate(entry.id),
        .role = .label,
        .label = .{ .text = entry.text },
        .expand = .horizontal,
        .min_size_content = .height(row.height),
    });
    wd.register();
    defer {
        wd.minSizeSetAndRefresh();
        wd.minSizeReportToParent();
    }
    const rs = wd.contentRectScale();
    if (dvui.clipGet().intersect(rs.r).empty()) return;
    const muted: text.Style = .{ .color = theme.tone(.muted), .line = line_height };
    var x: f32 = 0;
    if (row.time.len > 0) {
        text.paint(rs, row.time, x, 0, muted);
        x += text.body.width(row.time) + gap;
    }
    if (props.om.level) {
        text.paint(rs, entry.level.word(), x, 0, .{ .color = theme.tone(entry.level.tone()), .line = line_height });
        x += level_width + gap;
    }
    if (props.om.source) if (entry.source) |source| text.paint(rs, source, x, 0, muted);
    const color = theme.tone(if (entry.level == .@"error") .red else .paper);
    for (row.lines, 0..) |line, i| {
        text.paint(rs, line, row.x, line_height * @as(f32, @floatFromInt(i)), .{ .color = color, .line = line_height });
    }
}

/// The log takes focus as a whole, for its keys. The scroll area inside it takes the rest.
fn handle(box: *layout.Flex, state: *State) void {
    const wd = &box.wd;
    const scroll = &state.scroll;
    dvui.tabIndexSet(wd.id, wd.options.tab_index, wd.borderRectScale().r);
    controls.Keys.set(wd.id, .{ .travel = true });
    for (dvui.events()) |*event| {
        if (!dvui.eventMatchSimple(event, wd)) continue;
        switch (event.evt) {
            .mouse => |mouse| if (mouse.action == .focus and !Layer.decorative()) {
                event.handle(@src(), wd);
                state.quiet = true;
                dvui.focusWidget(wd.id, null, event.num);
            },
            .key => |key| {
                state.quiet = false;
                if (key.action == .up or !keys.plain(key)) continue;
                if (scroll.scrollMax(.vertical) <= 0) continue;
                switch (key.code) {
                    .up => scroll.scrollByOffset(.vertical, -stride),
                    .down => scroll.scrollByOffset(.vertical, stride),
                    .page_up => scroll.scrollPageUp(.vertical),
                    .page_down => scroll.scrollPageDown(.vertical),
                    .home => scroll.scrollToOffset(.vertical, 0),
                    .end => scroll.scrollToOffset(.vertical, std.math.floatMax(f32)),
                    else => continue,
                }
                event.handle(@src(), wd);
                dvui.refresh(null, @src(), wd.id);
            },
            else => {},
        }
    }
    if (wd.id != dvui.focusedWidgetId() or state.quiet) return;
    const size = wd.borderRect().size();
    var painter: Painter = .init(wd.borderRectScale());
    painter.border(-3, -3, size.w + 6, size.h + 6, 1, theme.tone(.blue));
    painter.finish();
}

/// Scrolling stops at the ends instead of moving the page.
fn contain(box: *layout.Flex) void {
    if (Layer.decorative()) return;
    for (dvui.events()) |*event| {
        if (event.evt != .mouse or event.evt.mouse.action != .wheel_y) continue;
        if (dvui.eventMatchSimple(event, &box.wd)) event.handle(@src(), &box.wd);
    }
}

fn drawBar(src: std.lang.SourceLocation, box: *layout.Flex, scroll: *dvui.ScrollInfo) void {
    // DVUI's bar always takes the pointer, so a log that only decorates has none.
    if (Layer.decorative()) return;
    var bar: dvui.ScrollBarWidget = undefined;
    bar.init(src, .{ .scroll_info = scroll, .focus_id = box.wd.id }, .{
        .min_size_content = .width(bar_width),
        .expand = .vertical,
    });
    defer bar.deinit();
    const grab = bar.grabRect;
    const origin = bar.data().contentRect();
    var painter: Painter = .init(bar.data().contentRectScale());
    // Snap both ends: the travel of a short log is a fraction of a pixel per line.
    const top = @round(grab.y - origin.y);
    painter.rect(3, top + 1, 4, @round(grab.h) - 2, theme.current().line);
    painter.finish();
}
