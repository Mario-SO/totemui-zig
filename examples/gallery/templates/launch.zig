//! Poll the stations, run the count, and follow the flight.
const std = @import("std");
const totemui = @import("totemui");
const kit = @import("kit.zig");

const dvui = totemui.dvui;
const layout = totemui.kit.layout;
const Event = totemui.readouts.event_lanes.Event;

const Station = enum { propulsion, guidance, weather, range, recovery };
const stations = std.enums.values(Station);

fn nameOf(station: Station) []const u8 {
    return switch (station) {
        .propulsion => "PROPULSION",
        .guidance => "GUIDANCE",
        .weather => "WEATHER",
        .range => "RANGE",
        .recovery => "RECOVERY",
    };
}

// Times are in seconds from liftoff.

const opening = -20;
const Call = struct { at: f64, text: []const u8, level: totemui.LogLevel = .info };
/// What happens when.
const calls = [_]Call{
    .{ .at = -15, .text = "INTERNAL POWER" },
    .{ .at = -8, .text = "TANKS PRESSED" },
    .{ .at = -3, .text = "IGNITION", .level = .warn },
    .{ .at = 0, .text = "LIFTOFF", .level = .good },
    .{ .at = 58, .text = "MAX Q", .level = .warn },
    .{ .at = cutoff, .text = "ENGINE CUTOFF" },
    .{ .at = 100, .text = "STAGE SEPARATION", .level = .good },
    .{ .at = orbit, .text = "ORBIT", .level = .good },
};
const cutoff = 96;
const orbit = 150;

const tracks = [_]totemui.readouts.event_lanes.Track{
    .{ .id = "veh", .label = "VEH", .events = &events(.{ -15, 0, 58 }, .diamond, .green) },
    .{ .id = "eng", .label = "ENG", .events = &events(.{ -8, -3, cutoff }, .square, .pink) },
    .{ .id = "stg", .label = "STG", .events = &events(.{ 100, orbit }, .cross, .blue) },
};

fn events(comptime times: anytype, shape: totemui.readouts.marker.Shape, tone: totemui.Tone) [times.len]Event {
    var list: [times.len]Event = undefined;
    inline for (&list, times) |*event, time| event.* = .{ .time = time - opening, .shape = shape, .tone = tone };
    return list;
}

/// Kilometers.
fn altitudeAt(time: f64) f64 {
    return if (time <= 0) 0 else @min(200, 200 * std.math.pow(f64, time / orbit, 1.7));
}

/// Percent of the speed in orbit.
fn speedAt(time: f64) f64 {
    return if (time <= 0) 0 else 100 * @min(1, std.math.pow(f64, time / orbit, 1.4));
}

/// Kilometers per second, for each percent.
const full_speed = 0.078;

/// Percent left in a tank. The second one drains a little faster.
fn fuelAt(time: f64, tank: usize) f64 {
    const burned = std.math.clamp(time / cutoff, 0, 1);
    return @max(4, 100 - burned * @as(f64, @floatFromInt(92 + tank * 4)));
}

/// T-00:20
fn clockText(buffer: *[8]u8, time: f64) []const u8 {
    const seconds: u32 = @intFromFloat(@abs(@floor(time)));
    const sign: u8 = if (time < 0) '-' else '+';
    return std.fmt.bufPrint(buffer, "T{c}{d:0>2}:{d:0>2}", .{ sign, seconds / 60, seconds % 60 }) catch unreachable;
}

