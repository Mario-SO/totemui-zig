//! The simulation behind the sequencer console: a pattern of steps, the voices it strikes, and
//! the wave that comes out of the filter.
const std = @import("std");
const totemui = @import("totemui");
const motion = @import("motion.zig");

const Command = totemui.signals.transport.Command;
const Playback = totemui.signals.transport.Playback;
const Point = totemui.Point;
const noise = motion.noise;
const round = motion.round;

pub const steps = 16;
pub const voices = 5;
const Pattern = [voices][steps]bool;

/// The voice that the arpeggio plays.
const lead = 4;

pub const State = struct {
    pattern: Pattern = parse(.{
        "1000100010001010",
        "0000100000001000",
        "1010101110101011",
        "1001001000100100",
        "0000001000010010",
    }),
    playback: Playback = .playing,
    /// Seconds into the pattern.
    position: f64 = 0,
    bpm: f64 = 124,
    swing: f64 = 12,
    octave: f64 = 0,
    cutoff: f64 = 62,
    resonance: f64 = 34,
    drive: f64 = 28,
    lfo: f64 = 40,
    decay: f64 = 45,
    levels: [voices]f64 = .{ 82, 64, 48, 76, 58 },
    sync: bool = true,
    bypass: bool = false,
    arp: bool = false,
    rec: bool = false,
    /// How loud each voice still is, from 0 to 1.
    envelopes: [voices]f64 = @splat(0),
    /// The step that struck last.
    last: ?usize = null,
    phase: f64 = 0,

    pub fn timing(state: *const State) Timing {
        return .of(state.position, state.bpm);
    }

    pub fn advance(state: *State, dt: f64) void {
        state.phase += dt;
        state.position = @mod(state.position + dt, state.timing().duration);
        const now = state.timing();
        const step = now.step;
        // Swing holds back every second step.
        const late = now.progress - @as(f64, @floatFromInt(step)) - state.swing / 200;
        if (step != state.last and (step % 2 == 0 or late > 0)) {
            state.last = step;
            if (state.arp and step % 2 == 0) {
                state.pattern[lead][(step + 3) % steps] = noise(@floatFromInt(step), state.phase) > 0.45;
            }
            for (&state.envelopes, state.pattern) |*envelope, row| if (row[step]) {
                envelope.* = 1;
            };
        }
        const fall = std.math.pow(f64, 0.02, dt / (0.05 + state.decay / 160));
        for (&state.envelopes) |*envelope| envelope.* *= fall;
    }

    pub fn command(state: *State, action: Command) void {
        switch (action) {
            .play => state.playback = .playing,
            .pause => state.playback = .paused,
            .stop => {
                state.playback = .stopped;
                state.position = 0;
                state.last = null;
            },
            .back => state.skip(-4),
            .forward => state.skip(4),
        }
    }

    fn skip(state: *State, count: f64) void {
        const now = state.timing();
        state.position = std.math.clamp(state.position + count * now.step_length, 0, now.duration - 0.001);
    }

    /// Strike a voice. While recording it also flips the step under the playhead.
    pub fn hit(state: *State, voice: usize) void {
        state.envelopes[voice] = 1;
        if (!state.rec) return;
        const now = state.timing();
        const nearest: usize = @trunc(round(now.progress));
        const cell = &state.pattern[voice][if (state.sync) now.step else nearest % steps];
        cell.* = !cell.*;
    }

    /// The level of each voice, from 0 to 100.
    pub fn channels(state: *const State) [voices]f64 {
        var out: [voices]f64 = undefined;
        for (&out, state.envelopes, state.levels) |*channel, envelope, level| channel.* = round(envelope * level);
        return out;
    }

    /// The left and right outputs.
    pub fn mix(state: *const State) [2]f64 {
        const sends = [2][voices]f64{ .{ 0.8, 0.6, 0.3, 0.7, 0.4 }, .{ 0.8, 0.5, 0.6, 0.5, 0.7 } };
        const levels = state.channels();
        var out: [2]f64 = undefined;
        for (&out, sends) |*side, send| {
            var sum: f64 = 0;
            for (levels, send) |level, amount| sum += level * amount;
            side.* = @min(100, round(sum));
        }
        return out;
    }

    /// Where a voice is on its orbit. It turns with the steps, and moves out with its level.
    pub fn orbit(state: *const State, voice: usize) Point {
        const turn = @as(f64, @floatFromInt(state.timing().step)) / steps + @as(f64, @floatFromInt(voice)) / voices;
        const a = turn * std.math.tau;
        const r = 12 + state.channels()[voice] * 0.48;
        return .{ .x = round(@sin(a) * r), .y = round(@cos(a) * r) };
    }

    /// Three periods of a saw, driven and filtered, from 0 to 100.
    pub fn waveform(state: *const State) [64]f64 {
        const depth = 1 + @sin(state.phase * (0.5 + state.lfo / 20)) * state.lfo / 200;
        const ratio = @exp2(state.octave);
        const f = @min(0.95, state.cutoff / 100 * depth);
        const loudness = 0.4 + state.envelopes[3] * 0.6 + state.envelopes[4] * 0.4;
        var out: [64]f64 = undefined;
        var y: f64 = 0;
        var v: f64 = 0;
        for (&out, 0..) |*sample, i| {
            const saw = @mod(@as(f64, @floatFromInt(i)) * ratio * 3 / 64, 1) * 2 - 1;
            if (state.bypass) {
                sample.* = round(50 + saw * 40);
                continue;
            }
            const driven = std.math.tanh(saw * (1 + state.drive / 12));
            v = v * (state.resonance / 105) + (driven - y) * f;
            y += v;
            sample.* = round(std.math.clamp(50 + y * 36 * loudness, 0, 100));
        }
        return out;
    }
};

