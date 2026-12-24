//! The sound of the synth, as the Web Audio graph that it stands in for:
//!
//!     oscillator -> envelope -+
//!     oscillator -> envelope -+-> lowpass -> volume -> compressor -> scope -> out
//!
//! `render` fills a buffer and knows nothing about devices, threads or clocks. It does not allocate,
//! so an audio callback may call it.
const std = @import("std");
const Envelope = @import("totemui").signals.envelope.Shape;

/// A MIDI number, where 69 is the A of 440 Hz.
pub const Note = u7;
pub const Wave = enum { sine, triangle, sawtooth, square };

pub const Patch = struct {
    wave: Wave = .sawtooth,
    /// Hertz.
    cutoff: f64 = 2400,
    /// From 0 to 100, for a peak of up to 20 dB at the cutoff.
    resonance: f64 = 30,
    /// From 0 to 100. The loudness is its square.
    volume: f64 = 60,
    envelope: Envelope = .{ .attack = 0.01, .decay = 0.3, .sustain = 0.4, .release = 0.4 },
};

pub const steps = 16;
/// The notes of the sequence, from the top row down.
pub const rows = [_]Note{ 72, 67, 63, 60 };
pub const Pattern = [rows.len][steps]bool;

/// What to play. Hand the engine a new one whenever you like.
pub const Score = struct {
    patch: Patch = .{},
    pattern: Pattern = @splat(@splat(false)),
    /// Beats per minute, of four steps each.
    tempo: f64 = 112,
    playing: bool = false,
};

/// Who holds a note. Each one holds a single voice, so two of them can play the same note.
pub const Owner = union(enum) { piano: Note, typed: Note };

