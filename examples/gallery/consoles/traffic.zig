//! 02: a sector of aircraft that fly the clearances they are given.
const std = @import("std");
const totemui = @import("totemui");
const airspace = @import("airspace.zig");
const frames = @import("console.zig");
const motion = @import("motion.zig");

const dvui = totemui.dvui;
const layout = totemui.kit.layout;
const theme = totemui.theme;
const print = frames.print;
const Conflicts = airspace.Conflicts;
const Painter = totemui.kit.pixels.Painter;
const Plot = totemui.readouts.scope.Plot;
const Point = totemui.Point;
const State = airspace.State;

const keys = [_]totemui.readouts.face_keys.Key{
    .{ .key = "A", .action = "NEXT", .face = .blue },
    .{ .key = "S", .action = "PREV", .face = .green },
    .{ .key = "D", .action = "ISSUE", .face = .red },
    .{ .key = "F", .action = "HDOF", .face = .pink },
};
const key_actions = [_]airspace.Key{ .next, .previous, .issue, .hand_off };

const upper = 428;
const lower = 310;
const radar_width = 392;
const telemetry_width = 176;
const cursor_width = 214;

pub fn draw(src: std.lang.SourceLocation, state: *State, clock: *totemui.Clock, width: f32) void {
    const console: frames.Console = .init(src, "console-traffic", "SECTOR TRAFFIC / TELEMETRY");
    defer console.deinit();
    const dt = motion.tick(clock, &console.box.wd);
    if (dt > 0) state.advance(dt);

    const conflicts = state.conflicts();
    console.masthead(.{
        .number = "02",
        .title = "SECTOR TRAFFIC / TELEMETRY",
        .instrument = "SECTOR 12",
        .keys = &keys,
        .status = print("{d} TRK  /  {d} CNF  /  {d} CLR", .{ state.inSector(), conflicts.len, state.issued }),
        .clock = clock,
    });
    {
        const wide = width >= frames.wide;
        const narrow = width < 360;
        const deck: Deck = .init(@src(), wide, upper + 1 + lower);
        defer deck.deinit();
        const total = deck.box.wd.contentRect().w;
        const telemetry_x = radar_width + 1;
        const cursor_x = telemetry_x + telemetry_width + 1;
        const rest_x = cursor_x + cursor_width + 1;
        drawRadar(deck.cell(@src(), "SECTOR 12", .{ .w = radar_width, .h = upper }), state, &conflicts, if (wide) 384 else 256);
        const telemetry = print("TELEMETRY / {s}", .{state.current().id});
        drawTelemetry(deck.cell(@src(), telemetry, .{ .x = telemetry_x, .w = telemetry_width, .h = upper }), state);
        drawCursor(deck.cell(@src(), "CURSOR", .{ .x = cursor_x, .w = cursor_width, .h = upper }), state, conflicts.len);
        drawFilters(deck.cell(@src(), "FILTER", .{ .x = rest_x, .w = total - rest_x, .h = upper }), state, conflicts.len, narrow);
        const y = upper + 1;
        drawClearance(deck.cell(@src(), "CLEAR", .{ .x = telemetry_x, .y = y, .w = rest_x - 1 - telemetry_x, .h = lower }), state, narrow);
        drawComms(deck.cell(@src(), "COMMS", .{ .x = rest_x, .y = y, .w = total - rest_x, .h = lower }), state, wide);
        drawStrips(deck.cell(@src(), "STRIPS", .{ .y = y, .w = radar_width, .h = lower }), state, &conflicts);
    }
    if (console.pressed(&keys)) |i| state.press(key_actions[i]);
}

const Deck = frames.Deck;

