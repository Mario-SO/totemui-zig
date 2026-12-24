//! What the consoles share: when they move, and repeatable noise.
const std = @import("std");
const totemui = @import("totemui");

const dvui = totemui.dvui;

/// Seconds to advance in this frame. Zero while the widget is scrolled away or motion is reduced:
/// nothing asks the clock then, so the app comes to rest. A view that is not drawn rests too.
pub fn tick(clock: *totemui.Clock, wd: *const dvui.WidgetData) f64 {
    if (dvui.reduce_motion or !wd.visible()) return 0;
    return clock.tick(.motion) / std.time.ms_per_s;
}

/// Repeatable noise in 0…1 for a bin and frame.
pub fn noise(a: f64, b: f64) f64 {
    const n = @sin(a * 127.1 + b * 311.7) * 43758.5453;
    return n - @floor(n);
}

/// To the nearest whole number, with halves up as in JavaScript.
pub fn round(value: f64) f64 {
    return @floor(value + 0.5);
}

test "noise repeats and stays in its range" {
    for (0..100) |i| {
        const at: f64 = @floatFromInt(i);
        const value = noise(at, 7);
        try std.testing.expect(value >= 0 and value < 1);
        try std.testing.expectEqual(value, noise(at, 7));
    }
}

test "halves round up" {
    try std.testing.expectEqual(-2, round(-2.5));
    try std.testing.expectEqual(3, round(2.5));
}