pub const State = struct {
    time: f64 = opening,
    running: bool = false,
    aborted: bool = false,
    /// How many times faster than life.
    rate: []const u8 = "4",
    go: std.EnumArray(Station, bool) = go: {
        var go: std.EnumArray(Station, bool) = .initFill(true);
        go.set(.weather, false);
        break :go go;
    },
    asking: bool = false,
    clock: totemui.Clock = .init(.fps15),
    journal: kit.Journal = opened("POLL THE STATIONS"),

    fn opened(comptime text: []const u8) kit.Journal {
        @setEvalBranchQuota(20_000);
        var journal: kit.Journal = .{};
        journal.write(.{ .time = "T-00:20", .source = "LD" }, text, .{});
        return journal;
    }

    fn write(state: *State, at: f64, level: totemui.LogLevel, comptime format: []const u8, arguments: anytype) void {
        var buffer: [8]u8 = undefined;
        state.journal.write(.{ .time = clockText(&buffer, at), .source = "LD", .level = level }, format, arguments);
    }

    fn ready(state: *const State) bool {
        for (stations) |station| if (!state.go.get(station)) return false;
        return true;
    }

    fn flying(state: *const State) bool {
        return state.time >= 0 and !state.aborted;
    }

    fn finished(state: *const State) bool {
        return state.time >= orbit;
    }

    fn advance(state: *State, seconds: f64) void {
        const next = @min(orbit, state.time + seconds);
        for (calls) |call| {
            if (call.at > state.time and call.at <= next) state.write(call.at, call.level, "{s}", .{call.text});
        }
        state.time = next;
        if (state.finished()) state.running = false;
    }

    fn poll(state: *State, station: Station, go: bool) void {
        state.go.set(station, go);
        state.write(state.time, if (go) .good else .warn, "{s} {s}", .{ nameOf(station), if (go) "GO" else "NO GO" });
        // A station can stop the count, but nobody can stop a rocket.
        if (go or !state.running or state.time >= 0) return;
        state.running = false;
        state.write(state.time, .warn, "HOLD", .{});
    }

    fn allGo(state: *State) void {
        state.go = .initFill(true);
        state.write(state.time, .good, "ALL STATIONS GO", .{});
    }

    fn holdOrResume(state: *State) void {
        state.write(state.time, .info, "{s}", .{if (state.running) "HOLD" else "COUNT RESUMED"});
        state.running = !state.running;
    }

    fn abort(state: *State) void {
        state.asking = false;
        state.running = false;
        state.aborted = true;
        state.write(state.time, .@"error", "ABORT", .{});
    }

    /// Back to the start of the count. The stations keep their answers.
    fn recycle(state: *State) void {
        state.time = opening;
        state.running = false;
        state.aborted = false;
        state.journal = comptime opened("COUNT RECYCLED");
    }
};

pub fn draw(state: *State) void {
    if (state.running) {
        const rate = std.fmt.parseFloat(f64, state.rate) catch 1;
        const seconds = kit.seconds(&state.clock) * rate;
        if (seconds > 0) state.advance(seconds);
    }

    const page = layout.column(@src(), .{}, .{
        .expand = .horizontal,
        .role = .group,
        .label = .{ .text = "Launch control" },
    });
    defer page.deinit();
    drawHeader(state);
    drawAlert(state);

    const room = kit.room();
    const inner = @max(200, room - 18);
    const beside = room >= kit.wide;
    const widths = if (beside) kit.share(3, room, .{ 236, null, 220 }) else .{ room, room, room };
    const grid = layout.column(@src(), .{ .gap = kit.gap }, .{ .expand = .horizontal });
    defer grid.deinit();
    {
        const cells = kit.cells(@src(), beside);
        defer cells.deinit();
        drawStations(state, widths[0]);
        drawFlight(state, widths[1]);
        drawDownrange(state, widths[2]);
    }
    drawSequence(state, room, @max(140, inner - 60));
    {
        const panel = kit.panel(@src(), "CALLOUTS", room);
        defer panel.deinit();
        totemui.log(@src(), .{
            .label = "Callouts",
            .entries = state.journal.entries(dvui.currentWindow().arena()),
            .lines = 5,
            .width = kit.full,
        }, .{ .expand = .horizontal });
    }
    drawConfirmation(state);
}

fn drawHeader(state: *State) void {
    const bar = kit.bar(@src(), .{ .margin = .{ .h = 8 } });
    defer bar.deinit();
    {
        const row = kit.row(@src(), .{});
        defer row.deinit();
        totemui.value(@src(), .{ .value = .{ .text = "FLIGHT 07" } }, .{});
        totemui.live(@src(), .{ .state = if (state.running) .live else if (state.aborted) .offline else .held }, .{});
    }
    const row = kit.row(@src(), .{});
    defer row.deinit();
    _ = totemui.selector(@src(), .{ .label = "Speed", .value = &state.rate, .options = &.{
        .{ .id = "1", .label = "1×" },
        .{ .id = "4", .label = "4×" },
        .{ .id = "8", .label = "8×" },
    } }, .{});
    const over = state.aborted or state.finished();
    if (over) {
        if (totemui.button(@src(), .{ .action = "RECYCLE" }, .{ .tag = "launch recycle" }).clicked != null) state.recycle();
    } else {
        const count = totemui.button(@src(), .{
            .action = if (state.running) "HOLD" else "RESUME COUNT",
            .disabled = !state.ready() or (state.flying() and state.running),
        }, .{ .tag = "launch count" });
        if (count.clicked != null) state.holdOrResume();
    }
    const abort = totemui.button(@src(), .{ .action = "ABORT", .disabled = over }, .{ .tag = "launch abort" });
    if (abort.clicked != null) state.asking = true;
}