fn drawRadar(cell: frames.Cell, state: *State, conflicts: *const Conflicts, size: f64) void {
    defer cell.deinit();
    var blips: [airspace.count]totemui.readouts.scope.Blip = undefined;
    for (&blips, &state.targets, 0..) |*blip, *target, i| blip.* = .{
        .id = target.id,
        .point = target.point(),
        .kind = target.kind,
        .tone = if (i == state.selected) .pink else if (state.dimmed(target)) .muted else if (airspace.involved(conflicts, i)) .red else null,
    };
    const picture: Picture = .{ .state = state, .conflicts = conflicts };
    var selection: ?[]const u8 = state.current().id;
    totemui.scope(@src(), .{
        .size = size,
        .sweep = .off,
        .selection = &selection,
        .overlay = .init(&picture, Picture.draw),
        .blips = &blips,
        .om = .{ .range_grid = .{ .with = .{
            .system = .cartesian,
            .trail = state.current().trail.items(),
            .om = .{ .center = false, .quadrants = .{
                .upper_left = "N W",
                .upper_right = "N E",
                .lower_left = "S W",
                .lower_right = "S E",
            } },
        } } },
    }, .{ .tag = "traffic-radar" });
    if (selection) |id| state.select(id);

    const row = frames.line(@src(), .center);
    defer row.deinit();
    totemui.scale(@src(), .{ .max = 128, .ticks = &.{ 0, 64, 128 }, .format = miles, .om = .{ .labels = true } }, .{});
    for ([_][]const u8{ "TRK", "X", "Y" }, [_]f64{ airspace.count, state.cursor.x, state.cursor.y }, 0..) |name, number, i| {
        totemui.value(@src(), .{ .value = .{ .number = number }, .om = .{ .prefix = .{ .text = name } } }, .{ .id_extra = i });
    }
    totemui.label(@src(), .{
        .text = if (state.vector) "LOCK" else "FREE",
        .tone = if (state.vector) .blue else .muted,
    }, .{});
}

fn miles(arena: std.mem.Allocator, value: f64) std.mem.Allocator.Error![]const u8 {
    return arena.print("{d}{s}", .{ value, if (value == 128) "NM" else "" });
}

/// What lies between the grid and the blips.
const Picture = struct {
    state: *const State,
    conflicts: *const Conflicts,

    fn draw(picture: *const Picture, plot: Plot) void {
        const state = picture.state;
        const target = state.current();
        const here = place(plot, target.point());
        const aim = place(plot, state.cursor);
        const tokens = theme.current();
        var painter: Painter = .init(dvui.parentGet().data().contentRectScale());
        if (state.corridor) {
            const corners = [_]Point{ .{ .x = -64, .y = -21 }, .{ .x = -64, .y = -11 }, .{ .x = 64, .y = 29 }, .{ .x = 64, .y = 19 } };
            // The dashes run on around the corners.
            var travelled: f32 = 0;
            for (corners, 0..) |corner, i| {
                const from = place(plot, corner);
                const to = place(plot, corners[(i + 1) % corners.len]);
                stroke(&painter, from, to, tokens.line, .{ .on = 2, .off = 2, .start = travelled });
                travelled += to.diff(from).length();
            }
        }
        for (&state.targets, 0..) |*other, i| {
            const from = place(plot, other.point());
            const a = std.math.degreesToRadians(other.hdg);
            const reach = other.spd / 12;
            stroke(&painter, from, .{
                .x = from.x + @as(f32, @floatCast(@sin(a) * reach)),
                .y = from.y - @as(f32, @floatCast(@cos(a) * reach)),
            }, if (state.dimmed(other)) tokens.line else if (i == state.selected) tokens.pink else tokens.muted, null);
        }
        for (picture.conflicts.items()) |pair| {
            const from = place(plot, state.targets[pair.a].point());
            stroke(&painter, from, place(plot, state.targets[pair.b].point()), tokens.red, .{ .on = 1, .off = 2 });
        }
        stroke(&painter, here.plus(.{ .x = 4, .y = 4 }), here.plus(.{ .x = 18, .y = 18 }), tokens.paper, null);
        if (state.vector) stroke(&painter, here, aim, tokens.blue, .{ .on = 2, .off = 2 });
        painter.finish();

        const size: f32 = @floatFromInt(plot.size);
        if (state.transponder) for (&state.targets, 0..) |*other, i| {
            if (i == state.selected or state.dimmed(other)) continue;
            picture.drawTag(i, place(plot, other.point()), size);
        };
        {
            const cross = layout.row(@src(), .{}, .{ .rect = .{ .x = aim.x - 5, .y = aim.y - 5, .w = 10, .h = 10 } });
            defer cross.deinit();
            totemui.marker(@src(), .{ .shape = .plus, .tone = .blue }, .{});
        }
        {
            const block = layout.row(@src(), .{}, .{ .rect = .{
                .x = @min(here.x + 18, size - 70),
                .y = @min(here.y + 18, size - 40),
            } });
            defer block.deinit();
            totemui.callout(@src(), .{ .accent = .signal, .lines = .{
                .first = print("{s} {s}", .{ target.id, target.squawk }),
                .second = print("FL{d} {s}", .{ motion.round(target.alt), &airspace.three(target.hdg) }),
                .third = print("{d}KT {s}", .{ target.spd, if (target.hold) "HOLD" else if (target.handed) "HDOF" else "S12" }),
            } }, .{});
        }
        if (state.alerts and picture.conflicts.len > 0) {
            const pair = picture.conflicts.items()[0];
            const at = place(plot, state.targets[pair.a].point());
            const block = layout.row(@src(), .{}, .{ .rect = .{
                .x = @max(2, @min(at.x - 30, size - 66)),
                .y = @max(2, at.y - 40),
            } });
            defer block.deinit();
            totemui.callout(@src(), .{ .accent = .secondary, .lines = .{
                .first = "CONFLICT",
                .second = print("{s} {s}", .{ state.targets[pair.a].id, state.targets[pair.b].id }),
            } }, .{});
        }
    }

    /// A tag stands to the right of its target, or to the left near the edge.
    fn drawTag(picture: *const Picture, index: usize, at: dvui.Point, size: f32) void {
        const target = &picture.state.targets[index];
        const left = at.x > size - 64;
        const x = if (left) 0 else at.x + 6;
        const block = layout.row(@src(), .{ .justify = if (left) .end else .start }, .{ .id_extra = index, .rect = .{
            .x = x,
            .y = at.y - 17,
            .w = if (left) at.x - 10 else size - x,
        } });
        defer block.deinit();
        totemui.dataTag(@src(), .{
            .title = target.id,
            .value = .{ .text = print("FL{d}", .{motion.round(target.alt)}) },
            .state = if (airspace.involved(picture.conflicts, index)) .selected else .idle,
        }, .{});
    }
};

