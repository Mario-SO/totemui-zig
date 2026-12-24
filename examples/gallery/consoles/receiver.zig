//! The simulation behind the intercept console: emitters on the air, a receiver tuned to some of
//! them, and what it hears.
const std = @import("std");
const totemui = @import("totemui");
const bounded = @import("bounded.zig");
const motion = @import("motion.zig");

const Event = totemui.readouts.event_lanes.Event;
const Interval = totemui.Interval;
const Kind = totemui.readouts.blip.Kind;
const LogLevel = totemui.LogLevel;
const Tone = totemui.Tone;
const noise = motion.noise;
const round = motion.round;

pub const bins = 64;
pub const bin_mhz = 0.02;
/// Seconds of events on the lanes.
pub const span = 20;
const fall_rows = 20;

pub const Mode = enum {
    AM,
    FM,
    SSB,
    PSK,
    CW,

    pub fn kind(mode: Mode) Kind {
        return switch (mode) {
            .AM => .dot,
            .FM => .diamond,
            .SSB => .cross,
            .PSK => .plus,
            .CW => .tick,
        };
    }
};

pub const Emitter = struct {
    id: bounded.Line(12),
    f: f64,
    mode: Mode,
    width: f64,
    power: f64,
    period: f64 = 1,
    on: f64 = 1,
    phase: f64 = 0,
    bearing: f64,
    range: f64,
    /// When an injected signal ends. Null comes and goes by its period.
    until: ?f64 = null,

    fn sends(emitter: Emitter, t: f64) bool {
        if (emitter.until) |until| return t < until;
        // Before time zero the remainder is negative, and the emitter is on.
        return @rem(t + emitter.phase, emitter.period) < emitter.on;
    }
};

const fixed = [_]Emitter{
    .{ .id = .of("A1"), .f = 433.92, .mode = .FM, .width = 1.8, .power = 84, .period = 5, .on = 3.4, .phase = 0, .bearing = 38, .range = 44 },
    .{ .id = .of("B2"), .f = 434.15, .mode = .PSK, .width = 0.9, .power = 66, .period = 2.2, .on = 1.2, .phase = 0.7, .bearing = 122, .range = 30 },
    .{ .id = .of("C3"), .f = 433.6, .mode = .CW, .width = 0.5, .power = 54, .period = 1.3, .on = 0.5, .phase = 0.2, .bearing = 212, .range = 52 },
    .{ .id = .of("D4"), .f = 434.38, .mode = .AM, .width = 2.4, .power = 72, .period = 7, .on = 6, .phase = 2, .bearing = 300, .range = 22 },
    .{ .id = .of("E5"), .f = 433.36, .mode = .SSB, .width = 1.2, .power = 58, .period = 4, .on = 2.6, .phase = 1, .bearing = 255, .range = 38 },
    .{ .id = .of("F6"), .f = 435.05, .mode = .PSK, .width = 0.8, .power = 70, .period = 3.1, .on = 2.4, .phase = 1.6, .bearing = 160, .range = 56 },
};
const max_injected = 3;

pub const Lane = enum {
    BST,
    PKT,
    SYN,
    ERR,

    fn level(lane: Lane) LogLevel {
        return switch (lane) {
            .BST => .info,
            .PKT => .good,
            .SYN => .warn,
            .ERR => .@"error",
        };
    }
};

pub const Entry = struct { id: u64, time: f64, source: Lane, text: bounded.Line(24), level: LogLevel };

/// What the pads do, in their order.
pub const Pad = enum { capture, decode, inject, replay };

const Levels = [bins]f64;