fn drawAlert(state: *State) void {
    const place: dvui.Options = .{ .expand = .horizontal, .margin = .{ .h = 4 } };
    if (state.aborted) {
        _ = totemui.alert(@src(), .{
            .title = "ABORTED",
            .level = .@"error",
            .content = .{ .text = "Recycle to start a new count." },
            .width = kit.full,
        }, place);
    } else if (!state.ready() and state.time < 0) {
        var missing: [stations.len][]const u8 = undefined;
        var count: usize = 0;
        for (stations) |station| if (!state.go.get(station)) {
            missing[count] = nameOf(station);
            count += 1;
        };
        const names = std.mem.join(dvui.currentWindow().arena(), ", ", missing[0..count]) catch "";
        _ = totemui.alert(@src(), .{
            .title = kit.print("WAITING ON {s}", .{names}),
            .level = .warn,
            .content = .{ .text = "Every station must be GO before the count can run." },
            .action = .init(state, drawAllGo),
            .width = kit.full,
        }, place);
    }
}

fn drawAllGo(state: *State, _: totemui.readouts.alert.Reading) void {
    if (totemui.button(@src(), .{ .action = "ALL GO" }, .{ .tag = "launch all go" }).clicked != null) state.allGo();
}

fn drawStations(state: *State, width: f32) void {
    const panel = kit.panel(@src(), "GO / NO GO", width);
    defer panel.deinit();
    for (stations, 0..) |station, i| {
        const bar = kit.bar(@src(), .{ .id_extra = i });
        defer bar.deinit();
        var go = state.go.get(station);
        totemui.label(@src(), .{ .text = nameOf(station), .tone = if (go) .paper else .pink }, .{});
        const row = layout.row(@src(), .{ .gap = 6, .cross = .center }, .{});
        defer row.deinit();
        const toggle = totemui.toggle(@src(), .{
            .label = nameOf(station),
            .checked = &go,
            .disabled = state.flying(),
        }, .{ .tag = nameOf(station) });
        if (toggle.changed) state.poll(station, go);
        totemui.stateLamp(@src(), .{ .state = if (go) .on else .off, .om = .{ .word = false } }, .{});
    }
}

fn drawFlight(state: *const State, width: f32) void {
    const panel = kit.panel(@src(), "FLIGHT", width);
    defer panel.deinit();
    const time = state.time;
    {
        const bar = kit.bar(@src(), .{});
        defer bar.deinit();
        {
            var three: f32 = 3;
            const scale = dvui.scale(@src(), .{ .scale = &three }, .{ .margin = .{ .y = 3 } });
            defer scale.deinit();
            var buffer: [8]u8 = undefined;
            totemui.value(@src(), .{
                .value = .{ .text = clockText(&buffer, time) },
                .treatment = if (state.flying()) .accent else .plain,
            }, .{});
        }
        totemui.status(@src(), .{ .items = &.{
            .{ .label = "ALT KM", .value = .{ .text = kit.print("{d:.1}", .{altitudeAt(time)}) } },
            .{ .label = "KM/S", .value = .{ .text = kit.print("{d:.2}", .{speedAt(time) * full_speed}) } },
        } }, .{});
    }

    // One sample every two seconds. The rest of the flight has no data yet.
    const samples = orbit / 2 + 1;
    var altitude: [samples]f64 = undefined;
    var velocity: [samples]f64 = undefined;
    for (&altitude, &velocity, 0..) |*high, *fast, i| {
        const at: f64 = @floatFromInt(i * 2);
        const seen = at <= @max(1, @floor(time));
        high.* = if (seen) altitudeAt(at) / 2 else std.math.nan(f64);
        fast.* = if (seen) speedAt(at) else std.math.nan(f64);
    }
    totemui.chart(@src(), .{
        .label = "Ascent",
        .series = &.{
            .{ .id = "alt", .label = "ALTITUDE", .samples = &altitude, .tone = .green },
            .{ .id = "vel", .label = "VELOCITY", .samples = &velocity, .tone = .blue },
        },
        .width = std.math.clamp(kit.room() - 44, 160, 720),
        .height = 130,
        .range = .{ .start = 0, .end = orbit },
        .format = kit.whole,
        .om = .{
            .scale = .{ .with = .{ .ticks = &.{ 0, 50, 100 } } },
            .axis = .{ .with = .{ .ticks = &.{ 0, 75, 150 } } },
        },
    }, .{});
}

fn drawDownrange(state: *const State, width: f32) void {
    const panel = kit.panel(@src(), "DOWNRANGE", width);
    defer panel.deinit();
    const pad: totemui.Point = .{ .x = -44, .y = -40 };
    const climb = @max(0, state.time) / orbit;
    totemui.scope(@src(), .{
        .size = 160,
        .sweep = if (state.flying() and !state.finished()) .scanning else .still,
        .angle = @mod(state.time * 40, 360),
        .blips = &.{
            .{ .id = "pad", .point = pad, .kind = .cross, .tone = .muted, .tag = "PAD" },
            .{
                .id = "veh",
                .point = .{ .x = pad.x + 88 * climb, .y = pad.y + 76 * std.math.pow(f64, climb, 0.6) },
                .kind = .diamond,
                .tone = if (state.aborted) .red else .green,
                .tag = "F07",
            },
        },
        .om = .{ .tags = true },
    }, .{});
    for ([_][]const u8{ "LOX", "RP1" }, [_]totemui.Tone{ .blue, .pink }, 0..) |name, tone, i| {
        const row = layout.row(@src(), .{ .gap = 16, .cross = .center }, .{ .id_extra = i });
        defer row.deinit();
        totemui.label(@src(), .{ .text = name, .tone = tone }, .{});
        totemui.meter(@src(), .{
            .value = fuelAt(state.time, i),
            .length = 150,
            .om = .{ .scale = .off },
        }, .{ .label = .{ .text = name } });
    }
}