fn place(plot: Plot, point: Point) dvui.Point {
    const at = plot.project(point);
    return .{ .x = @floatFromInt(at.x), .y = @floatFromInt(at.y) };
}

const Dash = struct { on: f32, off: f32, start: f32 = 0 };

/// A line of one pixel without antialiasing, as `shape-rendering: crispEdges` draws it.
fn stroke(painter: *Painter, from: dvui.Point, to: dvui.Point, color: dvui.Color, dash: ?Dash) void {
    const way = to.diff(from);
    const flat = @abs(way.x) >= @abs(way.y);
    const reach = @max(@abs(way.x), @abs(way.y));
    // One step for each device pixel along the longer axis.
    const step = 1 / painter.scale;
    const count: usize = @trunc(@max(1, reach / step));
    for (0..count) |i| {
        const part = (@as(f32, @floatFromInt(i)) + 0.5) / @as(f32, @floatFromInt(count));
        if (dash) |pattern| {
            if (@mod(pattern.start + part * way.length(), pattern.on + pattern.off) >= pattern.on) continue;
        }
        const x = from.x + way.x * part;
        const y = from.y + way.y * part;
        if (flat) painter.rect(x - step / 2, y - 0.5, step, 1, color) else painter.rect(x - 0.5, y - step / 2, 1, step, color);
    }
}

fn drawTelemetry(cell: frames.Cell, state: *const State) void {
    defer cell.deinit();
    const target = state.current();
    totemui.dataTag(@src(), .{ .title = "ALT", .value = .{ .text = print("FL{d}", .{motion.round(target.alt)}) } }, .{});
    totemui.dataTag(@src(), .{ .title = "HDG", .value = .{ .text = print("{s}", .{&airspace.three(target.hdg)}) } }, .{});
    totemui.dataTag(@src(), .{ .title = "SPD", .value = .{ .text = print("{d} KT", .{target.spd}) } }, .{});
    totemui.dataTag(@src(), .{
        .title = "SQUAWK",
        .value = .{ .text = target.squawk },
        // Everyone flying by sight squawks 1200.
        .state = if (std.mem.eql(u8, target.squawk, "1200")) .pinned else .idle,
    }, .{});
    totemui.dataTag(@src(), .{ .title = "SECTOR", .value = .{ .text = if (target.handed) "13" else "12" } }, .{});
    totemui.delta(@src(), .{ .baseline = target.cleared_alt, .current = motion.round(target.alt), .om = .{ .current = .on } }, .{});
    totemui.counter(@src(), .{ .current = @floatFromInt(state.inSector()), .total = 8 }, .{});
    const row = frames.line(@src(), .start);
    defer row.deinit();
    totemui.scale(@src(), .{
        .orientation = .vertical,
        .max = 400,
        .ticks = &.{ 0, 100, 200, 300, 400 },
        .om = .{ .labels = true },
    }, .{});
    totemui.meter(@src(), .{
        .value = target.alt,
        .max = 400,
        .orientation = .vertical,
        .om = .{ .threshold = target.cleared_alt, .scale = .off },
    }, .{ .label = .{ .text = "Altitude" } });
}

