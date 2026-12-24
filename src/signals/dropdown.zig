//! One choice from many, in a list that opens.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const access = @import("../internal/access.zig");
const controls = @import("../kit/control.zig");
const fold = @import("../internal/fold.zig");
const frames = @import("../internal/frame.zig");
const identity = @import("../internal/identity.zig");
const label = @import("../readouts/label.zig");
const layout = @import("../kit/layout.zig");
const part = @import("../internal/part.zig");
const pick = @import("../internal/pick.zig");
const pixels = @import("../kit/pixels.zig");
const roving = @import("../internal/roving.zig");
const text = @import("../kit/text.zig");
const Layer = @import("../parallax.zig").Layer;
const Painter = pixels.Painter;

pub const Option = struct {
    id: []const u8,
    label: []const u8,
    disabled: bool = false,
};

pub const Reading = struct {
    label: []const u8,
    value: []const u8,
    selected: ?Option,
    options: []const Option,
    disabled: bool,
};

pub const LabelProps = types.Owned(label.Props, &.{"text"});
pub const Om = struct { label: types.Part(Reading, LabelProps) = .off };

pub const Props = struct {
    label: []const u8,
    /// The id of the selected option. The dropdown writes ids from `options` here: the slices
    /// themselves, which must outlive the frame.
    value: *[]const u8,
    options: []const Option,
    disabled: bool = false,
    /// The theme's blue without one.
    arrow: ?dvui.Color = null,
    /// Without a box: a line of blue text and the arrow. `fill` has no effect on it.
    flat: bool = false,
    /// Fill the control with a tone and write on it in ink. The list stays as it is.
    fill: ?types.Tone = null,
    /// The text of the control.
    face: text.Face = text.body,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

pub const Result = types.Result(Reading, []const u8);

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) Result {
    const before = props.value.*;
    var reading = read(props);
    var frame: frames.Frame(Reading) = .init(src, "Dropdown", props.regions, reading, frames.outside(opts));
    defer frame.deinit();
    const stack = layout.column(@src(), .{ .gap = 6 }, .{});
    defer stack.deinit();
    if (part.resolve(props.om.label, reading)) |shown| {
        var titled = types.complete(label.Props, shown, .{ .text = props.label });
        titled.tone = shown.tone orelse .muted;
        label.draw(@src(), titled, .{});
    }
    var control = frames.inside(opts, props.label);
    control.max_size_content = opts.max_size_content;
    const source = drawControl(@src(), props, &stack.wd, control);
    reading = read(props);
    frame.reading = reading;
    return .{
        .changed = !std.mem.eql(u8, before, props.value.*),
        .commit = if (source) |by| .{ .value = props.value.*, .source = by } else null,
        .reading = reading,
    };
}

fn read(props: Props) Reading {
    return .{
        .label = props.label,
        .value = props.value.*,
        .selected = if (roving.find(props.options, props.value.*)) |i| props.options[i] else null,
        .options = props.options,
        .disabled = props.disabled,
    };
}

const arrow_width = 9;

/// Where the parts of the control go.
const Geometry = struct {
    height: f32,
    pad_start: f32,
    pad_end: f32,
    text_y: f32,
    /// From the end of the control to the arrow.
    arrow_end: f32,
    arrow_y: f32,

    const boxed: Geometry = .{ .height = 27, .pad_start = 9, .pad_end = 28, .text_y = 7, .arrow_end = 9, .arrow_y = 11 };
    const flat: Geometry = .{ .height = 13, .pad_start = 0, .pad_end = 14, .text_y = 0, .arrow_end = 0, .arrow_y = 4 };

    fn of(props: Props) Geometry {
        return if (props.flat) flat else boxed;
    }
};

const State = struct {
    open: bool = false,
    /// The option that Enter picks, among those of this frame.
    index: ?usize = null,
    /// The hash of its id, which finds it again when the options change.
    highlighted: ?u64 = null,
    /// The keyboard moved the index, so it shows.
    keyed: bool = false,
    /// The index moved, and the list has yet to scroll there.
    follow: bool = false,
    scroll: dvui.ScrollInfo = .{ .vertical = .given },
    search: Search = .{},

    /// Put the highlight back on the option it was on. If that one is gone or disabled, the selected
    /// option takes over.
    fn reconcile(state: *State, options: []const Option, chosen: ?usize) void {
        const id = state.highlighted orelse {
            state.index = null;
            return;
        };
        const before = state.index;
        state.index = for (options, 0..) |option, i| {
            if (identity.hash(option.id) == id and !option.disabled) break i;
        } else chosen;
        // Under the pointer the list stays put, but what the keyboard picks from must be in view.
        if (state.keyed and state.index != before) state.follow = true;
    }

    fn remember(state: *State, options: []const Option) void {
        state.highlighted = if (state.open) if (state.index) |i| identity.hash(options[i].id) else null else null;
    }
};

