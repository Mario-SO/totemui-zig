//! The settings around a specimen: choices, switches and the list of optional parts.
const std = @import("std");
const totemui = @import("totemui");

const dvui = totemui.dvui;
const layout = totemui.kit.layout;
const theme = totemui.theme;

/// One option per tag of an enum, on as many lines as it takes.
pub fn choices(src: std.lang.SourceLocation, axis: []const u8, value: anytype) void {
    choose(src, axis, value, .wrap);
}

/// The same on a single line, for a row with other settings.
pub fn choicesInRow(src: std.lang.SourceLocation, axis: []const u8, value: anytype) void {
    choose(src, axis, value, .row);
}

fn choose(
    src: std.lang.SourceLocation,
    axis: []const u8,
    value: anytype,
    arrangement: totemui.signals.selector.Arrangement,
) void {
    const Choice = @typeInfo(@TypeOf(value)).pointer.child;
    const options = comptime options: {
        const names = @typeInfo(Choice).@"enum".field_names;
        var list: [names.len]totemui.signals.selector.Option = undefined;
        for (&list, names) |*option, name| option.* = .{ .id = name, .label = titled(name) };
        const final = list;
        break :options final;
    };
    var id: []const u8 = @tagName(value.*);
    const result = totemui.selector(src, .{
        .label = axis,
        .value = &id,
        .options = &options,
        .arrangement = arrangement,
    }, .{});
    if (result.changed) value.* = std.meta.stringToEnum(Choice, id).?;
}

/// `reading_size` becomes `Reading size`.
fn titled(comptime name: []const u8) []const u8 {
    comptime {
        var text: [name.len]u8 = undefined;
        for (&text, name, 0..) |*to, from, i| to.* = if (from == '_') ' ' else if (i == 0) std.ascii.toUpper(from) else from;
        const final = text;
        return &final;
    }
}

pub fn capitals(comptime name: []const u8) []const u8 {
    comptime {
        var text: [name.len]u8 = undefined;
        for (&text, name) |*to, from| to.* = if (from == '_') ' ' else std.ascii.toUpper(from);
        const final = text;
        return &final;
    }
}

/// The parts that a specimen can show, one bool per part, and whether their list is open.
pub fn Parts(comptime Flags: type) type {
    return struct { open: bool = false, show: Flags = .{} };
}

/// The `OM +` button and the list behind it. `parts` points to a `Parts`.
pub fn optional(src: std.lang.SourceLocation, parts: anytype) void {
    const stack = layout.column(src, .{ .gap = 4 }, .{ .expand = .horizontal });
    defer stack.deinit();
    const action = if (parts.open) "OM -" else "OM +";
    const result = totemui.button(@src(), .{ .action = action }, .{
        .label = .{ .text = "Optionally maximal settings" },
    });
    if (result.clicked != null) parts.open = !parts.open;
    if (!parts.open) return;

    const names = comptime @typeInfo(@TypeOf(parts.show)).@"struct".field_names;
    const gap = 8;
    const width = stack.wd.contentRect().w;
    const fit: usize = @intFromFloat(@max(1, @floor((width + gap) / (160 + gap))));
    const columns = @min(fit, names.len);
    const count: f32 = @floatFromInt(columns);
    const each = @floor((width - gap * (count - 1)) / count);
    var line: ?*layout.Flex = null;
    inline for (names, 0..) |name, i| {
        if (i % columns == 0) {
            if (line) |done| done.deinit();
            line = layout.row(@src(), .{ .gap = gap }, .{ .id_extra = i });
        }
        _ = totemui.optionRow(@src(), .{
            .name = comptime capitals(name),
            .selected = &@field(parts.show, name),
            .width = each,
        }, .{ .id_extra = i });
    }
    if (line) |done| done.deinit();
}

/// The settings of a signal: the switch that disables it, and its optional parts.
pub fn signal(src: std.lang.SourceLocation, off: *bool, parts: anytype) void {
    const stack = layout.column(src, .{ .gap = 4 }, .{ .expand = .horizontal });
    defer stack.deinit();
    disabled(@src(), off);
    optional(@src(), parts);
}

/// The switch that disables a signal.
pub fn disabled(src: std.lang.SourceLocation, value: *bool) void {
    _ = totemui.toggle(src, .{
        .label = "DISABLED",
        .checked = value,
        .om = .{ .state = .on },
        .regions = .{ .leading = .plain(settingLabel) },
    }, .{});
}

/// The name of a switch, as a region in front of it.
pub fn settingLabel(reading: totemui.signals.toggle.Reading) void {
    note(@src(), reading.label);
}

/// The specimen itself, set apart from its settings.
pub fn specimen(src: std.lang.SourceLocation) *layout.Flex {
    return layout.column(src, .{ .gap = 6 }, .{ .expand = .horizontal, .margin = .{ .y = 6 } });
}

