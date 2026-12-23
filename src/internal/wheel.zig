//! Scrolling over a control, turned into whole steps.
const std = @import("std");

pub const pixels_per_step = 30;
/// A pause this long settles the edit.
pub const settle_micros = 250 * std.time.us_per_ms;

/// Scroll travel that has not made a whole step yet.
pub const Travel = struct {
    pixels: f32 = 0,

    /// Add a scroll distance, with up as positive, and take out the whole steps.
    pub fn add(travel: *Travel, distance: f32) i32 {
        travel.pixels += distance;
        const steps = @trunc(travel.pixels / pixels_per_step);
        travel.pixels -= steps * pixels_per_step;
        return @intFromFloat(steps);
    }
};

test "small scrolls add up to a step" {
    var travel: Travel = .{};
    try std.testing.expectEqual(0, travel.add(20));
    try std.testing.expectEqual(1, travel.add(20));
    try std.testing.expectEqual(-2, travel.add(-75));
}