/// `block` also holds the label. A click on it reaches the control.
fn drawControl(src: std.lang.SourceLocation, props: Props, block: *dvui.WidgetData, opts: dvui.Options) ?types.Source {
    const chosen = roving.find(props.options, props.value.*);
    const shown = if (chosen) |i| props.options[i].label else "";
    const geometry: Geometry = .of(props);
    const natural = geometry.pad_start + props.face.width(shown) + geometry.pad_end;
    const defaults: dvui.Options = .{ .role = .combo_box };
    var control: controls.Control = undefined;
    control.init(src, .{
        .size = .{ .w = if (opts.max_size_content) |most| @min(natural, most.w) else natural, .h = geometry.height },
        .disabled = props.disabled,
        .keys = .{ .text = true },
    }, defaults.override(opts));
    defer control.deinit();
    const state = dvui.dataGetPtrDefault(null, control.wd.id, "_dropdown", State, .{});
    if (props.disabled) state.open = false;
    state.reconcile(props.options, chosen);
    defer state.remember(props.options);

    var picked: ?Pick = null;
    while (control.next()) |input| switch (input) {
        .press => if (state.open) {
            state.open = false;
        } else unfold(state, chosen, false),
        // Press, drag to an option and release.
        .release => |pointer| if (state.open and !control.contains(pointer)) {
            const rs = control.wd.contentRectScale();
            const point = rs.r.topLeft().plus(.{ .x = pointer.x * rs.s, .y = pointer.y * rs.s });
            if (optionAt(props, &control.wd, state, point)) |index| picked = .{ .index = index, .source = .pointer };
        },
        .key => |key| if (press(props, state, chosen, key)) |action| {
            control.consume();
            if (action == .pick) if (state.index) |index| {
                picked = .{ .index = index, .source = .keyboard };
            };
        },
        .text => |typed| if (state.search.find(props.options, state.index orelse chosen, typed)) |index| {
            state.index = index;
            state.keyed = true;
            state.follow = true;
            // A closed list changes at once.
            if (!state.open) picked = .{ .index = index, .source = .keyboard };
        },
        .blur => state.open = false,
        else => {},
    };
    for (dvui.events()) |*event| {
        if (props.disabled or Layer.decorative() or event.evt != .mouse or event.evt.mouse.action != .focus) continue;
        if (!dvui.eventMatchSimple(event, block)) continue;
        event.handle(@src(), block);
        dvui.focusWidget(control.wd.id, null, event.num);
    }

    access.expanded(&control.wd, state.open);
    access.valueText(&control.wd, shown);
    drawFace(&control, props, shown);
    if (state.open) if (drawList(@src(), props, &control.wd, state, chosen)) |index| {
        picked = .{ .index = index, .source = .pointer };
    };

    const choice = picked orelse return null;
    state.open = false;
    dvui.refresh(null, @src(), control.wd.id);
    const option = props.options[choice.index];
    if (option.disabled or std.mem.eql(u8, option.id, props.value.*)) return null;
    props.value.* = option.id;
    return choice.source;
}

const Pick = struct { index: usize, source: types.Source };

fn unfold(state: *State, chosen: ?usize, keyed: bool) void {
    state.open = true;
    state.index = chosen;
    state.keyed = keyed;
    state.follow = true;
    state.scroll.viewport.y = 0;
}