/// A bordered row that can hold focus itself, so that shortcuts can belong to it.
pub fn focusable(src: std.lang.SourceLocation, enabled: bool, name: []const u8) *layout.Flex {
    const row = layout.row(src, .{ .gap = 16, .line_gap = 6, .cross = .center, .wrap = true }, .{
        .expand = .horizontal,
        .padding = .all(13),
        .role = .group,
        .label = .{ .text = name },
    });
    const wd = &row.wd;
    if (enabled) {
        dvui.tabIndexSet(wd.id, null, wd.borderRectScale().r);
        for (dvui.events()) |*event| {
            if (!dvui.eventMatchSimple(event, wd) or event.evt != .mouse) continue;
            if (event.evt.mouse.action == .focus) {
                event.handle(@src(), wd);
                dvui.focusWidget(wd.id, null, event.num);
            }
        }
    }
    const focused = enabled and wd.id == dvui.focusedWidgetId();
    const size = wd.borderRect().size();
    var painter: totemui.kit.pixels.Painter = .init(wd.borderRectScale());
    painter.border(0, 0, size.w, size.h, 1, if (focused) theme.tone(.blue) else theme.current().line);
    painter.finish();
    return row;
}

/// A row that wraps, for settings and controls that sit side by side.
pub fn wrapping(src: std.lang.SourceLocation, gap: f32) *layout.Flex {
    return layout.row(src, .{ .gap = gap, .line_gap = gap, .cross = .center, .wrap = true }, .{ .expand = .horizontal });
}

pub const Link = struct {
    text: []const u8,
    /// Muted text at the other end.
    code: []const u8 = "",
    current: bool = false,
    underlined: bool = false,
    /// Turn blue under the pointer.
    lights_up: bool = false,
};

/// A text link. Returns whether it was followed.
pub fn link(src: std.lang.SourceLocation, props: Link, opts: dvui.Options) bool {
    const face = totemui.kit.text.body;
    const code_width = face.width(props.code);
    const gap: f32 = if (props.code.len > 0) 8 else 0;
    const named: dvui.Options = .{ .name = "Link", .role = .link, .label = .{ .text = props.text } };
    var control: totemui.kit.control.Control = undefined;
    control.init(src, .{ .size = .{ .w = face.width(props.text) + gap + code_width, .h = 15 } }, named.override(opts));
    defer control.deinit();
    const followed = control.click() != null;

    const rs = control.wd.contentRectScale();
    var painter: totemui.kit.pixels.Painter = .init(rs);
    control.drawRing(&painter, .blue);
    painter.finish();
    totemui.kit.text.paint(rs, props.text, 0, 1, .{ .color = theme.tone(if (props.current or (props.lights_up and control.hot())) .blue else .paper) });
    if (props.underlined) {
        var line: totemui.kit.pixels.Painter = .init(rs);
        line.rect(0, 13, face.width(props.text), 1, theme.tone(.blue));
        line.finish();
    }
    const right = control.wd.contentRect().w - code_width;
    totemui.kit.text.paint(rs, props.code, right, 1, .{ .color = theme.tone(.muted) });
    return followed;
}

/// The frame rate of a clock, as a menu.
pub fn fps(src: std.lang.SourceLocation, label: []const u8, clock: *totemui.Clock) void {
    fpsWith(src, .{ .label = label, .flat = true }, clock);
}

pub const Fps = struct {
    label: []const u8,
    flat: bool = false,
    fill: ?totemui.Tone = null,
    face: totemui.kit.text.Face = totemui.kit.text.body,
};

pub fn fpsWith(src: std.lang.SourceLocation, props: Fps, clock: *totemui.Clock) void {
    const options = comptime options: {
        var list: [totemui.Fps.choices.len]totemui.signals.dropdown.Option = undefined;
        for (&list, totemui.Fps.choices) |*option, rate| option.* = .{
            .id = @tagName(rate),
            .label = std.fmt.comptimePrint("{d} FPS", .{rate.rate()}),
        };
        break :options list;
    };
    var id: []const u8 = @tagName(clock.fps);
    const result = totemui.dropdown(src, .{
        .label = props.label,
        .value = &id,
        .options = &options,
        .flat = props.flat,
        .fill = props.fill,
        .face = props.face,
    }, .{});
    if (result.changed) clock.fps = std.meta.stringToEnum(totemui.Fps, id).?;
}

/// A line of muted text.
pub fn note(src: std.lang.SourceLocation, text: []const u8) void {
    totemui.kit.text.draw(src, text, .{ .color = theme.tone(.muted) }, .{});
}

/// Muted text that wraps in a narrow column.
pub fn remark(src: std.lang.SourceLocation, text: []const u8) void {
    totemui.kit.text.paragraph(src, text, .{ .color = theme.tone(.muted) }, .{
        .min_size_content = .{ .w = 252 },
        .max_size_content = .width(252),
        .expand = .none,
    });
}

/// `print` on the frame's arena.
pub fn print(comptime format: []const u8, arguments: anytype) []const u8 {
    return dvui.currentWindow().arena().print(format, arguments) catch "";
}

test "names read as titles" {
    try std.testing.expectEqualStrings("Reading size", comptime titled("reading_size"));
    try std.testing.expectEqualStrings("LAST CHANGE", comptime capitals("last_change"));
}