pub const State = struct {
    t: f64 = 0,
    coarse: f64 = 49,
    fine: f64 = 50,
    gain: f64 = 68,
    squelch: f64 = 42,
    intermediate: f64 = 56,
    radio: f64 = 72,
    /// In bins.
    passband: Interval = .{ .start = 27, .end = 37 },
    mode: Mode = .FM,
    agc: bool = true,
    notch: bool = false,
    gate: bool = true,
    lock: bool = false,
    capturing: bool = true,
    capture_start: f64 = 0,
    decoded: u32 = 0,
    baseline: f64 = 48,
    command: [20]u8 = @splat(0),
    reply: bounded.Line(24) = .of("READY"),
    injected: bounded.Recent(Emitter, max_injected) = .{},
    history: [48]f64 = opening.history,
    lanes: std.EnumArray(Lane, Events) = .init(.{
        .BST = .{},
        .PKT = .{},
        .SYN = .of(&.{.{ .time = 0, .shape = .diamond, .tone = .blue }}),
        .ERR = .{},
    }),
    was_open: bool = false,
    next_packet: f64 = 0,
    last_capture: bounded.Recent(Event, 12) = .{},
    // Open on a full waterfall, for readers who keep motion off.
    peaks: Levels = opening.peaks,
    fall: [fall_rows]Levels = opening.fall,
    entries: bounded.Recent(Entry, 40) = .of(&.{
        .{ .id = 0, .time = 0, .source = .SYN, .text = .of("RX 01 UP"), .level = .good },
        .{ .id = 1, .time = 0, .source = .SYN, .text = .of("CAPTURE ARMED"), .level = .info },
    }),

    /// More than fingers can produce in the span of the lanes.
    const Events = bounded.Recent(Event, 256);

    pub fn advance(state: *State, dt: f64) void {
        state.t += dt;
        const t = state.t;
        while (state.injected.len > 0 and state.injected.items()[0].until.? <= t) state.injected.drop(1);
        const heard: Reception = .of(state);
        for (&state.peaks, heard.spectrum) |*peak, level| peak.* = @max(level, peak.* - 24 * dt);
        if (@mod(heard.frame, 2) == 0) {
            @memmove(state.fall[1..], state.fall[0 .. fall_rows - 1]);
            state.fall[0] = heard.spectrum;
        }
        @memmove(state.history[0 .. state.history.len - 1], state.history[1..]);
        state.history[state.history.len - 1] = heard.rssi;
        if (heard.open and !state.was_open) state.log(.BST, .square, .red, .print("OPEN {d} DB", .{heard.rssi}));
        state.was_open = heard.open;
        const target = heard.target() orelse return;
        if (!heard.open or t < state.next_packet) return;
        state.next_packet = t + 0.6 + 1.2 * noise(@floatFromInt(heard.frame), 0);
        if (target.mode == state.mode) {
            state.decoded = (state.decoded + 1) % 1000;
            state.log(.PKT, .tick, .green, .print("{s} {t} {d:.3}", .{ target.id.text(), target.mode, target.f }));
        } else {
            state.log(.ERR, .cross, .red, .print("{s} IS {t}", .{ target.id.text(), target.mode }));
        }
    }

    pub fn hit(state: *State, pad: Pad) void {
        const heard: Reception = .of(state);
        switch (pad) {
            .capture => {
                state.capturing = !state.capturing;
                state.baseline = heard.rssi;
                if (state.capturing) {
                    state.capture_start = state.t;
                    state.last_capture = .{};
                    state.log(.SYN, .diamond, .blue, .of("CAPTURE ON"));
                } else state.log(.SYN, .diamond, .pink, .of("CAPTURE HELD"));
            },
            .decode => if (heard.target()) |target| {
                if (target.mode == state.mode and heard.open) {
                    state.decoded += 1;
                    state.log(.PKT, .tick, .green, .print("{s} DECODED", .{target.id.text()}));
                } else state.log(.ERR, .cross, .red, .print("{s} IS {t}", .{ target.id.text(), target.mode }));
            } else state.log(.ERR, .cross, .red, .of("NO SIGNAL")),
            .inject => {
                // Count up from the newest signal: ids must stay unique while older ones expire.
                const last = if (state.injected.last()) |newest|
                    std.fmt.parseInt(u32, newest.id.text()[1..], 10) catch fixed.len
                else
                    fixed.len;
                const emitter: Emitter = .{
                    .id = .print("X{d}", .{last + 1}),
                    .f = heard.tuned + (heard.center - bins / 2) * bin_mhz,
                    .mode = state.mode,
                    .width = 1,
                    .power = 92,
                    .bearing = round(noise(state.t, 0) * 360),
                    .range = 18,
                    .until = state.t + 4,
                };
                state.injected.push(emitter);
                state.log(.BST, .plus, .pink, .print("{s} INJECTED", .{emitter.id.text()}));
            },
            .replay => {
                // Logging adds to the capture that is being replayed.
                const capture = state.last_capture;
                for (capture.tail(4)) |event| {
                    state.log(if (event.shape == .tick) .PKT else .BST, event.shape, .blue, .of("REPLAY"));
                }
                state.log(.SYN, .square, .blue, .of("REPLAY DONE"));
            },
        }
    }

    pub fn setLock(state: *State, lock: bool) void {
        state.lock = lock;
        state.baseline = Reception.of(state).rssi;
        if (lock) {
            state.log(.SYN, .diamond, .pink, .of("LOCKED"));
        } else state.log(.SYN, .diamond, .blue, .of("UNLOCKED"));
    }

    /// Tune to a frequency in MHz. False when it is out of range.
    pub fn tune(state: *State, f: f64) bool {
        if (!(f >= 430 and f <= 438)) return false;
        state.coarse = round((f - 430) / 0.08);
        state.fine = std.math.clamp(round(50 + (f - 430 - state.coarse * 0.08) / 0.002), 0, 100);
        return true;
    }

    /// Carry out what was typed: a frequency, `BW 200`, a mode, `LOCK` or `UNLOCK`.
    pub fn run(state: *State) void {
        var buffer: [20]u8 = undefined;
        const typed = std.mem.trim(u8, std.mem.sliceTo(&state.command, 0), " ");
        if (typed.len == 0) return;
        const text = std.ascii.upperString(&buffer, typed);
        state.reply = .print("{s} {s}", .{ if (state.obey(text)) "OK" else "ERR", text });
        state.command = @splat(0);
    }

    fn obey(state: *State, text: []const u8) bool {
        if (bandwidth(text)) |khz| {
            const center = (state.passband.start + state.passband.end) / 2;
            const width = std.math.clamp(round(khz / (bin_mhz * 1000)), 1, 30);
            const start = std.math.clamp(round(center - width / 2), 0, bins - width);
            state.passband = .{ .start = start, .end = start + width };
            return true;
        }
        if (std.meta.stringToEnum(Mode, text)) |mode| {
            state.mode = mode;
            return true;
        }
        if (std.mem.eql(u8, text, "LOCK") or std.mem.eql(u8, text, "UNLOCK")) {
            state.lock = text[0] == 'L';
            return true;
        }
        return !state.lock and state.tune(std.fmt.parseFloat(f64, text) catch return false);
    }

    pub fn failed(state: *const State) bool {
        return std.mem.startsWith(u8, state.reply.text(), "ERR");
    }

    fn log(state: *State, lane: Lane, shape: totemui.readouts.marker.Shape, tone: Tone, text: bounded.Line(24)) void {
        const event: Event = .{ .time = state.t, .shape = shape, .tone = tone };
        const events = state.lanes.getPtr(lane);
        while (events.len > 0 and events.items()[0].time <= state.t - span) events.drop(1);
        events.push(event);
        if (state.capturing) state.last_capture.push(event);
        const newest = state.entries.last().?;
        state.entries.push(.{ .id = newest.id + 1, .time = state.t, .source = lane, .text = text, .level = lane.level() });
    }
};

