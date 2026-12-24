//! What the panel knows and how it moves. Nothing here draws.
const std = @import("std");
const totemui = @import("totemui");
const motion = @import("../consoles/motion.zig");
const directions = @import("../directions.zig").items;
const Line = @import("../consoles/bounded.zig").Line;
const Shared = @import("../shared.zig").Shared;
const Spiral = @import("spiral.zig").Spiral;

const Command = totemui.signals.transport.Command;
const Tone = totemui.Tone;

/// The length of the pattern, in seconds and in steps.
pub const steps = 32;
const Steps = std.bit_set.Static(steps);

pub const Trigger = struct {
    key: []const u8,
    action: []const u8,
    label: []const u8,
    face: totemui.Face,
    shape: totemui.readouts.marker.Shape,
};

/// The four triggers, with the track and the mixer channel that each has.
pub const triggers = [_]Trigger{
    .{ .key = "J", .action = "KICK", .label = "KCK", .face = .blue, .shape = .square },
    .{ .key = "I", .action = "SNARE", .label = "SNR", .face = .green, .shape = .diamond },
    .{ .key = "L", .action = "HAT", .label = "HAT", .face = .red, .shape = .tick },
    .{ .key = "K", .action = "CUE", .label = "CUE", .face = .pink, .shape = .cross },
};

const patterns = patterns: {
    var tracks: [triggers.len]Steps = @splat(.empty);
    for ([_]usize{ 0, 4, 8, 12, 14, 16, 20, 24, 28, 30 }) |step| tracks[0].set(step);
    for ([_]usize{ 4, 12, 20, 23, 28 }) |step| tracks[1].set(step);
    for (0..steps / 2) |i| tracks[2].set(2 * i + 1);
    for ([_]usize{ 2, 10, 18, 26, 31 }) |step| tracks[3].set(step);
    break :patterns tracks;
};

pub const Bank = enum { A, B, C };

pub const Knob = enum {
    mix,
    pan,
    rate,

    pub fn title(knob: Knob) []const u8 {
        return switch (knob) {
            .mix => "MIX",
            .pan => "PAN",
            .rate => "RATE",
        };
    }

    pub fn tone(knob: Knob) Tone {
        return switch (knob) {
            .mix => .green,
            .pan => .red,
            .rate => .pink,
        };
    }
};

/// The spectrum reaches from 110 to 142 MHz, in as many bins.
pub const band: totemui.Interval = .{ .start = 110, .end = 142 };
pub const bins = 82;
/// The newest spectrum and the waterfall behind it.
pub const ages = 10;
pub const Spectra = [ages][bins]f64;

/// The longest note, in bytes.
pub const note_limit = 18;

