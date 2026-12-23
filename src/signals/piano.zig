//! Keys that play while they are held.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const access = @import("../internal/access.zig");
const contract = @import("../internal/contract.zig");
const controls = @import("../internal/control.zig");
const dim = @import("../internal/dim.zig");
const frames = @import("../internal/frame.zig");
const layout = @import("../internal/layout.zig");
const plot = @import("../internal/plot.zig");
const range = @import("../internal/range.zig");
const text = @import("../internal/text.zig");
const Layer = @import("../parallax.zig").Layer;
const Painter = @import("../internal/pixels.zig").Painter;

/// A MIDI number, where 60 is C4.
pub const Note = u7;

/// What happened to a note, in order.
pub const Event = union(enum) {
    on: On,
    /// Also when the piano becomes disabled while the note is down.
    off: Note,

    pub const On = struct {
        note: Note,
        source: types.Source,
        /// From 0 to 1. Lower on a key is harder.
        velocity: f64,
    };
};

pub const Reading = struct {
    from: Note,
    to: Note,
    /// Notes now down, lowest first.
    notes: []const Note,
    disabled: bool,
};

pub const Names = enum {
    off,
    /// The letter of every white key.
    all,
    /// Every C, with its octave.
    octaves,
};

pub const Om = struct { names: Names = .off };

pub const Props = struct {
    label: []const u8,
    /// First and last notes. A black key at an end brings in its neighbor.
    from: Note = 60,
    to: Note = 76,
    /// Notes held somewhere else, such as a MIDI input or a sequence.
    active: []const Note = &.{},
    /// White key size in whole pixels, including its gap of one.
    cell: f64 = 18,
    height: f64 = 72,
    disabled: bool = false,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

pub const Result = struct {
    /// This frame's notes. They last until the end of the frame.
    events: []const Event = &.{},
    reading: Reading,
};

const letters = [_][]const u8{ "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" };
const keyboard_velocity = 0.8;

fn isBlack(note: Note) bool {
    return letters[note % 12].len > 1;
}

fn nameOf(note: Note) []const u8 {
    const letter = letters[note % 12];
    return dvui.currentWindow().arena().print("{s}{d}", .{ letter, @as(i32, note / 12) - 1 }) catch letter;
}

/// Everyone who can hold a note: each finger, with the mouse as the first one, and the keyboard.
const Owner = enum(u8) {
    keyboard = dvui.enums.Button.FINGERS,
    _,

    const count = dvui.enums.Button.FINGERS + 1;

    fn finger(button: dvui.enums.Button) Owner {
        return @fromBackingInt(@intCast(button.finger()));
    }
};

const State = struct {
    /// Every owner holds at most one note.
    held: [Owner.count]?Note = @splat(null),
    /// The key that Tab goes to.
    home: Note = 0,

    fn holds(state: *const State, note: Note) bool {
        return std.mem.findScalar(?Note, &state.held, note) != null;
    }
};

/// The keys that a piano has, and where they are.
const Keys = struct {
    first: Note,
    last: Note,
    side: i32,
    height: i32,

    const Rect = struct { x: i32, y: i32 = 0, w: i32, h: i32 };

    fn of(from: Note, to: Note, side: i32, height: i32) Keys {
        return .{
            .first = if (isBlack(from)) from - 1 else from,
            .last = if (isBlack(to)) to + 1 else to,
            .side = side,
            .height = height,
        };
    }

    /// How many white keys lie before a note.
    fn whitesBefore(keys: Keys, note: u8) i32 {
        var whites: i32 = 0;
        var other = keys.first;
        while (other < note) : (other += 1) whites += @intFromBool(!isBlack(other));
        return whites;
    }

    fn width(keys: Keys) i32 {
        return keys.whitesBefore(@as(u8, keys.last) + 1) * keys.side;
    }

    fn rect(keys: Keys, note: Note) Rect {
        const x = keys.whitesBefore(note) * keys.side;
        if (!isBlack(note)) return .{ .x = x, .w = keys.side - 1, .h = keys.height };
        return .{
            .x = x - share(keys.side, 0.3) - 1,
            .w = share(keys.side, 0.6) + 1,
            .h = share(keys.height, 0.6),
        };
    }

    fn share(size: i32, part: f64) i32 {
        return @intFromFloat(range.round(@as(f64, @floatFromInt(size)) * part));
    }

    /// The key under a point. Black keys lie on top, and the gaps between white ones are silent.
    fn at(keys: Keys, point: dvui.Point) ?Note {
        for ([_]bool{ true, false }) |black| {
            var note = keys.first;
            while (true) : (note += 1) {
                if (isBlack(note) == black and contains(keys.rect(note), point)) return note;
                if (note == keys.last) break;
            }
        }
        return null;
    }

    fn contains(area: Rect, point: dvui.Point) bool {
        const right: f32 = @floatFromInt(area.x + area.w);
        return point.x >= @as(f32, @floatFromInt(area.x)) and point.x < right and
            point.y >= 0 and point.y < @as(f32, @floatFromInt(area.h));
    }

    /// Lower on a key is harder.
    fn velocity(keys: Keys, note: Note, y: f32) f64 {
        const depth = std.math.clamp(@as(f64, y) / @as(f64, @floatFromInt(keys.rect(note).h)), 0, 1);
        return range.round((0.3 + 0.7 * depth) * 100) / 100;
    }
};

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) Result {
    contract.require("piano", props.from < props.to, "expected from < to");
    const side = contract.check("piano", range.pixels(props.cell, 8));
    const height = contract.check("piano", range.pixels(props.height, 24));
    const keys: Keys = .of(props.from, props.to, side, height);
    var result: Result = .{ .reading = .{
        .from = keys.first,
        .to = keys.last,
        .notes = props.active,
        .disabled = props.disabled,
    } };
    var frame: frames.Frame(Reading) = .init(src, "Piano", props.regions, result.reading, frames.outside(opts));
    defer frame.deinit();
    result = drawKeys(@src(), props, keys, frames.inside(opts, props.label));
    frame.reading = result.reading;
    return result;
}