/// The number in `BW 200`.
fn bandwidth(text: []const u8) ?f64 {
    if (!std.mem.startsWith(u8, text, "BW")) return null;
    const digits = std.mem.trimStart(u8, text[2..], " ");
    if (digits.len == 0) return null;
    for (digits) |digit| if (!std.ascii.isDigit(digit)) return null;
    return std.fmt.parseFloat(f64, digits) catch null;
}

/// Everything the receiver works out from its settings at one instant.
pub const Reception = struct {
    tuned: f64,
    frame: i64,
    emitters: [fixed.len + max_injected]Emitter,
    count: usize,
    active: [fixed.len + max_injected]bool,
    spectrum: Levels,
    /// Middle of the passband, in bins.
    center: f64,
    rssi: f64,
    snr: f64,
    /// The squelch lets the signal through.
    open: bool,
    /// Index of the emitter in the passband that is closest to its middle.
    nearest: ?usize,

    pub fn of(state: *const State) Reception {
        return receive(state, state.injected.items());
    }

    pub fn target(heard: *const Reception) ?*const Emitter {
        return if (heard.nearest) |i| &heard.emitters[i] else null;
    }

    pub fn at(heard: *const Reception, bin: f64) f64 {
        return heard.tuned + (bin - bins / 2) * bin_mhz;
    }

    /// How far off the target is, in kHz.
    pub fn drift(heard: *const Reception) f64 {
        const found = heard.target() orelse return 0;
        return round((heard.at(heard.center) - found.f) * 1000);
    }

    pub fn errorRate(heard: *const Reception, mode: Mode) f64 {
        const found = heard.target() orelse return 0.5;
        if (!heard.open) return 0.5;
        return if (found.mode != mode) 0.08 else std.math.pow(f64, 10, -heard.snr / 9);
    }
};

