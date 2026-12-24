//! Views that take turns in one place.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const access = @import("../internal/access.zig");
const controls = @import("../kit/control.zig");
const frames = @import("../internal/frame.zig");
const identity = @import("../internal/identity.zig");
const keys = @import("../internal/keys.zig");
const layout = @import("../kit/layout.zig");
const number = @import("../internal/number.zig");
const pick = @import("../internal/pick.zig");
const roving = @import("../internal/roving.zig");
const text = @import("../kit/text.zig");
const Layer = @import("../parallax.zig").Layer;
const Painter = @import("../kit/pixels.zig").Painter;

pub const Tab = struct {
    id: []const u8,
    label: []const u8,
    /// A number after the label, such as unread items.
    count: ?f64 = null,
    disabled: bool = false,
};

pub const Reading = struct {
    tabs: []const Tab,
    value: []const u8,
    selected: ?Tab,
    disabled: bool,
};

pub const Props = struct {
    label: []const u8,
    tabs: []const Tab,
    /// The id of the selected tab. Tabs write ids from `tabs` here: the slices themselves, which
    /// must outlive the frame.
    value: *[]const u8,
    disabled: bool = false,
    /// Turn this off when there is nothing to draw under the tabs.
    panel: bool = true,
    regions: types.Regions(Reading) = .{},
};

const tab_height = 20;
const tab_gap = 2;
/// Border and padding at the sides of a tab.
const rim = 9;
const count_gap = 6;

/// Draw the tabs, and open the panel under them. Whatever is drawn before `deinit` goes inside it, in
/// a column. With `.expand = .horizontal`, tabs without room scroll.
///
///     const tabs = totemui.tabs(@src(), .{ .label = "Channel", .tabs = &banks, .value = &bank }, .{});
///     defer tabs.deinit();
///     if (std.mem.eql(u8, bank, "levels")) drawLevels() else drawNotes();
pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) *Tabs {
    const result = dvui.widgetAlloc(Tabs);
    result.init(src, props, opts);
    return result;
}

pub const Tabs = struct {
    /// Another tab was selected this frame.
    changed: bool,
    reading: Reading,
    frame: frames.Frame(Reading),
    stack: *layout.Flex,
    panel: ?Panel,

    fn init(self: *Tabs, src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
        const before = props.value.*;
        const outside = frames.outside(opts);
        self.frame = .init(src, "Tabs", props.regions, read(props), outside);
        self.stack = layout.column(@src(), .{}, .{ .expand = outside.expand });
        const selected = drawList(@src(), props, outside, frames.inside(opts, props.label));
        self.reading = read(props);
        self.frame.reading = self.reading;
        self.changed = !std.mem.eql(u8, before, props.value.*);
        self.panel = null;
        if (!props.panel) return;

        self.panel = .init(@src(), .{
            .expand = if (outside.expandGet().isVertical()) .both else .horizontal,
            .label = if (selected) |tab| .{ .by_id = tab.id } else .{ .text = props.label },
        });
        if (dvui.accesskit_enabled) if (selected) |tab| if (tab.node) |node| {
            dvui.AccessKit.nodePushControlled(node, self.panel.?.column.wd.id.asU64());
        };
    }

    pub fn deinit(self: *Tabs) void {
        defer if (dvui.widgetIsAllocated(self)) dvui.widgetFree(self);
        if (self.panel) |*panel| panel.deinit();
        self.stack.deinit();
        self.frame.deinit();
    }
};

fn read(props: Props) Reading {
    return .{
        .tabs = props.tabs,
        .value = props.value.*,
        .selected = if (roving.find(props.tabs, props.value.*)) |i| props.tabs[i] else null,
        .disabled = props.disabled,
    };
}

const Selected = struct { id: dvui.Id, node: ?*dvui.AccessKit.Node };

/// Returns the selected tab.
fn drawList(src: std.lang.SourceLocation, props: Props, outside: dvui.Options, opts: dvui.Options) ?Selected {
    const natural = @max(0, startOf(props.tabs, props.tabs.len) - tab_gap);
    const scrolls = outside.expandGet().isHorizontal();
    const most = if (outside.max_size_content) |size| size.w else natural;
    const defaults: dvui.Options = .{
        .role = .tab_list,
        .expand = .horizontal,
        .min_size_content = .{ .w = if (scrolls) 0 else @min(natural, most), .h = tab_height + 1 },
    };
    var bar = defaults.override(opts);
    bar.tab_index = null;
    const list = layout.column(src, .{}, bar);
    defer list.deinit();
    var painter: Painter = .init(list.wd.contentRectScale());
    painter.rect(0, tab_height, list.wd.contentRect().w, 1, theme.tone(.paper));
    painter.finish();

    const info = dvui.dataGetPtrDefault(null, list.wd.id, "_scroll", dvui.ScrollInfo, .{
        .vertical = .none,
        .horizontal = .given,
    });
    info.virtual_size.w = natural;
    const scroll = dvui.scrollArea(@src(), .{ .scroll_info = info, .horizontal_bar = .hide, .process_events_after = !Layer.decorative() }, .{
        .role = .none,
        .background = false,
        .min_size_content = .{ .w = 0, .h = tab_height },
        .max_size_content = .height(tab_height),
        .expand = .horizontal,
    });
    defer scroll.deinit();
    const row = layout.row(@src(), .{ .gap = tab_gap }, .{});
    defer row.deinit();

    const ids = dvui.currentWindow().arena().alloc(dvui.Id, props.tabs.len) catch return null;
    const stop = roving.stop(props.tabs, props.value.*);
    var current: ?Selected = null;
    var picked: ?usize = null;
    var target: ?usize = null;
    for (props.tabs, ids, 0..) |tab, *id, i| {
        const count = if (tab.count) |count| number.text(null, count) else null;
        var control: controls.Control = undefined;
        control.init(@src(), .{
            .size = .{ .w = widthOf(tab), .h = tab_height },
            .disabled = props.disabled or tab.disabled,
            .keys = .{ .activate = true, .travel = true },
        }, .{
            .id_extra = identity.extra(tab.id),
            .role = .tab,
            .label = .{ .text = if (count) |unread|
                dvui.currentWindow().arena().print("{s} {s}", .{ tab.label, unread }) catch tab.label
            else
                tab.label },
            .tab_index = if (i == stop) opts.tab_index else 0,
        });
        defer control.deinit();
        id.* = control.wd.id;
        while (control.next()) |input| switch (input) {
            .release => |pointer| if (control.contains(pointer)) {
                picked = i;
            },
            .key => |key| if (key.action == .down and key.matchBind("activate")) {
                control.consume();
                picked = i;
            } else if (neighbor(props.tabs, i, key)) |next| {
                control.consume();
                target = next;
            },
            else => {},
        };
        const selected = std.mem.eql(u8, tab.id, props.value.*);
        if (selected) current = .{ .id = control.wd.id, .node = control.wd.accesskit_node() };
        access.selected(&control.wd, selected);
        drawTab(&control, tab, count, selected);
    }
    pick.keepFocus(scroll.data());

    if (target) |next| {
        dvui.focusWidget(ids[next], null, null);
        // Bring it into view, whole.
        const start = startOf(props.tabs, next);
        const end = start + widthOf(props.tabs[next]);
        info.viewport.x = @min(start, @max(info.viewport.x, end - info.viewport.w));
    }
    if (target orelse picked) |next| {
        const id = props.tabs[next].id;
        if (!std.mem.eql(u8, id, props.value.*)) {
            props.value.* = id;
            dvui.refresh(null, @src(), list.wd.id);
        }
    }
    return current;
}