pub const State = struct {
    level: Shared.Level = .{ .output = 92 },
    timeline: Shared.Timeline = .{ .loop = .{ .start = 8, .end = 28 }, .playback = .playing },
    spiral: Spiral = .{},
    tracks: [triggers.len]Steps = patterns,
    mix: std.EnumArray(Bank, [triggers.len]f64) = .init(.{
        .A = .{ 88, 46, 74, 56 },
        .B = .{ 72, 86, 30, 64 },
        .C = .{ 30, 64, 48, 90 },
    }),
    bank: Bank = .A,
    knobs: std.EnumArray(Knob, f64) = .init(.{ .mix = 76, .pan = 35, .rate = 62 }),
    /// Counts the beats of the readouts.
    frame: f64 = 0,
    /// The chosen direction, counted from 1.
    slot: f64 = 3,
    pins: [directions.len]bool = pins: {
        var pins: [directions.len]bool = undefined;
        for (&pins, directions, 0..) |*pin, item, i| pin.* = i == 2 or item.pinned;
        break :pins pins;
    },
    looping: bool = true,
    /// The scope scans.
    scanning: bool = true,
    /// Of the scope's sweep, in degrees.
    angle: f64 = 0,
    message: [note_limit]u8 = @splat(0),
    last: Line(40) = .of("CUE  /  18.00"),
    twice: bool = false,
    /// The panel has been on screen.
    opened: bool = false,

    /// The first look at the panel. It begins to play, unless motion is unwelcome.
    pub fn open(state: *State, still: bool) void {
        if (state.opened) return;
        state.opened = true;
        if (still) state.timeline.playback = .paused;
    }

    pub fn advance(state: *State, ms: f64) void {
        const timeline = &state.timeline;
        const next = timeline.playhead + ms * (state.knobs.get(.rate) + 1) / 32000;
        const start, const end = .{ timeline.loop.start, timeline.loop.end };
        if (state.looping and next < start) {
            timeline.playhead = start;
        } else if (state.looping and next >= end) {
            timeline.playhead = start + @mod(next - end, end - start);
        } else if (next >= steps) {
            state.seek(steps);
        } else timeline.playhead = next;
    }

    pub fn seek(state: *State, position: f64) void {
        state.timeline.playhead = std.math.clamp(position, 0, steps);
        state.timeline.playback = .paused;
    }

    pub fn command(state: *State, action: Command) void {
        const timeline = &state.timeline;
        switch (action) {
            .play => {
                if (timeline.playhead >= steps) timeline.playhead = 0;
                timeline.playback = .playing;
            },
            .stop => {
                timeline.playhead = 0;
                timeline.playback = .stopped;
            },
            .pause => state.seek(timeline.playhead),
            .back => state.seek(timeline.playhead - 1),
            .forward => state.seek(timeline.playhead + 1),
        }
    }

    /// Write or erase the step under the playhead.
    pub fn hit(state: *State, trigger: usize) void {
        const position: usize = @intFromFloat(motion.round(state.timeline.playhead));
        const step = position % steps;
        const track = &state.tracks[trigger];
        track.toggle(step);
        const sign = if (track.isSet(step)) "+" else "−";
        state.last = .print("{s}  {s}  {d:0>2}", .{ triggers[trigger].action, sign, step });
        if (state.timeline.playback != .playing) state.timeline.playhead = @floatFromInt((step + 1) % steps);
    }

    pub fn note(state: *const State) []const u8 {
        return std.mem.trim(u8, std.mem.sliceTo(&state.message, 0), " ");
    }

    pub fn addNote(state: *State) void {
        if (state.note().len == 0) return;
        state.last = .print("{s}", .{state.note()});
        state.message = @splat(0);
    }

    pub fn events(state: *const State) usize {
        var total: usize = 0;
        for (state.tracks) |track| total += track.count();
        return total;
    }

    pub fn peak(state: *const State) f64 {
        return std.mem.max(f64, &state.level.samples);
    }

    /// What the four channels put out.
    pub fn levels(state: *const State) [triggers.len]f64 {
        var list: [triggers.len]f64 = undefined;
        for (&list, state.mix.get(state.bank), 0..) |*level, volume, i| {
            const wobble = 0.8 + 0.2 * @sin(1.8 * @as(f64, @floatFromInt(i)) + state.frame);
            level.* = volume * state.level.output / 100 * wobble * (state.knobs.get(.mix) / 100);
        }
        return list;
    }

    /// Left and right.
    pub fn stereo(state: *const State) [2]f64 {
        var sum: f64 = 0;
        for (state.levels()) |level| sum += level;
        const mean = sum / triggers.len;
        const pan = state.knobs.get(.pan);
        return .{ mean * @sqrt((100 - pan) / 50), mean * @sqrt(pan / 50) };
    }

    /// The samples as they are after the output fader.
    pub fn history(state: *const State) @FieldType(Shared.Level, "samples") {
        var list = state.level.samples;
        for (&list) |*sample| sample.* = motion.round(sample.* * state.level.output / 100);
        return list;
    }

    pub fn tuned(state: *const State) f64 {
        return band.start + state.knobs.get(.pan) * 0.32;
    }

    /// A hump at the pan with a smaller one beside it, for every age.
    pub fn spectra(state: *const State) Spectra {
        var list: Spectra = undefined;
        for (&list, 0..) |*samples, age| for (samples, 0..) |*sample, i| {
            const bin: f64 = @floatFromInt(i);
            const at = state.frame - @as(f64, @floatFromInt(age));
            const d = (bin - state.knobs.get(.pan) * 0.8) / 7;
            const envelope = 0.16 + 0.7 * @exp(-d * d) + 0.3 * @exp(-(d - 4) * (d - 4));
            sample.* = state.level.gain * envelope * (0.82 + 0.28 * @sin(bin * 3.2 + at * 0.6));
        };
        return list;
    }
};