/// `settings` is a `State`, or its settings alone while the first one is still being made.
fn receive(settings: anytype, injected: []const Emitter) Reception {
    const tuned = 430 + settings.coarse * 0.08 + (settings.fine - 50) * 0.002;
    var heard: Reception = .{
        .tuned = tuned,
        .frame = @trunc(@floor(settings.t * 15)),
        .emitters = undefined,
        .count = fixed.len + injected.len,
        .active = @splat(false),
        .spectrum = undefined,
        .center = (settings.passband.start + settings.passband.end) / 2,
        .rssi = 0,
        .snr = 0,
        .open = false,
        .nearest = null,
    };
    @memcpy(heard.emitters[0..fixed.len], &fixed);
    @memcpy(heard.emitters[fixed.len..heard.count], injected);
    for (heard.emitters[0..heard.count], heard.active[0..heard.count]) |emitter, *active| active.* = emitter.sends(settings.t);

    const floor = 5 + settings.radio * 0.12;
    const levels = &heard.spectrum;
    for (levels, 0..) |*level, i| {
        const bin: f64 = @floatFromInt(i);
        level.* = floor * (0.6 + 0.8 * noise(bin, @floatFromInt(heard.frame)));
        for (heard.emitters[0..heard.count], heard.active[0..heard.count]) |emitter, active| if (active) {
            const d = (heard.at(bin) - emitter.f) / (emitter.width * bin_mhz);
            level.* += emitter.power * (0.35 + settings.radio / 110) * @exp(-d * d) * (settings.gain / 68);
        };
    }
    const first: usize = @trunc(settings.passband.start);
    const end = @min(bins, @as(usize, @trunc(settings.passband.end)) + 1);
    if (settings.notch) silence(levels, first, end, floor);
    const peak = std.mem.max(f64, levels[first..end]);
    const reduction = if (settings.agc and peak > 70) 70 / peak else 1;
    for (levels) |*level| level.* = @min(100, level.* * reduction);
    heard.rssi = @min(100, round(std.mem.max(f64, levels[first..end]) * (0.6 + settings.intermediate / 125)));
    heard.snr = @max(0, round(heard.rssi - floor));
    heard.open = !settings.gate or heard.rssi >= settings.squelch;

    var closest: f64 = std.math.inf(f64);
    for (heard.emitters[0..heard.count], heard.active[0..heard.count], 0..) |emitter, active, i| if (active) {
        const bin = (emitter.f - tuned) / bin_mhz + bins / 2;
        if (bin < settings.passband.start - 1 or bin > settings.passband.end + 1) continue;
        if (@abs(bin - heard.center) >= closest) continue;
        closest = @abs(bin - heard.center);
        heard.nearest = i;
    };
    return heard;
}

/// The notch filter: hold down the strongest signal outside the passband.
fn silence(levels: *Levels, first: usize, end: usize, floor: f64) void {
    var strongest: ?usize = null;
    for (levels, 0..) |level, i| {
        if (i >= first and i < end) continue;
        if (strongest == null or level > levels[strongest.?]) strongest = i;
    }
    const middle = strongest orelse return;
    for (levels[middle -| 2..@min(bins, middle + 3)]) |*level| level.* = @min(level.*, floor);
}

/// The seconds before the console opens.
const opening = opening: {
    @setEvalBranchQuota(2_000_000);
    var history: [48]f64 = undefined;
    for (&history, 0..) |*sample, i| sample.* = round(30 + 14 * noise(@floatFromInt(i), 0));
    var fall: [fall_rows]Levels = undefined;
    for (&fall, 0..) |*row, i| row.* = receive(.{
        .t = 2 - @as(f64, @floatFromInt(i)) / 7.5,
        .coarse = @as(f64, 49),
        .fine = @as(f64, 50),
        .gain = @as(f64, 68),
        .squelch = @as(f64, 42),
        .intermediate = @as(f64, 56),
        .radio = @as(f64, 72),
        .passband = Interval{ .start = 27, .end = 37 },
        .agc = true,
        .notch = false,
        .gate = true,
    }, &.{}).spectrum;
    var peaks = fall[0];
    for (fall) |row| for (&peaks, row) |*peak, level| {
        peak.* = @max(peak.*, level);
    };
    break :opening .{ .history = history, .fall = fall, .peaks = peaks };
};

/// An error rate as the console prints it: `0.50`, or `3E-7`.
pub fn printRate(rate: f64) bounded.Line(12) {
    if (rate >= 0.1) return .print("{d:.2}", .{rate});
    var exponent = @floor(@log10(rate));
    var digit = round(rate / std.math.pow(f64, 10, exponent));
    if (digit >= 10) {
        digit = 1;
        exponent += 1;
    }
    return .print("{d}E{d}", .{ digit, exponent });
}