const Session = struct {
    state: *State,
    keys: Keys,
    events: std.ArrayList(Event) = .empty,

    /// Give an owner another note, or none. A note that several hold sounds once.
    fn hold(session: *Session, owner: Owner, note: ?Note, source: types.Source, velocity: f64) void {
        const slot = &session.state.held[@backingInt(owner)];
        const before = slot.*;
        if (before == note) return;
        slot.* = null;
        if (before) |old| if (!session.state.holds(old)) session.report(.{ .off = old });
        const new = note orelse return;
        if (!session.state.holds(new)) session.report(.{ .on = .{ .note = new, .source = source, .velocity = velocity } });
        slot.* = new;
    }

    fn silence(session: *Session, owner: Owner) void {
        session.hold(owner, null, .pointer, 0);
    }

    /// Follow a finger. It slides from key to key, and off the piano.
    fn touch(session: *Session, owner: Owner, point: dvui.Point) void {
        const note = session.keys.at(point) orelse return session.silence(owner);
        session.state.home = note;
        session.hold(owner, note, .pointer, session.keys.velocity(note, point.y));
    }

    fn report(session: *Session, event: Event) void {
        session.events.append(dvui.currentWindow().arena(), event) catch
            dvui.log.err("totemui ran out of memory for the notes of a piano", .{});
    }
};