pub const Engine = struct {
    /// Samples per second.
    rate: f32,
    score: Score = .{},
    sequence: ?Sequence = null,
    /// The step that sounded last.
    step: usize = 0,
    voices: [48]Voice = @splat(.{}),
    filter: Lowpass = .{},
    volume: f32 = 0,
    compressor: Compressor = .{},
    scope: Scope = .{},
    /// Samples until the engine rests, once no voice is left.
    tail: u32 = 0,

    const Sequence = struct {
        /// Samples until the next step.
        wait: f64,
        next: usize = 0,
    };

    /// Samples between changes of the filter: less than a millisecond.
    const block = 32;
    /// Seconds in which most of a change of the volume or the filter is done.
    const glide = 0.01;
    /// Seconds before the first step.
    const lead = 0.05;
    const sequence_velocity = 0.7;
    /// How much of its step a note is held.
    const sequence_gate = 0.8;

    pub fn init(rate: f32, score: Score) Engine {
        return .{
            .rate = rate,
            .score = score,
            .volume = loudness(score.patch.volume),
            .filter = .{ .cutoff = @floatCast(score.patch.cutoff), .resonance = decibels(score.patch.resonance) },
        };
    }

    pub fn update(engine: *Engine, score: Score) void {
        if (score.playing and engine.sequence == null) {
            engine.sequence = .{ .wait = lead * engine.rate };
            engine.step = 0;
        }
        if (!score.playing) engine.sequence = null;
        engine.score = score;
    }

    pub fn press(engine: *Engine, owner: Owner, note: Note, velocity: f64) void {
        if (engine.held(owner) != null) return;
        const voice = engine.start(note, velocity);
        voice.owner = owner;
    }

    pub fn lift(engine: *Engine, owner: Owner) void {
        const voice = engine.held(owner) orelse return;
        voice.release(engine.rate);
    }

    /// Whether there is something to hear or to show.
    pub fn active(engine: *const Engine) bool {
        return engine.sequence != null or engine.tail > 0;
    }

    /// Seconds until the next step of a playing sequence.
    pub fn untilStep(engine: *const Engine) ?f64 {
        const sequence = engine.sequence orelse return null;
        return sequence.wait / engine.rate;
    }

    /// Fill a buffer with the next samples, from -1 to 1.
    pub fn render(engine: *Engine, buffer: []f32) void {
        var rest = buffer;
        while (rest.len > 0) {
            var count = @min(rest.len, block);
            if (engine.sequence) |*sequence| {
                if (sequence.wait < 1) {
                    engine.strike(sequence.next);
                    sequence.wait += engine.stepLength();
                    sequence.next = (sequence.next + 1) % steps;
                }
                // Stop at the next step, so that it starts on its own sample.
                count = @min(count, @as(usize, @intFromFloat(sequence.wait)));
                sequence.wait -= @floatFromInt(count);
            }
            engine.mix(rest[0..count]);
            rest = rest[count..];
        }
    }

    /// Samples in a step.
    fn stepLength(engine: *const Engine) f64 {
        return 60 / engine.score.tempo / 4 * engine.rate;
    }

    fn strike(engine: *Engine, step: usize) void {
        engine.step = step;
        for (engine.score.pattern, rows) |row, note| {
            if (!row[step]) continue;
            engine.start(note, sequence_velocity).gate = @intFromFloat(engine.stepLength() * sequence_gate);
        }
    }

    fn start(engine: *Engine, note: Note, velocity: f64) *Voice {
        // Without a free voice, the quietest one gives way.
        var chosen = &engine.voices[0];
        for (&engine.voices) |*voice| {
            if (voice.stage == .idle) {
                chosen = voice;
                break;
            }
            if (voice.level < chosen.level) chosen = voice;
        }
        chosen.* = .start(engine.rate, engine.score.patch, note, velocity);
        engine.stir();
        return chosen;
    }

    fn held(engine: *Engine, owner: Owner) ?*Voice {
        for (&engine.voices) |*voice| {
            if (voice.owner) |other| if (std.meta.eql(owner, other)) return voice;
        }
        return null;
    }

    /// Keep going for a while, until the filter and the scope are quiet too.
    fn stir(engine: *Engine) void {
        engine.tail = @intFromFloat(engine.rate / 4);
    }

    fn mix(engine: *Engine, buffer: []f32) void {
        @memset(buffer, 0);
        for (&engine.voices) |*voice| {
            if (voice.stage == .idle) continue;
            voice.add(buffer, engine.rate);
            engine.stir();
        }
        const patch = engine.score.patch;
        if (engine.tail == 0) {
            engine.filter = .{ .cutoff = @floatCast(patch.cutoff), .resonance = decibels(patch.resonance) };
            engine.volume = loudness(patch.volume);
            return;
        }
        const blocks = approach(glide, engine.rate / @as(f32, @floatFromInt(buffer.len)));
        engine.filter.cutoff += (@as(f32, @floatCast(patch.cutoff)) - engine.filter.cutoff) * blocks;
        engine.filter.resonance += (decibels(patch.resonance) - engine.filter.resonance) * blocks;
        engine.filter.tune(engine.rate);
        const samples = approach(glide, engine.rate);
        const volume = loudness(patch.volume);
        for (buffer) |*sample| {
            engine.volume += (volume - engine.volume) * samples;
            const loud = engine.filter.next(sample.*) * engine.volume;
            const even = engine.compressor.next(loud, engine.rate);
            engine.scope.write(even);
            sample.* = std.math.clamp(even, -1, 1);
        }
        engine.tail -|= @intCast(buffer.len);
        if (engine.tail == 0) {
            engine.compressor = .{};
            engine.scope = .{};
        }
    }

    fn loudness(volume: f64) f32 {
        const part = volume / 100;
        return @floatCast(part * part * 2);
    }

    fn decibels(resonance: f64) f32 {
        return @floatCast(resonance / 5);
    }
};

/// The part of the way to a target that one sample covers, for an exponential approach. This is
/// `setTargetAtTime` in Web Audio.
fn approach(seconds: f32, rate: f32) f32 {
    return 1 - @exp(-1 / (seconds * rate));
}

