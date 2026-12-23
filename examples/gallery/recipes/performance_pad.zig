//! A pad that remembers its last strike.
const std = @import("std");
const totemui = @import("totemui");

pub const State = struct {
    /// Null when the device did not say.
    pressure: ?f64 = 0.7,
    /// Seconds.
    hold: f64 = 0.4,
    repeat: f64 = 4,
    /// Pressure of the strike that is still held.
    pending: ?f64 = null,
};

pub fn draw(src: std.lang.SourceLocation, state: *State) void {
    const result = totemui.triggerPad(src, .{
        .action = "HIT",
        .shortcut = "K",
        .om = .{
            .binding = .{ .with = .{ .input = .key, .keys = &.{"K"}, .face = .green } },
            .pressure = if (state.pressure) |pressure| .{ .value = pressure } else .{ .custom = .plain(drawUnknown) },
            .hold = .{ .value = state.hold },
            .repeat = .{ .value = state.repeat },
        },
    }, .{ .tag = "recipe-pad" });
    if (result.hit) |hit| state.pending = hit.pressure;
    if (result.released) |release| if (!release.cancelled) {
        state.pressure = state.pending;
        state.hold = release.held;
    };
}

fn drawUnknown(_: totemui.signals.trigger_pad.Reading) void {
    totemui.label(@src(), .{ .text = "LAST PRESSURE —", .tone = .muted }, .{});
}