fn drawKeys(src: std.lang.SourceLocation, props: Props, keys: Keys, opts: dvui.Options) Result {
    const size: dvui.Size = .{ .w = @floatFromInt(keys.width()), .h = @floatFromInt(keys.height) };
    const canvas = layout.row(src, .{}, .{ .role = .group, .label = opts.label, .min_size_content = size });
    defer canvas.deinit();
    var surface: controls.Control = undefined;
    surface.init(@src(), .{ .size = size, .disabled = props.disabled }, plot.cover(size, opts));
    defer surface.deinit();
    const state = dvui.dataGetPtrDefault(null, surface.wd.id, "_piano", State, .{});
    if (state.home < keys.first or state.home > keys.last) state.home = keys.first;
    var session: Session = .{ .state = state, .keys = keys };
    const hovered = if (props.disabled) null else play(&surface, &session);
    // Something else took a finger, or the piano is off.
    for (0..dvui.enums.Button.FINGERS) |finger| {
        const button: dvui.enums.Button = if (finger == 0) .left else touchButton(finger - 1);
        const capture = dvui.captureMouseGet(button);
        const captured = if (capture) |held| held.id == surface.wd.id else false;
        if (captured and props.disabled) dvui.captureMouseCustom(null, 0, button);
        if (!captured or props.disabled) session.silence(@fromBackingInt(@intCast(finger)));
    }
    if (props.disabled) session.silence(.keyboard);

    var ids: [128]dvui.Id = undefined;
    var ring: ?Note = null;
    const start = state.home;
    var note = keys.first;
    while (true) : (note += 1) {
        const area = keys.rect(note);
        var control: controls.Control = undefined;
        const inner: dvui.Size = .{ .w = @floatFromInt(area.w), .h = @floatFromInt(area.h) };
        control.init(@src(), .{
            .size = inner,
            .disabled = props.disabled,
            .keys = .{ .activate = true, .travel = true },
        }, .{
            .id_extra = note,
            .label = .{ .text = nameOf(note) },
            .tab_index = plot.tabIndex(note == start, opts),
            .rect = .{ .x = @floatFromInt(area.x), .w = inner.w, .h = inner.h },
        });
        defer control.deinit();
        ids[note] = control.wd.id;
        if (note == start) plot.handOver(&surface, &control);
        handle(&control, &session, note);
        if (control.ring()) ring = note;
        access.toggled(&control.wd, state.holds(note) or std.mem.findScalar(Note, props.active, note) != null);
        if (note == keys.last) break;
    }
    if (state.home != start) dvui.focusWidget(ids[state.home], null, null);

    var down: [128]bool = @splat(false);
    for (props.active) |active| down[active] = true;
    for (state.held) |held| if (held) |sounding| {
        down[sounding] = true;
    };
    paint(canvas.wd.contentRectScale(), props, keys, &down, hovered, ring);
    return .{ .events = session.events.items, .reading = .{
        .from = keys.first,
        .to = keys.last,
        .notes = sorted(&down),
        .disabled = props.disabled,
    } };
}

fn touchButton(index: usize) dvui.enums.Button {
    const first: usize = @backingInt(dvui.enums.Button.touch0);
    return @fromBackingInt(@intCast(first + index));
}

fn sorted(down: *const [128]bool) []const Note {
    var notes: std.ArrayList(Note) = .empty;
    for (down, 0..) |is_down, note| if (is_down) {
        notes.append(dvui.currentWindow().arena(), @intCast(note)) catch break;
    };
    return notes.items;
}

/// Follow every finger. `Control` knows one pointer only, so this reads the events itself.
/// Returns the key under an idle pointer.
fn play(surface: *controls.Control, session: *Session) ?Note {
    if (Layer.decorative()) return null;
    var hovered: ?Note = null;
    for (dvui.events()) |*event| {
        if (event.evt != .mouse or !dvui.eventMatchSimple(event, &surface.wd)) continue;
        const mouse = event.evt.mouse;
        const owner: Owner = .finger(mouse.button);
        const point = surface.wd.contentRectScale().pointFromPhysical(mouse.p);
        switch (mouse.action) {
            .focus => {
                event.handle(@src(), &surface.wd);
                // The key under the pointer takes the focus over from here, without a ring.
                surface.state.quiet = true;
                dvui.focusWidget(surface.wd.id, null, event.num);
                if (session.keys.at(point)) |note| session.state.home = note;
                continue;
            },
            .press => {
                if (!mouse.button.pointer()) continue;
                dvui.captureMouse(&surface.wd, event.num);
                session.touch(owner, point);
            },
            .motion => {
                const capture = dvui.captureMouseGet(mouse.button) orelse continue;
                if (capture.id != surface.wd.id) continue;
                session.touch(owner, point);
            },
            .release => {
                if (!mouse.button.pointer()) continue;
                dvui.captureMouseCustom(null, event.num, mouse.button);
                session.silence(owner);
            },
            .position => {
                if (event.target_widgetId == null) hovered = session.keys.at(point);
                dvui.cursorSet(.hand);
                continue;
            },
            else => continue,
        }
        event.handle(@src(), &surface.wd);
        dvui.refresh(null, @src(), surface.wd.id);
    }
    return hovered;
}

