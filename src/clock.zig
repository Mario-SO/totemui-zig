//! One steady beat for everything that moves.
//!
//! Displays read better at a low, constant rate than at whatever rate the window repaints. Share
//! one clock per instrument, and ask it each frame how much time to draw:
//!
//!     var clock: totemui.Clock = .init(.fps15);
//!
//!     // In the frame function, only while the display moves:
//!     const ms = clock.tick(.motion);
//!     if (ms > 0) angle = @mod(angle + ms * 0.06, 360);
//!
//! `tick` is also what keeps the window awake. When nothing asks, nothing repaints.
const std = @import("std");
const dvui = @import("dvui");

pub const Fps = enum(u8) {
    fps8 = 8,
    fps12 = 12,
    fps15 = 15,
    fps24 = 24,
    fps30 = 30,
    fps60 = 60,

    /// Every rate, from slow to fast, for a menu.
    pub const choices = std.enums.values(Fps);

    pub fn rate(fps: Fps) f64 {
        return @floatFromInt(@backingInt(fps));
    }
};

/// Animations run at the clock's rate. Changing numbers run at 4 Hz, which is as fast as anyone
/// can read them.
pub const Channel = enum { motion, readout };

pub const Clock = struct {
    /// Change it at any time. The fraction of a step already waited for is kept.
    fps: Fps,
    beats: std.EnumArray(Channel, Beat) = .initFill(.{}),

    const readout_rate = 4;

    pub fn init(fps: Fps) Clock {
        return .{ .fps = fps };
    }

    /// Milliseconds to advance in this frame: zero, or whole steps of the channel's rate. Every
    /// caller in a frame gets the same answer. A channel that nobody asked for in the previous
    /// frame starts over, so a display that comes back does not jump.
    pub fn tick(clock: *Clock, channel: Channel) f64 {
        const id = clock.idFor(channel);
        const awake = dvui.dataGet(null, id, "_awake", bool) != null;
        dvui.dataSet(null, id, "_awake", true);
        const beat = clock.beats.getPtr(channel);
        const delta = beat.advance(dvui.frameTimeNS(), clock.rate(channel), awake);
        dvui.timer(id, @intFromFloat(@max(1, @ceil(beat.remaining(clock.rate(channel)) * std.time.us_per_ms))));
        return delta;
    }

    fn rate(clock: *const Clock, channel: Channel) f64 {
        return switch (channel) {
            .motion => clock.fps.rate(),
            .readout => readout_rate,
        };
    }

    fn idFor(clock: *const Clock, channel: Channel) dvui.Id {
        const address = @intFromPtr(clock);
        const seed: dvui.Id = @fromBackingInt(@intCast(address));
        return seed.update(@tagName(channel));
    }
};

/// The arithmetic of one channel, without a window.
const Beat = struct {
    last_ns: i128 = 0,
    elapsed: f64 = 0,
    delta: f64 = 0,

    /// Missed steps come back as one longer step, so slow frames never slow the motion down.
    fn advance(beat: *Beat, now_ns: i128, rate: f64, awake: bool) f64 {
        if (!awake) {
            beat.* = .{ .last_ns = now_ns };
            return 0;
        }
        if (now_ns == beat.last_ns) return beat.delta;
        const ns: f64 = @floatFromInt(@max(0, now_ns - beat.last_ns));
        beat.last_ns = @max(beat.last_ns, now_ns);
        beat.elapsed += ns / std.time.ns_per_ms;
        beat.delta = @floor(beat.elapsed * rate / 1000 + 1e-9) * 1000 / rate;
        beat.elapsed -= beat.delta;
        return beat.delta;
    }

    fn remaining(beat: *const Beat, rate: f64) f64 {
        return @max(0, 1000 / rate - beat.elapsed);
    }
};

const ms = std.time.ns_per_ms;

test "steps are whole and keep their remainder" {
    var beat: Beat = .{};
    try std.testing.expectEqual(0, beat.advance(5 * ms, 10, false));
    try std.testing.expectEqual(0, beat.advance(65 * ms, 10, true));
    try std.testing.expectEqual(100, beat.advance(125 * ms, 10, true));
    try std.testing.expectApproxEqAbs(20, beat.elapsed, 1e-9);
    try std.testing.expectApproxEqAbs(80, beat.remaining(10), 1e-9);
}

test "missed steps arrive together" {
    var beat: Beat = .{};
    _ = beat.advance(0, 10, false);
    try std.testing.expectEqual(300, beat.advance(350 * ms, 10, true));
}

test "every caller in a frame sees the same step" {
    var beat: Beat = .{};
    _ = beat.advance(0, 10, false);
    try std.testing.expectEqual(100, beat.advance(100 * ms, 10, true));
    try std.testing.expectEqual(100, beat.advance(100 * ms, 10, true));
}

test "a channel that rested starts over" {
    var beat: Beat = .{};
    _ = beat.advance(0, 10, false);
    _ = beat.advance(90 * ms, 10, true);
    try std.testing.expectEqual(0, beat.advance(5000 * ms, 10, false));
    try std.testing.expectEqual(0, beat.advance(5050 * ms, 10, true));
}