/// An oscillator and its envelope.
const Voice = struct {
    owner: ?Owner = null,
    stage: enum { idle, attack, decay, release } = .idle,
    wave: Wave = .sine,
    /// Where the wave is, from 0 to 1, and how far it goes with each sample.
    phase: f32 = 0,
    pitch: f32 = 0,
    envelope: Envelope = .{ .attack = 0, .decay = 0, .sustain = 0, .release = 0 },
    peak: f32 = 0,
    level: f32 = 0,
    /// Samples left in the attack or the release.
    left: u32 = 0,
    /// Samples until a note of the sequence lets go by itself.
    gate: ?u32 = null,

    /// Room for a few notes at once.
    const headroom = 0.6;

    fn start(rate: f32, patch: Patch, note: Note, velocity: f64) Voice {
        return .{
            .stage = .attack,
            .wave = patch.wave,
            .pitch = 440 * std.math.exp2((@as(f32, @floatFromInt(note)) - 69) / 12) / rate,
            .envelope = patch.envelope,
            .peak = @floatCast(velocity * headroom),
            // A shorter attack would click.
            .left = samplesIn(@max(0.002, patch.envelope.attack), rate),
        };
    }

    fn release(voice: *Voice, rate: f32) void {
        voice.owner = null;
        voice.gate = null;
        voice.stage = .release;
        voice.left = samplesIn(voice.envelope.release * 1.5 + 0.05, rate);
    }

    fn samplesIn(seconds: f64, rate: f32) u32 {
        return @intFromFloat(@max(1, @round(seconds * rate)));
    }

    fn add(voice: *Voice, buffer: []f32, rate: f32) void {
        const envelope = voice.envelope;
        const sustain = voice.peak * @as(f32, @floatCast(envelope.sustain));
        const decay = approach(@floatCast(@max(0.001, envelope.decay / 3)), rate);
        const release_ = approach(@floatCast(@max(0.003, envelope.release / 4)), rate);
        for (buffer) |*sample| {
            if (voice.gate) |*gate| {
                if (gate.* == 0) voice.release(rate) else gate.* -= 1;
            }
            switch (voice.stage) {
                .idle => return,
                .attack => {
                    voice.level += (voice.peak - voice.level) / @as(f32, @floatFromInt(voice.left));
                    voice.left -= 1;
                    if (voice.left == 0) voice.stage = .decay;
                },
                .decay => voice.level += (sustain - voice.level) * decay,
                .release => {
                    voice.level -= voice.level * release_;
                    voice.left -= 1;
                    if (voice.left == 0) voice.* = .{};
                },
            }
            sample.* += oscillate(voice.wave, voice.phase, voice.pitch) * voice.level;
            voice.phase = fraction(voice.phase + voice.pitch);
        }
    }
};

/// One sample of a wave that starts at zero and rises, like those of Web Audio.
fn oscillate(wave: Wave, phase: f32, pitch: f32) f32 {
    // Web Audio scales waves with a jump down, to leave room for the ripple next to it.
    const ripple = 1.0 / 1.179;
    return switch (wave) {
        .sine => @sin(phase * std.math.tau),
        // Its overtones fade so fast that the ones that fold back are not heard.
        .triangle => if (phase < 0.25) 4 * phase else if (phase < 0.75) 2 - 4 * phase else 4 * phase - 4,
        .sawtooth => saw: {
            const ramp = fraction(phase + 0.5);
            break :saw (2 * ramp - 1 - smooth(ramp, pitch)) * ripple;
        },
        .square => square: {
            const level: f32 = if (phase < 0.5) 1 else -1;
            break :square (level + smooth(phase, pitch) - smooth(fraction(phase + 0.5), pitch)) * ripple;
        },
    };
}

/// Rounds a jump from -1 to 1 at phase zero over two samples, against harsh aliasing. This is known
/// as polyBLEP.
fn smooth(phase: f32, pitch: f32) f32 {
    if (phase < pitch) {
        const t = phase / pitch;
        return 2 * t - t * t - 1;
    }
    if (phase > 1 - pitch) {
        const t = (phase - 1) / pitch;
        return t * t + 2 * t + 1;
    }
    return 0;
}