test "the playhead stays in the loop" {
    var state: State = .{};
    state.timeline.playhead = 2;
    state.advance(100);
    try std.testing.expectEqual(8, state.timeline.playhead);
    state.timeline.playhead = 27.9;
    // 63 of rate for a second.
    state.advance(1000);
    try std.testing.expectApproxEqAbs(27.9 + 63.0 / 32.0 - 20, state.timeline.playhead, 1e-9);
}

test "without the loop it stops at the end, and plays again from the start" {
    var state: State = .{ .looping = false };
    state.timeline.playhead = 31.9;
    state.advance(1000);
    try std.testing.expectEqual(steps, state.timeline.playhead);
    try std.testing.expectEqual(.paused, state.timeline.playback);
    state.command(.play);
    try std.testing.expectEqual(0, state.timeline.playhead);
    try std.testing.expectEqual(.playing, state.timeline.playback);
    state.command(.forward);
    try std.testing.expectEqual(1, state.timeline.playhead);
    try std.testing.expectEqual(.paused, state.timeline.playback);
    state.command(.stop);
    state.command(.back);
    try std.testing.expectEqual(0, state.timeline.playhead);
}

test "a hit writes a step and the next one erases it" {
    var state: State = .{};
    try std.testing.expectEqual(36, state.events());
    state.hit(1);
    try std.testing.expectEqualStrings("SNARE  +  24", state.last.text());
    try std.testing.expectEqual(37, state.events());
    // While it plays, the playhead goes on by itself.
    try std.testing.expectEqual(24, state.timeline.playhead);
    state.seek(steps);
    state.hit(0);
    try std.testing.expectEqualStrings("KICK  −  00", state.last.text());
    try std.testing.expectEqual(1, state.timeline.playhead);
}

test "a note needs more than spaces" {
    var state: State = .{};
    @memcpy(state.message[0..2], "  ");
    state.addNote();
    try std.testing.expectEqualStrings("CUE  /  18.00", state.last.text());
    @memcpy(state.message[2..6], "TAKE");
    state.addNote();
    try std.testing.expectEqualStrings("TAKE", state.last.text());
    try std.testing.expectEqual(0, state.message[0]);
}

test "the mix follows the output, and the pan divides it" {
    var state: State = .{};
    const before = state.levels();
    state.level.output = 46;
    try std.testing.expectApproxEqAbs(before[2] / 2, state.levels()[2], 1e-9);
    state.knobs.set(.pan, 50);
    try std.testing.expectApproxEqAbs(state.stereo()[0], state.stereo()[1], 1e-9);
    state.knobs.set(.pan, 0);
    try std.testing.expectEqual(0, state.stereo()[1]);
}

test "the waterfall is the spectrum of earlier beats" {
    var state: State = .{};
    const now = state.spectra();
    state.frame += 1;
    try std.testing.expectEqualSlices(f64, &now[0], &state.spectra()[1]);
}

test "it opens paused when motion is unwelcome, once" {
    var state: State = .{};
    state.open(true);
    try std.testing.expectEqual(.paused, state.timeline.playback);
    state.command(.play);
    state.open(true);
    try std.testing.expectEqual(.playing, state.timeline.playback);
}