test "the receiver opens on the signal it is tuned to" {
    const state: State = .{};
    const heard: Reception = .of(&state);
    try std.testing.expectApproxEqAbs(433.92, heard.tuned, 1e-9);
    try std.testing.expectEqualStrings("A1", heard.target().?.id.text());
    try std.testing.expect(heard.open);
    try std.testing.expectEqual(0, heard.drift());
    // The gain control holds a strong signal at 70.
    try std.testing.expectApproxEqAbs(70, std.mem.max(f64, heard.spectrum[27..38]), 1e-9);
    try std.testing.expectEqual(73, heard.rssi);
}

test "a gain of nothing moves the level, and shuts the squelch" {
    var state: State = .{};
    state.gain = 0;
    const heard: Reception = .of(&state);
    try std.testing.expect(heard.rssi < 42);
    try std.testing.expect(!heard.open);
    try std.testing.expectEqual(0.5, heard.errorRate(.FM));
    state.gate = false;
    try std.testing.expect(Reception.of(&state).open);
}

test "the notch holds down the strongest signal outside the passband" {
    var state: State = .{};
    const strong = std.mem.findMax(f64, Reception.of(&state).spectrum[38..]) + 38;
    const before = Reception.of(&state).spectrum[strong];
    state.notch = true;
    try std.testing.expect(Reception.of(&state).spectrum[strong] < before / 2);
}

test "time brings bursts and packets of the right mode" {
    var state: State = .{};
    state.advance(1.0 / 15.0);
    try std.testing.expectEqualStrings("OPEN 73 DB", state.entries.items()[2].text.text());
    try std.testing.expectEqualStrings("A1 FM 433.920", state.entries.items()[3].text.text());
    try std.testing.expectEqual(1, state.decoded);
    try std.testing.expectEqual(2, state.last_capture.len);
    state.mode = .AM;
    state.advance(2);
    try std.testing.expectEqualStrings("A1 IS FM", state.entries.last().?.text.text());
    try std.testing.expectEqual(1, state.lanes.get(.ERR).len);
    // Events leave the lanes after their span.
    for (0..400) |_| state.advance(0.1);
    for (state.lanes.get(.ERR).items()) |event| try std.testing.expect(event.time > state.t - span - 5);
}

test "commands tune, filter, change the mode and lock" {
    var state: State = .{};
    const Case = struct {
        fn say(receiver: *State, text: []const u8, reply: []const u8) !void {
            receiver.command = @splat(0);
            @memcpy(receiver.command[0..text.len], text);
            receiver.run();
            try std.testing.expectEqualStrings(reply, receiver.reply.text());
            try std.testing.expectEqual(0, receiver.command[0]);
        }
    };
    try Case.say(&state, " 435.05 ", "OK 435.05");
    try std.testing.expectApproxEqAbs(435.05, Reception.of(&state).tuned, 1e-9);
    try Case.say(&state, "bw 200", "OK BW 200");
    try std.testing.expectEqual(Interval{ .start = 27, .end = 37 }, state.passband);
    try Case.say(&state, "BW9999", "OK BW9999");
    try std.testing.expectEqual(Interval{ .start = 17, .end = 47 }, state.passband);
    try Case.say(&state, "ssb", "OK SSB");
    try std.testing.expectEqual(.SSB, state.mode);
    try Case.say(&state, "500", "ERR 500");
    try std.testing.expect(state.failed());
    try Case.say(&state, "lock", "OK LOCK");
    try Case.say(&state, "433.92", "ERR 433.92");
    try Case.say(&state, "unlock", "OK UNLOCK");
    try std.testing.expect(!state.lock);
}

test "pads hold the capture, inject and replay" {
    var state: State = .{};
    state.hit(.capture);
    try std.testing.expect(!state.capturing);
    try std.testing.expectEqual(73, state.baseline);
    try std.testing.expectEqual(0, state.last_capture.len);
    state.hit(.capture);
    state.hit(.decode);
    try std.testing.expectEqualStrings("A1 DECODED", state.entries.last().?.text.text());
    for (0..5) |_| state.hit(.inject);
    try std.testing.expectEqual(3, state.injected.len);
    try std.testing.expectEqualStrings("X11", state.injected.last().?.id.text());
    const seen = state.entries.last().?.id;
    state.hit(.replay);
    try std.testing.expectEqual(seen + 5, state.entries.last().?.id);
    state.advance(5);
    try std.testing.expectEqual(0, state.injected.len);
}

test "error rates read as in the original" {
    try std.testing.expectEqualStrings("0.50", printRate(0.5).text());
    try std.testing.expectEqualStrings("8E-2", printRate(0.08).text());
    try std.testing.expectEqualStrings("3E-7", printRate(std.math.pow(f64, 10, -59.0 / 9.0)).text());
    try std.testing.expectEqualStrings("1E-3", printRate(0.00096).text());
}