fn fraction(value: f32) f32 {
    return value - @floor(value);
}

/// The second order lowpass of Web Audio, whose resonance is in decibels.
const Lowpass = struct {
    cutoff: f32 = 350,
    resonance: f32 = 0,
    b0: f32 = 1,
    b1: f32 = 0,
    b2: f32 = 0,
    a1: f32 = 0,
    a2: f32 = 0,
    z1: f32 = 0,
    z2: f32 = 0,

    fn tune(filter: *Lowpass, rate: f32) void {
        const angle = std.math.tau * @min(filter.cutoff / rate, 0.49);
        const alpha = @sin(angle) / (2 * std.math.pow(f32, 10, filter.resonance / 20));
        const cosine = @cos(angle);
        const scale = 1 / (1 + alpha);
        filter.b1 = (1 - cosine) * scale;
        filter.b0 = filter.b1 / 2;
        filter.b2 = filter.b0;
        filter.a1 = -2 * cosine * scale;
        filter.a2 = (1 - alpha) * scale;
    }

    fn next(filter: *Lowpass, x: f32) f32 {
        const y = filter.b0 * x + filter.z1;
        filter.z1 = filter.b1 * x - filter.a1 * y + filter.z2;
        filter.z2 = filter.b2 * x - filter.a2 * y;
        return y;
    }
};

/// Turns down what is loud, so that chords do not clip. It has the threshold, knee, ratio and times
/// that Web Audio starts with, and the gain that makes up for them.
const Compressor = struct {
    /// Decibels that it takes away now.
    cut: f32 = 0,

    const threshold = -24;
    const knee = 30;
    const ratio = 12;
    const attack = 0.003;
    const release = 0.25;
    const makeup = excess(0) * 0.6;

    /// How many decibels of a level are too many.
    fn excess(level: f32) f32 {
        const over = level - threshold;
        const slope = 1 - 1.0 / @as(f32, ratio);
        if (over <= 0) return 0;
        if (over < knee) return slope * over * over / (2 * knee);
        return slope * (over - knee / 2);
    }

    fn next(compressor: *Compressor, x: f32, rate: f32) f32 {
        const wanted = excess(20 * std.math.log10(@max(@abs(x), 1e-6)));
        const seconds: f32 = if (wanted > compressor.cut) attack else release;
        compressor.cut += (wanted - compressor.cut) * approach(seconds, rate);
        return x * std.math.pow(f32, 10, (makeup - compressor.cut) / 20);
    }
};

/// The latest samples, for a picture of the wave.
pub const Scope = struct {
    samples: [length]f32 = @splat(0),
    next: usize = 0,

    pub const length = 1024;
    pub const View = [length]f32;

    fn write(scope: *Scope, sample: f32) void {
        scope.samples[scope.next] = sample;
        scope.next = (scope.next + 1) % length;
    }

    /// Oldest first.
    pub fn read(scope: *const Scope) View {
        var view: View = undefined;
        const old = scope.samples[scope.next..];
        @memcpy(view[0..old.len], old);
        @memcpy(view[old.len..], scope.samples[0..scope.next]);
        return view;
    }

    /// Half of a view, from where the wave rises through zero, so that it holds still.
    pub fn steady(view: *const View) *const [length / 2]f32 {
        for (0..length / 2) |i| {
            if (view[i] <= 0 and view[i + 1] > 0) return view[i..][0 .. length / 2];
        }
        return view[0 .. length / 2];
    }

    pub fn peak(view: *const View) f32 {
        var most: f32 = 0;
        for (view) |sample| most = @max(most, @abs(sample));
        return most;
    }
};

const testing = std.testing;
const test_rate = 48_000;