/// What a key does. Null leaves it to others.
fn press(props: Props, state: *State, chosen: ?usize, key: dvui.Event.Key) ?enum { move, pick } {
    if (key.mod.control() or key.mod.command()) return null;
    if (key.matchBind("activate")) {
        // A space can be a part of the name that is being typed.
        if (key.code == .space and state.search.typing()) return null;
        if (key.action != .down) return .move;
        if (state.open) {
            state.open = false;
            return .pick;
        }
        unfold(state, chosen orelse roving.first(props.options), true);
        return .move;
    }
    if (!state.open) {
        if (key.code != .up and key.code != .down) return null;
        unfold(state, chosen orelse roving.first(props.options), true);
        return .move;
    }
    const page: isize = @max(1, @as(isize, @trunc(state.scroll.viewport.h / row_height)));
    const next = switch (key.code) {
        .up => step(props.options, state.index, -1),
        .down => step(props.options, state.index, 1),
        .page_up => step(props.options, state.index, -page),
        .page_down => step(props.options, state.index, page),
        .home => roving.first(props.options),
        .end => roving.last(props.options),
        .escape => {
            state.open = false;
            return .move;
        },
        else => return null,
    };
    state.index = next orelse state.index;
    state.keyed = true;
    state.follow = true;
    return .move;
}

/// The option some places away. It stops at the ends, and passes over what is disabled.
fn step(options: []const Option, from: ?usize, by: isize) ?usize {
    const start: isize = @intCast(from orelse return if (by < 0) roving.last(options) else roving.first(options));
    const end: isize = @intCast(options.len - 1);
    const direction: isize = if (by < 0) -1 else 1;
    const target = std.math.clamp(start + by, 0, end);
    var i = target;
    while (i >= 0 and i <= end) : (i += direction) if (!options[@intCast(i)].disabled) return @intCast(i);
    // Nothing further on, so stay as close as possible.
    i = target - direction;
    while ((i - start) * direction > 0) : (i -= direction) if (!options[@intCast(i)].disabled) return @intCast(i);
    return from;
}

fn drawFace(control: *controls.Control, props: Props, shown: []const u8) void {
    const alpha = dvui.alpha(if (props.disabled) controls.disabled_alpha else 1);
    defer dvui.alphaSet(alpha);
    const tokens = theme.current();
    const geometry: Geometry = .of(props);
    const height = geometry.height;
    const rs = control.wd.contentRectScale();
    const width = control.wd.contentRect().w;
    const hot = control.hovered or control.pressed();
    var painter: Painter = .init(rs);
    if (props.flat) {
        if (control.ring()) painter.border(-3, -3, width + 6, height + 6, 1, tokens.blue);
    } else if (props.fill) |tone| {
        painter.rect(0, 0, width, height, if (hot or control.ring()) tokens.paper else theme.tone(tone));
    } else {
        painter.rect(0, 0, width, height, if (hot) tokens.panel else tokens.ink);
        painter.border(0, 0, width, height, 1, if (control.ring()) tokens.blue else if (hot) tokens.muted else tokens.line);
    }
    const filled = props.fill != null and !props.flat;
    const arrow = props.arrow orelse if (filled) tokens.ink else tokens.blue;
    // Five steps down to a point.
    for (0..5) |i| {
        const inset = pixels.number(i);
        painter.rect(width - geometry.arrow_end - arrow_width + inset, geometry.arrow_y + inset, arrow_width - 2 * inset, 1, arrow);
    }
    painter.finish();
    text.paintClipped(rs, shown, geometry.pad_start, geometry.text_y, width - geometry.pad_start - geometry.pad_end, .{
        .color = if (props.flat and !hot) tokens.blue else if (filled) tokens.ink else tokens.paper,
        .face = props.face,
        .dy = if (props.flat) 0 else 1,
    });
}

const row_height = 22;
/// Border and padding of the list.
const rim = 2;
/// Between the control and the list.
const offset = 2;
const mark_x = 8;
const mark = 4;
const text_x = 20;

/// Where the list goes: below the control, or above it when there is more room.
fn listRect(props: Props, control: *const dvui.WidgetData) dvui.Rect.Physical {
    const rs = control.contentRectScale();
    const window = dvui.windowRectPixels();
    var widest: f32 = 0;
    for (props.options) |option| widest = @max(widest, text.body.width(option.label));
    const width = @max(rs.r.w, (2 * rim + text_x + widest + 8) * rs.s);
    const tall = (2 * rim + pixels.number(props.options.len * row_height)) * rs.s;
    const gap = offset * rs.s;
    const below = window.y + window.h - (rs.r.y + rs.r.h) - gap;
    const above = rs.r.y - window.y - gap;
    const flip = below < tall and above > below;
    const room = @max((2 * rim + row_height) * rs.s, @min(tall, if (flip) above else below));
    return .{
        .x = @max(window.x, @min(rs.r.x, window.x + window.w - width)),
        .y = if (flip) rs.r.y - gap - room else rs.r.y + rs.r.h + gap,
        .w = width,
        .h = room,
    };
}