fn drawCursor(cell: frames.Cell, state: *State, conflicts: usize) void {
    defer cell.deinit();
    {
        var zoom: f32 = 1.35;
        const scale = dvui.scale(@src(), .{ .scale = &zoom }, .{});
        defer scale.deinit();
        _ = totemui.xyPad(@src(), .{
            .label = "Sector cursor",
            .value = &state.cursor,
            .x_label = "E",
            .y_label = "N",
            .om = .{ .axis_labels = .on, .coordinates = .on },
        }, .{ .tag = "traffic-cursor" });
    }
    const degrees = airspace.three(airspace.bearing(state.current().point(), state.cursor));
    totemui.value(@src(), .{
        .value = .{ .text = print("{s}", .{&degrees}) },
        .treatment = .accent,
        .om = .{ .prefix = .{ .text = "BRG" }, .unit = .{ .text = "DEG" } },
    }, .{});
    const inside = state.inSector();
    totemui.status(@src(), .{ .treatment = .accent, .items = &.{
        .{ .label = "TFC", .value = .{ .number = @floatFromInt(inside) } },
        .{ .label = "CONF", .value = .{ .number = @floatFromInt(conflicts) } },
        .{ .label = "HDOF", .value = .{ .number = @floatFromInt(airspace.count - inside) } },
        .{ .label = "CLR", .value = .{ .text = @tagName(state.clear) } },
    } }, .{ .expand = .horizontal });
}

const classes = [_]totemui.signals.selector.Option{
    .{ .id = "ALL", .label = "ALL" }, .{ .id = "diamond", .label = "HVY" }, .{ .id = "plus", .label = "MED" },
    .{ .id = "dot", .label = "LGT" }, .{ .id = "tick", .label = "VFR" },
};

fn drawFilters(cell: frames.Cell, state: *State, conflicts: usize, narrow: bool) void {
    defer cell.deinit();
    const on = struct {
        fn word(value: bool) []const u8 {
            return if (value) "ON" else "OFF";
        }
    }.word;
    _ = totemui.optionRow(@src(), .{ .name = "XPDR", .selected = &state.transponder, .om = .{
        .metadata = .{ .with = .{ .label = "TAG", .value = on(state.transponder) } },
    } }, .{});
    _ = totemui.optionRow(@src(), .{ .name = "VECTOR", .selected = &state.vector, .om = .{
        .metadata = .{ .with = .{ .label = "LCK", .value = if (state.vector) state.current().id else "--" } },
    } }, .{ .tag = "traffic-vector" });
    _ = totemui.optionRow(@src(), .{ .name = "CORRIDOR", .selected = &state.corridor, .om = .{
        .metadata = .{ .with = .{ .label = "J41", .value = on(state.corridor) } },
    } }, .{});
    _ = totemui.optionRow(@src(), .{ .name = "ALERTS", .selected = &state.alerts, .om = .{
        .confidence = .{ .value = @min(100, @as(f64, @floatFromInt(conflicts)) * 50) },
    } }, .{});
    var id: []const u8 = @tagName(state.filter);
    const result = totemui.selector(@src(), .{
        .label = "CLASS",
        .options = &classes,
        .arrangement = .{ .columns = if (narrow) 3 else 5 },
        .value = &id,
        .face = .plain(drawClass),
    }, .{});
    if (result.changed) state.filter = std.meta.stringToEnum(airspace.Class, id).?;
}