/// The loudest sample of a stretch of time.
fn listen(engine: *Engine, seconds: f32) f32 {
    var left: usize = @intFromFloat(@round(seconds * engine.rate));
    var most: f32 = 0;
    var buffer: [480]f32 = undefined;
    while (left > 0) {
        const part = buffer[0..@min(left, buffer.len)];
        engine.render(part);
        for (part) |sample| most = @max(most, @abs(sample));
        left -= part.len;
    }
    return most;
}

test "every wave starts at zero, rises, and stays within bounds" {
    for (std.enums.values(Wave)) |wave| {
        const pitch: f32 = 261.63 / 48_000.0;
        if (wave != .square) try testing.expectApproxEqAbs(0, oscillate(wave, 0, pitch), 1e-6);
        try testing.expect(oscillate(wave, 0.1, pitch) > 0);
        try testing.expect(oscillate(wave, 0.9, pitch) < 0);
        var phase: f32 = 0;
        var sum: f32 = 0;
        for (0..1000) |_| {
            const sample = oscillate(wave, phase, 0.001);
            try testing.expect(@abs(sample) <= 1.0001);
            sum += sample;
            phase = fraction(phase + 0.001);
        }
        // No offset.
        try testing.expectApproxEqAbs(0, sum / 1000, 0.01);
    }
}

test "a voice has the pitch of its note" {
    var voice: Voice = .start(test_rate, .{ .wave = .sine, .envelope = .{ .attack = 0, .decay = 0, .sustain = 1, .release = 1 } }, 69, 1);
    var buffer: [test_rate]f32 = @splat(0);
    voice.add(&buffer, test_rate);
    var rises: usize = 0;
    for (buffer[0 .. buffer.len - 1], buffer[1..]) |a, b| rises += @intFromBool(a <= 0 and b > 0);
    try testing.expectApproxEqAbs(440, @as(f32, @floatFromInt(rises)), 1);
}

test "the envelope ramps up, falls to its sustain and lets go" {
    const envelope: Envelope = .{ .attack = 0.1, .decay = 0.3, .sustain = 0.5, .release = 0.2 };
    var voice: Voice = .start(test_rate, .{ .envelope = envelope }, 60, 1);
    var buffer: [test_rate / 100]f32 = undefined;
    const tenths = struct {
        fn wait(v: *Voice, b: []f32, count: usize) void {
            for (0..count) |_| v.add(b, test_rate);
        }
    };
    tenths.wait(&voice, &buffer, 5);
    try testing.expectApproxEqAbs(0.3, voice.level, 1e-3);
    tenths.wait(&voice, &buffer, 5);
    try testing.expectApproxEqAbs(0.6, voice.level, 1e-3);
    // One time constant of the decay covers 63% of the way.
    tenths.wait(&voice, &buffer, 10);
    try testing.expectApproxEqAbs(0.3 + 0.3 * @exp(-1.0), voice.level, 1e-3);
    tenths.wait(&voice, &buffer, 100);
    try testing.expectApproxEqAbs(0.3, voice.level, 1e-3);
    voice.release(test_rate);
    tenths.wait(&voice, &buffer, 5);
    try testing.expectApproxEqAbs(0.3 * @exp(-1.0), voice.level, 1e-3);
    try testing.expectEqual(.release, voice.stage);
    // It ends after one and a half times its release, and a bit.
    tenths.wait(&voice, &buffer, 30);
    try testing.expectEqual(.idle, voice.stage);
}

test "the filter passes what is low, peaks at the cutoff and stops what is high" {
    const Response = struct {
        /// How loud a sine comes out, in decibels.
        fn at(frequency: f32) f32 {
            var filter: Lowpass = .{ .cutoff = 1000, .resonance = 12 };
            filter.tune(test_rate);
            var most: f32 = 0;
            for (0..test_rate / 2) |i| {
                const time = @as(f32, @floatFromInt(i)) / test_rate;
                const y = filter.next(@sin(fraction(frequency * time) * std.math.tau));
                if (i > test_rate / 4) most = @max(most, @abs(y));
            }
            return 20 * std.math.log10(most);
        }
    };
    try testing.expectApproxEqAbs(0, Response.at(50), 0.2);
    try testing.expectApproxEqAbs(12, Response.at(1000), 0.2);
    try testing.expect(Response.at(8000) < -34);
}