fn optionAt(props: Props, control: *const dvui.WidgetData, state: *const State, point: dvui.Point.Physical) ?usize {
    const rect = listRect(props, control);
    const s = control.contentRectScale().s;
    if (!rect.contains(point)) return null;
    const y = (point.y - rect.y) / s - rim + state.scroll.viewport.y;
    if (y < 0) return null;
    const index: usize = @trunc(y / row_height);
    return if (index < props.options.len and !props.options[index].disabled) index else null;
}

/// The open list, on top of everything else. Returns the option that was clicked.
fn drawList(
    src: std.lang.SourceLocation,
    props: Props,
    control: *dvui.WidgetData,
    state: *State,
    chosen: ?usize,
) ?usize {
    const place = listRect(props, control);
    var popup: dvui.FloatingWidget = undefined;
    popup.init(src, .{}, .{
        .role = .list_box,
        .label = .{ .text = props.label },
        .rect = .cast(dvui.windowRectScale().rectFromPhysical(place)),
    });
    defer popup.deinit();
    closeOutside(state, control, popup.data());

    const rs = control.contentRectScale();
    const width = place.w / rs.s;
    const tall = place.h / rs.s;
    const tokens = theme.current();
    var painter: Painter = .init(popup.data().contentRectScale());
    painter.scale = rs.s;
    painter.rect(0, 0, width, tall, tokens.ink);
    painter.border(0, 0, width, tall, 1, tokens.line);
    painter.finish();

    const view = tall - 2 * rim;
    state.scroll.virtual_size = .{ .w = width - 2 * rim, .h = pixels.number(props.options.len * row_height) };
    if (state.follow) if (state.index) |index| {
        const top = pixels.number(index * row_height);
        const current = &state.scroll.viewport.y;
        current.* = if (top < current.*) top else @max(current.*, top + row_height - view);
    };
    state.follow = false;
    const scroll = dvui.scrollArea(@src(), .{ .scroll_info = &state.scroll, .vertical_bar = if (Layer.decorative()) .hide else .auto_overlay, .process_events_after = !Layer.decorative() }, .{
        .role = .none,
        .background = false,
        .rect = .{ .x = rim, .y = rim, .w = width - 2 * rim, .h = view },
    });
    defer scroll.deinit();

    var clicked: ?usize = null;
    for (props.options, 0..) |option, i| {
        var wd: dvui.WidgetData = .init(@src(), .{}, .{
            .id_extra = identity.extra(option.id),
            .name = "Option",
            .role = .list_box_option,
            .label = .{ .text = option.label },
            .min_size_content = .{ .w = 0, .h = row_height },
            .expand = .horizontal,
        });
        wd.register();
        const touch = pick.touch(&wd, option.disabled);
        if (touch.moved) {
            state.index = i;
            state.keyed = false;
        }
        if (touch.clicked) clicked = i;
        access.selected(&wd, chosen == i);
        if (state.index == i) if (control.accesskit_node()) |node| {
            dvui.AccessKit.nodeSetActiveDescendant(node, wd.id.asU64());
        };
        drawOption(&wd, option, chosen == i, touch.hovered and !state.keyed or state.keyed and state.index == i);
        wd.minSizeSetAndRefresh();
        wd.minSizeReportToParent();
    }
    pick.keepFocus(popup.data());
    return clicked;
}

fn drawOption(wd: *const dvui.WidgetData, option: Option, checked: bool, lit: bool) void {
    const alpha = dvui.alpha(if (option.disabled) controls.disabled_alpha else 1);
    defer dvui.alphaSet(alpha);
    const tokens = theme.current();
    const rs = wd.contentRectScale();
    var painter: Painter = .init(rs);
    if (lit) painter.rect(0, 0, wd.contentRect().w, row_height, tokens.blue);
    if (checked) painter.rect(mark_x, (row_height - mark) / 2, mark, mark, tokens.pink);
    painter.finish();
    const color = if (lit) tokens.ink else if (checked) tokens.paper else tokens.muted;
    text.paint(rs, option.label, text_x, 5, .{ .color = color });
}