fn widthOf(tab: Tab) f32 {
    const counted = if (tab.count) |count| count_gap + text.body.width(number.text(null, count)) else 0;
    return 2 * rim + text.body.width(tab.label) + counted;
}

/// Where a tab starts, or for the one after the last, where it would.
fn startOf(tabs: []const Tab, index: usize) f32 {
    var x: f32 = 0;
    for (tabs[0..index]) |tab| x += widthOf(tab) + tab_gap;
    return x;
}

fn drawTab(control: *const controls.Control, tab: Tab, count: ?[]const u8, selected: bool) void {
    const alpha = dvui.alpha(if (control.options.disabled) controls.disabled_alpha else 1);
    defer dvui.alphaSet(alpha);
    const tokens = theme.current();
    const active = control.pressed();
    const edge, const back, const color = if (active)
        .{ tokens.pink, tokens.pink, tokens.ink }
    else if (selected)
        .{ tokens.paper, tokens.paper, tokens.ink }
    else if (control.hovered)
        .{ tokens.line, tokens.panel, tokens.paper }
    else
        .{ tokens.line, tokens.ink, tokens.muted };
    const rs = control.wd.contentRectScale();
    const width = control.wd.contentRect().w;
    var painter: Painter = .init(rs);
    painter.rect(0, 0, width, tab_height, edge);
    // The line under the tabs closes the outline.
    painter.rect(1, 1, width - 2, tab_height - 1, back);
    if (control.ring()) painter.border(1, 1, width - 2, tab_height - 2, 1, tokens.blue);
    painter.finish();
    text.paint(rs, tab.label, rim, 5, .{ .color = color });
    if (count) |unread| {
        const x = rim + text.body.width(tab.label) + count_gap;
        text.paint(rs, unread, x, 5, .{ .color = if (selected) color else tokens.blue });
    }
}

/// The content of the selected tab. Tab stops here, so that a panel without controls can be read.
const Panel = struct {
    column: *layout.Flex,

    const padding = 8;
    /// The ring is one pixel thick, two pixels away.
    const reach = 3;

    fn init(src: std.lang.SourceLocation, opts: dvui.Options) Panel {
        const defaults: dvui.Options = .{ .role = .tab_panel, .padding = .{ .y = padding } };
        const column = layout.column(src, .{}, defaults.override(opts));
        dvui.tabIndexSet(column.wd.id, null, column.wd.borderRectScale().r);
        return .{ .column = column };
    }

    fn deinit(self: *Panel) void {
        const wd = &self.column.wd;
        // The pointer brought the focus, so there is no ring.
        const quiet = dvui.dataGetPtrDefault(null, wd.id, "_quiet", bool, false);
        // Its children had the first chance at these.
        for (dvui.events()) |*event| {
            if (!dvui.eventMatchSimple(event, wd)) continue;
            switch (event.evt) {
                .mouse => |mouse| if (mouse.action == .focus and !Layer.decorative()) {
                    event.handle(@src(), wd);
                    dvui.focusWidget(wd.id, null, event.num);
                    quiet.* = true;
                },
                .key => quiet.* = false,
                else => {},
            }
        }
        const focused = wd.id == dvui.focusedWidgetId();
        if (!focused) quiet.* = false;
        if (focused and !quiet.*) {
            const size = wd.borderRect().size();
            var painter: Painter = .init(wd.borderRectScale());
            painter.border(-reach, -reach, size.w + 2 * reach, size.h + 2 * reach, 1, theme.tone(.blue));
            painter.finish();
        }
        self.column.deinit();
    }
};

fn neighbor(tabs: []const Tab, index: usize, key: dvui.Event.Key) ?usize {
    if (!keys.plain(key)) return null;
    return roving.neighbor(tabs, index, switch (key.code) {
        .left => .back,
        .right => .forward,
        .home => .start,
        .end => .end,
        else => return null,
    });
}