test "the compressor lifts quiet sound and holds back loud sound" {
    try testing.expectEqual(0, Compressor.excess(-30));
    try testing.expectApproxEqAbs(8.8, Compressor.excess(0), 0.01);
    // Above the knee twelve decibels in are one out.
    try testing.expectApproxEqAbs(11, Compressor.excess(18) - Compressor.excess(6), 0.01);
    var quiet: Compressor = .{};
    try testing.expectApproxEqAbs(0.0184, quiet.next(0.01, test_rate), 1e-3);
    var loud: Compressor = .{};
    for (0..test_rate) |_| _ = loud.next(4, test_rate);
    try testing.expect(loud.next(4, test_rate) < 1.7);
}

test "a note sounds while it is held, and the engine rests after it" {
    var engine: Engine = .init(test_rate, .{});
    try testing.expectEqual(0, listen(&engine, 0.1));
    try testing.expect(!engine.active());
    engine.press(.{ .typed = 60 }, 60, 0.8);
    engine.press(.{ .typed = 60 }, 60, 0.8);
    try testing.expect(listen(&engine, 0.1) > 0.1);
    _ = listen(&engine, 2);
    try testing.expect(engine.active());
    engine.lift(.{ .typed = 60 });
    _ = listen(&engine, 1);
    try testing.expect(listen(&engine, 0.01) < 1e-4);
    try testing.expect(!engine.active());
}

test "two owners of a note have a voice each" {
    var engine: Engine = .init(test_rate, .{});
    engine.press(.{ .typed = 60 }, 60, 0.8);
    engine.press(.{ .piano = 60 }, 60, 0.8);
    engine.lift(.{ .typed = 60 });
    _ = listen(&engine, 2);
    try testing.expect(engine.active());
    engine.lift(.{ .piano = 60 });
    _ = listen(&engine, 2);
    try testing.expect(!engine.active());
}

test "the sequence plays sixteen steps to the bar, each on time" {
    var score: Score = .{ .tempo = 120, .playing = true };
    score.pattern[0][1] = true;
    var engine: Engine = .init(test_rate, score);
    engine.update(score);
    // The first step comes after 50 ms, and the next ones every 125.
    try testing.expectEqual(0, listen(&engine, 0.17));
    try testing.expectEqual(0, engine.step);
    try testing.expectApproxEqAbs(0.005, engine.untilStep().?, 1e-4);
    try testing.expect(listen(&engine, 0.05) > 0.01);
    try testing.expectEqual(1, engine.step);
    _ = listen(&engine, 0.125 * 15);
    try testing.expectEqual(0, engine.step);
    score.playing = false;
    engine.update(score);
    try testing.expectEqual(null, engine.untilStep());
    _ = listen(&engine, 1);
    try testing.expect(!engine.active());
}

test "more notes than voices, at full volume, stay within bounds" {
    var engine: Engine = .init(test_rate, .{ .patch = .{ .volume = 100, .resonance = 100, .wave = .square } });
    for (0..128) |note| engine.press(.{ .piano = @intCast(note) }, @intCast(note), 1);
    try testing.expect(listen(&engine, 0.5) <= 1);
}

test "the view of the scope starts where the wave rises" {
    var scope: Scope = .{};
    for (0..Scope.length + 300) |i| scope.write(@sin(@as(f32, @floatFromInt(i)) / 100 * std.math.tau - 1));
    const view = scope.read();
    const steady = Scope.steady(&view);
    try testing.expect(steady[0] <= 0 and steady[1] > 0);
    try testing.expectApproxEqAbs(1, Scope.peak(&view), 1e-3);
    // Silence has no such place.
    try testing.expectEqual(0, Scope.steady(&@splat(0))[0]);
}