/// A press anywhere else closes the list, and still does what it does there.
fn closeOutside(state: *State, control: *const dvui.WidgetData, popup: *const dvui.WidgetData) void {
    for (dvui.events()) |*event| {
        if (event.evt != .mouse) continue;
        const mouse = event.evt.mouse;
        if (mouse.action != .press or mouse.floating_win == popup.id) continue;
        if (!control.borderRectScale().r.contains(mouse.p)) state.open = false;
    }
}

/// Letters typed in quick succession spell the start of a label.
const Search = struct {
    typed: [32]u8 = undefined,
    len: usize = 0,
    /// When the last letter came.
    at: i128 = 0,

    const pause = std.time.ns_per_s;

    fn typing(search: *const Search) bool {
        return search.len > 0 and dvui.frameTimeNS() - search.at < pause;
    }

    fn find(search: *Search, options: []const Option, from: ?usize, letters: []const u8) ?usize {
        if (!search.typing()) search.len = 0;
        if (search.len == 0 and std.mem.eql(u8, letters, " ")) return null;
        // Half a letter would match nothing.
        if (letters.len <= search.typed.len - search.len) {
            @memcpy(search.typed[search.len..][0..letters.len], letters);
            search.len += letters.len;
        }
        search.at = dvui.frameTimeNS();
        return lookup(options, from, search.typed[0..search.len]);
    }
};

/// The option whose label starts with what was typed. One letter, however often, goes to the next
/// option that starts with it.
fn lookup(options: []const Option, from: ?usize, typed: []const u8) ?usize {
    var letters = (std.unicode.Utf8View.init(typed) catch return null).iterator();
    const first = letters.nextCodepointSlice() orelse return null;
    const same = while (letters.nextCodepointSlice()) |letter| {
        if (!fold.startsWith(letter, first)) break false;
    } else true;
    const prefix = if (same) first else typed;
    const start = if (from) |index| index + @intFromBool(same) else 0;
    for (0..options.len) |i| {
        const index = (start + i) % options.len;
        const option = options[index];
        if (!option.disabled and fold.startsWith(option.label, prefix)) return index;
    }
    return null;
}

const sample = [_]Option{
    .{ .id = "a", .label = "ALPHA", .disabled = true },
    .{ .id = "b", .label = "BETA" },
    .{ .id = "c", .label = "BASS", .disabled = true },
    .{ .id = "d", .label = "BUS" },
    .{ .id = "e", .label = "ECHO", .disabled = true },
};

test "steps stop at the ends and pass over what is disabled" {
    try std.testing.expectEqual(3, step(&sample, 1, 1).?);
    try std.testing.expectEqual(3, step(&sample, 3, 1).?);
    try std.testing.expectEqual(1, step(&sample, 3, -1).?);
    try std.testing.expectEqual(1, step(&sample, 1, -1).?);
    try std.testing.expectEqual(1, step(&sample, null, 1).?);
    try std.testing.expectEqual(3, step(&sample, null, -1).?);
    try std.testing.expectEqual(3, step(&sample, 1, 10).?);
    try std.testing.expectEqual(null, step(&.{}, null, 1));
}

test "typing finds a label" {
    try std.testing.expectEqual(3, lookup(&sample, 1, "b").?);
    try std.testing.expectEqual(1, lookup(&sample, 3, "bb").?);
    try std.testing.expectEqual(3, lookup(&sample, 1, "bu").?);
    try std.testing.expectEqual(1, lookup(&sample, 1, "be").?);
    try std.testing.expectEqual(null, lookup(&sample, 1, "alp"));

    const cities = [_]Option{ .{ .id = "l", .label = "ŁÓDŹ" }, .{ .id = "o", .label = "Омск" }, .{ .id = "m", .label = "ŁEBA" } };
    try std.testing.expectEqual(0, lookup(&cities, null, "łó").?);
    try std.testing.expectEqual(2, lookup(&cities, 0, "ł").?);
    try std.testing.expectEqual(0, lookup(&cities, 2, "łŁ").?);
    try std.testing.expectEqual(1, lookup(&cities, 0, "ОМ").?);
}