fn drawSequence(state: *const State, width: f32, length: f32) void {
    const panel = kit.panel(@src(), "SEQUENCE", width);
    defer panel.deinit();
    const span = orbit - opening;
    const elapsed = state.time - opening;
    totemui.eventLanes(@src(), .{
        .tracks = &tracks,
        .window = .{ .start = 0, .end = span },
        .length = length,
        .om = .{ .playhead = .{ .with = .{ .at = elapsed } } },
    }, .{});
    totemui.timeAxis(@src(), .{ .elapsed = elapsed, .span = span, .length = length, .ticks = .major }, .{});
}

fn drawConfirmation(state: *State) void {
    const dialog = totemui.dialog(@src(), .{
        .title = "ABORT THE LAUNCH",
        .tone = .danger,
        .open = &state.asking,
        .actions = .init(state, drawAnswers),
    }, .{}) orelse return;
    defer dialog.deinit();
    const warning = if (state.flying())
        "The vehicle is in the air. This ends the flight."
    else
        "The count will have to start again.";
    totemui.kit.text.paragraph(@src(), warning, .{ .color = totemui.theme.tone(.paper), .line = 16 }, .{});
}

fn drawAnswers(state: *State, _: totemui.readouts.dialog.Reading) void {
    if (totemui.button(@src(), .{ .action = "CONTINUE" }, .{}).clicked != null) state.asking = false;
    if (totemui.button(@src(), .{ .action = "ABORT" }, .{ .tag = "launch confirm" }).clicked != null) state.abort();
}

const testing = std.testing;

test "the clock counts down to liftoff and up from it" {
    var buffer: [8]u8 = undefined;
    try testing.expectEqualStrings("T-00:20", clockText(&buffer, -20));
    try testing.expectEqualStrings("T-00:01", clockText(&buffer, -0.5));
    try testing.expectEqualStrings("T+00:00", clockText(&buffer, 0));
    try testing.expectEqualStrings("T+02:30", clockText(&buffer, 150));
}

test "the flight climbs to orbit while its tanks drain" {
    try testing.expectEqual(0, altitudeAt(-5));
    try testing.expectEqual(200, altitudeAt(orbit));
    try testing.expectApproxEqAbs(61.56, altitudeAt(75), 0.01);
    try testing.expectEqual(100, speedAt(orbit));
    try testing.expectEqual(100, fuelAt(-5, 0));
    try testing.expectEqual(8, fuelAt(orbit, 0));
    try testing.expectEqual(4, fuelAt(orbit, 1));
}

test "a frame calls out everything that it passes, once" {
    var state: State = .{};
    state.allGo();
    state.holdOrResume();
    state.advance(5);
    try testing.expectEqualStrings("INTERNAL POWER", state.journal.latest());
    const before = state.journal.count;
    state.advance(15);
    try testing.expectEqual(before + 3, state.journal.count);
    try testing.expectEqualStrings("LIFTOFF", state.journal.latest());
    try testing.expect(state.flying());
    state.advance(1000);
    try testing.expectEqual(orbit, state.time);
    try testing.expect(state.finished() and !state.running);
    try testing.expectEqualStrings("ORBIT", state.journal.latest());
}

test "a station stops the count, but not the flight" {
    var state: State = .{};
    try testing.expect(!state.ready());
    state.poll(.weather, true);
    try testing.expect(state.ready());
    state.holdOrResume();
    state.poll(.range, false);
    try testing.expect(!state.running);
    try testing.expectEqualStrings("HOLD", state.journal.latest());
    state.poll(.range, true);
    state.holdOrResume();
    state.advance(30);
    state.poll(.range, false);
    try testing.expect(state.running);
}

test "an aborted flight can be recycled" {
    var state: State = .{ .running = true, .time = 20 };
    state.abort();
    try testing.expect(!state.flying() and !state.running);
    try testing.expectEqualStrings("ABORT", state.journal.latest());
    state.recycle();
    try testing.expectEqual(opening, state.time);
    try testing.expectEqual(1, state.journal.count);
    try testing.expectEqualStrings("COUNT RECYCLED", state.journal.latest());
}
