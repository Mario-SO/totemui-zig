//! Plays an `Engine` through SDL3, if that is DVUI's backend and there is a device. Without either,
//! the engine runs at the pace of the frames and nobody hears it, so the screen looks the same.
const std = @import("std");
const dvui = @import("totemui").dvui;
const Engine = @import("engine.zig").Engine;
const Score = @import("engine.zig").Score;

const available = dvui.backend.kind == .sdl3;
const c = if (available) dvui.backend.c else struct {
    const SDL_AudioStream = opaque {};
};

const rate = 48_000;

pub const Speaker = struct {
    gpa: std.mem.Allocator,
    /// Between `lock` and `unlock` it is yours.
    engine: Engine,
    stream: ?*c.SDL_AudioStream = null,
    /// When the engine last ran without a device.
    ran_ns: i128 = 0,

    /// Open the default device. The callback keeps the address, so a speaker does not move.
    pub fn create(gpa: std.mem.Allocator, score: Score) std.mem.Allocator.Error!*Speaker {
        const speaker = try gpa.create(Speaker);
        speaker.* = .{ .gpa = gpa, .engine = .init(rate, score) };
        if (available) speaker.open();
        return speaker;
    }

    /// Stop the sound and close the device.
    pub fn destroy(speaker: *Speaker) void {
        if (available) if (speaker.stream) |stream| {
            // This waits for a callback that is under way.
            c.SDL_DestroyAudioStream(stream);
            c.SDL_QuitSubSystem(c.SDL_INIT_AUDIO);
        };
        speaker.gpa.destroy(speaker);
    }

    fn open(speaker: *Speaker) void {
        if (!c.SDL_InitSubSystem(c.SDL_INIT_AUDIO)) return;
        const spec: c.SDL_AudioSpec = .{ .format = c.SDL_AUDIO_F32, .channels = 1, .freq = rate };
        const stream = c.SDL_OpenAudioDeviceStream(c.SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, &spec, play, speaker) orelse
            return c.SDL_QuitSubSystem(c.SDL_INIT_AUDIO);
        // Streams open paused. One that stays so would never ask for samples.
        if (!c.SDL_ResumeAudioStreamDevice(stream)) {
            c.SDL_DestroyAudioStream(stream);
            return c.SDL_QuitSubSystem(c.SDL_INIT_AUDIO);
        }
        speaker.stream = stream;
    }

    /// Keep the callback away from the engine. It may be waiting for its next samples, so do little
    /// more than copy before `unlock`.
    pub fn lock(speaker: *Speaker) void {
        if (available) if (speaker.stream) |stream| {
            _ = c.SDL_LockAudioStream(stream);
        };
    }

    pub fn unlock(speaker: *Speaker) void {
        if (available) if (speaker.stream) |stream| {
            _ = c.SDL_UnlockAudioStream(stream);
        };
    }

    /// Call this once per frame: it runs the engine if no device does.
    pub fn run(speaker: *Speaker, now_ns: i128) void {
        if (speaker.stream != null) return;
        // After a rest there is nothing to catch up with.
        const elapsed: i128 = if (speaker.ran_ns == 0) 0 else @min(now_ns - speaker.ran_ns, std.time.ns_per_s / 4);
        speaker.ran_ns = now_ns;
        var left: usize = @intCast(@divTrunc(elapsed * rate, std.time.ns_per_s));
        var buffer: [256]f32 = undefined;
        while (left > 0) {
            const part = buffer[0..@min(left, buffer.len)];
            speaker.engine.render(part);
            left -= part.len;
        }
    }

    /// SDL calls this from its own thread, with the stream locked.
    fn play(context: ?*anyopaque, stream: ?*c.SDL_AudioStream, wanted: c_int, _: c_int) callconv(.c) void {
        const speaker: *Speaker = @ptrCast(@alignCast(context.?));
        var left: usize = @as(usize, @intCast(wanted)) / @sizeOf(f32);
        var buffer: [256]f32 = undefined;
        while (left > 0) {
            const part = buffer[0..@min(left, buffer.len)];
            speaker.engine.render(part);
            _ = c.SDL_PutAudioStreamData(stream, part.ptr, @intCast(std.mem.sliceAsBytes(part).len));
            left -= part.len;
        }
    }
};