fn drawClass(face: totemui.signals.selector.Face) void {
    const row = layout.row(@src(), .{ .gap = 6, .cross = .center }, .{});
    defer row.deinit();
    const every = std.mem.eql(u8, face.option.id, "ALL");
    totemui.marker(@src(), .{
        .shape = if (every) .outline else std.meta.stringToEnum(totemui.readouts.marker.Shape, face.option.id).?,
        .tone = if (!face.checked) .muted else if (every) .paper else .pink,
    }, .{});
    totemui.kit.text.draw(@src(), face.option.label, .{
        .color = if (face.checked) theme.current().ink else theme.tone(.paper),
    }, .{});
}

const clearances = clearances: {
    const all = std.enums.values(airspace.Clearance);
    var items: [all.len]totemui.signals.wheel_selector.Item = undefined;
    for (&items, all) |*item, clearance| item.* = .{ .id = @tagName(clearance), .label = @tagName(clearance) };
    break :clearances items;
};

fn drawClearance(cell: frames.Cell, state: *State, narrow: bool) void {
    defer cell.deinit();
    var id: []const u8 = @tagName(state.clear);
    const wheel = totemui.wheelSelector(@src(), .{
        .label = "Clearance",
        .items = &clearances,
        .value = &id,
        .om = .{ .slots = !narrow },
    }, .{ .tag = "traffic-clearance" });
    if (wheel.changed) state.clear = std.meta.stringToEnum(airspace.Clearance, id).?;
    totemui.wheelSlot(@src(), .{ .label = @tagName(state.clear) }, .{});
    if (frames.pad(@src(), "ISSUE", keys[2], .{ .tag = "traffic-issue" })) state.issue();
    totemui.label(@src(), .{ .text = state.current().id, .tone = .pink }, .{});
}

fn drawComms(cell: frames.Cell, state: *const State, wide: bool) void {
    defer cell.deinit();
    const messages = state.messages.tail(4);
    var runs: [4]totemui.readouts.chat_output.Run = undefined;
    for (runs[0..messages.len], messages, 1..) |*run, *message, i| run.* = .{
        .text = print("{s}{s}", .{ message.text.text(), if (i < messages.len) "  /  " else "" }),
        .highlight = message.highlight,
    };
    totemui.chatOutput(@src(), .{
        .runs = runs[0..messages.len],
        .size = .compact,
        .highlight = .ink,
        .width = if (wide) 420 else 280,
        .om = .{ .header = .{ .text = "S12 / 128.40" }, .time = .{ .value = @floatFromInt(state.issued) } },
    }, .{ .expand = .horizontal });
    totemui.faceKeys(@src(), .{ .keys = &keys, .layout = .@"inline" }, .{});
}

const columns = [_]totemui.readouts.table.Column{
    .{ .id = "id", .label = "TRK" },
    .{ .id = "alt", .label = "FL", .@"align" = .end },
    .{ .id = "hdg", .label = "HDG", .@"align" = .end },
    .{ .id = "spd", .label = "KT", .@"align" = .end },
    .{ .id = "state", .label = "STATE" },
};

fn drawStrips(cell: frames.Cell, state: *State, conflicts: *const Conflicts) void {
    defer cell.deinit();
    var cells: [airspace.count][columns.len]totemui.readouts.table.Cell = undefined;
    var rows: [airspace.count]totemui.readouts.table.Row = undefined;
    for (&rows, &cells, &state.targets, 0..) |*row, *contents, *target, i| {
        const conflicted = airspace.involved(conflicts, i);
        contents.* = .{
            .{ .text = target.id },
            .{ .number = motion.round(target.alt) },
            .{ .text = print("{s}", .{&airspace.three(target.hdg)}) },
            .{ .number = target.spd },
            .{ .text = if (target.handed) "HDOF" else if (target.hold) "HOLD" else if (conflicted) "CNF" else "S12" },
        };
        row.* = .{
            .id = target.id,
            .label = print("{s} strip", .{target.id}),
            .tone = if (conflicted) .red else if (state.dimmed(target)) .muted else null,
            .cells = contents,
        };
    }
    var id = state.current().id;
    const result = totemui.table(@src(), .{
        .label = "Flight strips",
        .columns = &columns,
        .rows = &rows,
        .selected = .{ .choice = &id },
    }, .{ .tag = "traffic-strips" });
    if (result.changed) state.select(id);
}