fn handle(control: *controls.Control, session: *Session, note: Note) void {
    while (control.next()) |input| switch (input) {
        // Assistive technology clicks a key. The pointer's own press goes to the piano.
        .press => session.hold(.keyboard, note, .keyboard, keyboard_velocity),
        .release, .cancel, .blur => session.silence(.keyboard),
        .key => |key| {
            if (key.mod.control() or key.mod.command() or key.mod.alt()) continue;
            if (plays(key)) {
                control.consume();
                if (key.action == .down) session.hold(.keyboard, note, .keyboard, keyboard_velocity);
                continue;
            }
            const next: i32 = switch (key.code) {
                .right => @as(i32, note) + 1,
                .left => @as(i32, note) - 1,
                .up => @as(i32, note) + 12,
                .down => @as(i32, note) - 12,
                .home => session.keys.first,
                .end => session.keys.last,
                else => continue,
            };
            control.consume();
            if (next >= session.keys.first and next <= session.keys.last) session.state.home = @intCast(next);
        },
        .key_up => |key| if (plays(key)) {
            control.consume();
            session.silence(.keyboard);
        },
        else => {},
    };
}

fn plays(key: dvui.Event.Key) bool {
    return switch (key.code) {
        .space, .enter, .kp_enter => true,
        else => false,
    };
}

const face: text.Face = .{ .tracking = 0 };

fn paint(rs: dvui.RectScale, props: Props, keys: Keys, down: *const [128]bool, hovered: ?Note, ring: ?Note) void {
    const outer = theme.set(dim.tokens(props.disabled));
    defer _ = theme.set(outer);
    const tokens = theme.current();
    for ([_]bool{ false, true }) |black| {
        var painter: Painter = .init(rs);
        var note = keys.first;
        while (true) : (note += 1) {
            if (isBlack(note) == black) {
                const area = keys.rect(note);
                const color = if (down[note]) tokens.pink else if (black) tokens.ink else tokens.paper;
                const border = if (hovered == note)
                    tokens.blue
                else if (down[note]) tokens.pink else if (black) tokens.muted else tokens.paper;
                painter.rect(area.x, area.y, area.w, area.h, color);
                painter.border(area.x, area.y, area.w, area.h, 1, border);
                if (ring == note) painter.border(area.x + 2, area.y + 2, area.w - 4, area.h - 4, 1, tokens.blue);
            }
            if (note == keys.last) break;
        }
        painter.finish();
        if (!black) paintNames(rs, props.om.names, keys, tokens.ink);
    }
}

fn paintNames(rs: dvui.RectScale, names: Names, keys: Keys, color: dvui.Color) void {
    var note = keys.first;
    while (true) : (note += 1) {
        const name: []const u8 = switch (names) {
            .off => "",
            .all => if (isBlack(note)) "" else letters[note % 12],
            .octaves => if (note % 12 == 0) nameOf(note) else "",
        };
        const area = keys.rect(note);
        const room: f32 = @floatFromInt(area.w);
        const x = @as(f32, @floatFromInt(area.x)) + @floor((room - face.width(name)) / 2);
        text.paint(rs, name, x, @floatFromInt(area.h - 16), .{ .color = color, .face = face });
        if (note == keys.last) break;
    }
}

test "black ends bring in their neighbors" {
    const keys: Keys = .of(61, 70, 20, 72);
    try std.testing.expectEqual(60, keys.first);
    try std.testing.expectEqual(71, keys.last);
    try std.testing.expectEqual(140, keys.width());
    try std.testing.expectEqual(127, Keys.of(0, 126, 20, 72).last);
}

test "black keys lie on top, and gaps are silent" {
    const keys: Keys = .of(60, 76, 20, 72);
    try std.testing.expectEqual(Keys.Rect{ .x = 13, .w = 13, .h = 43 }, keys.rect(61));
    try std.testing.expectEqual(61, keys.at(.{ .x = 16, .y = 10 }));
    try std.testing.expectEqual(60, keys.at(.{ .x = 16, .y = 50 }));
    try std.testing.expectEqual(null, keys.at(.{ .x = 19.5, .y = 50 }));
    try std.testing.expectEqual(null, keys.at(.{ .x = 5, .y = 72 }));
    try std.testing.expectEqual(0.65, keys.velocity(60, 36));
}