pub const Timing = struct {
    /// Seconds.
    step_length: f64,
    duration: f64,
    step: usize,
    /// The position in steps, with its fraction.
    progress: f64,

    fn of(position: f64, bpm: f64) Timing {
        const step_length = 15 / bpm;
        const progress = position / step_length;
        const whole: usize = @trunc(progress + 1e-6);
        return .{
            .step_length = step_length,
            .duration = step_length * steps,
            .step = whole % steps,
            .progress = progress,
        };
    }
};

fn parse(comptime text: [voices]*const [steps]u8) Pattern {
    comptime {
        var pattern: Pattern = undefined;
        for (&pattern, text) |*row, line| for (row, line) |*cell, c| {
            cell.* = c == '1';
        };
        return pattern;
    }
}

test "the clock walks the steps and strikes their voices" {
    var state: State = .{};
    state.advance(0.01);
    try std.testing.expectEqual(0, state.last);
    // Kick, hat and bass start the pattern.
    try std.testing.expect(state.envelopes[0] > 0.8 and state.envelopes[2] > 0.8 and state.envelopes[3] > 0.8);
    try std.testing.expectEqual(0, state.envelopes[1]);
    const length = state.timing().step_length;
    for (0..15) |_| state.advance(length);
    try std.testing.expectEqual(15, state.timing().step);
    state.advance(length);
    try std.testing.expectEqual(0, state.timing().step);
}

test "swing holds back every second step" {
    var state: State = .{ .swing = 60 };
    state.advance(state.timing().step_length * 1.2);
    try std.testing.expectEqual(null, state.last);
    state.advance(state.timing().step_length * 0.2);
    try std.testing.expectEqual(1, state.last);
}

test "a pad strikes its voice, and writes a step while recording" {
    var state: State = .{};
    state.hit(1);
    try std.testing.expectEqual(1, state.envelopes[1]);
    try std.testing.expect(!state.pattern[1][0]);
    state.rec = true;
    state.hit(0);
    try std.testing.expect(!state.pattern[0][0]);
    // Without sync the nearest step counts.
    state.sync = false;
    state.position = state.timing().step_length * 0.6;
    state.hit(1);
    try std.testing.expect(state.pattern[1][1]);
}

test "transport commands move by a beat and stay inside the pattern" {
    var state: State = .{};
    state.command(.forward);
    try std.testing.expectEqual(4, state.timing().step);
    for (0..5) |_| state.command(.forward);
    try std.testing.expectEqual(15, state.timing().step);
    state.command(.stop);
    try std.testing.expectEqual(.stopped, state.playback);
    try std.testing.expectEqual(0, state.position);
    state.command(.back);
    try std.testing.expectEqual(0, state.position);
}

test "bypass lets the bare saw through" {
    var state: State = .{};
    try std.testing.expect(state.waveform()[1] != 14);
    state.bypass = true;
    try std.testing.expectEqual(10, state.waveform()[0]);
    try std.testing.expectEqual(14, state.waveform()[1]);
    try std.testing.expectEqual([2]f64{ 0, 0 }, state.mix());
}

test "voices orbit outwards as they sound" {
    var state: State = .{};
    try std.testing.expectEqual(Point{ .x = 0, .y = 12 }, state.orbit(0));
    state.envelopes[0] = 1;
    try std.testing.expectEqual(Point{ .x = 0, .y = 51 }, state.orbit(0));
    try std.testing.expectEqual([2]f64{ 66, 66 }, state.mix());
}
