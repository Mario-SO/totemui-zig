//! Spectrum: three carriers over noise, with the sixteen spectra before.
const std = @import("std");
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

const ages = 16;
const bins = 80;

pub const State = struct {
    curve: totemui.Curve = .linear,
    om: chrome.Parts(struct {
        peaks: bool = true,
        axis: bool = true,
        waterfall: bool = true,
        band: bool = true,
        cursor: bool = true,
    }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    chrome.choices(@src(), "Curve", &state.curve);
    chrome.optional(@src(), &state.om);
    const show = state.om.show;
    var spectra: [ages][bins]f64 = undefined;
    var rows: [ages][]const f64 = undefined;
    var peaks: [bins]f64 = @splat(0);
    for (&spectra, &rows, 0..) |*spectrum, *row, age| {
        receive(spectrum, shared.level.gain, @floatFromInt(age));
        for (&peaks, spectrum) |*peak, level| peak.* = @max(peak.*, level);
        row.* = spectrum;
    }
    totemui.spectrum(@src(), .{
        .samples = &spectra[0],
        .range = .{ .start = 20, .end = 20_000 },
        .curve = state.curve,
        .width = 200,
        .band = if (show.band) .{ .start = 4000, .end = 8000 } else null,
        .cursor = if (show.cursor) 5600 else null,
        .om = .{
            .peaks = if (show.peaks) &peaks else null,
            .axis = if (show.axis) .{ .with = .{ .format = hertz } } else .off,
            .waterfall = if (show.waterfall) &rows else &.{},
        },
    }, .{});
}

fn hertz(arena: std.mem.Allocator, frequency: f64) std.mem.Allocator.Error![]const u8 {
    if (frequency < 1000) return arena.print("{d}", .{frequency});
    return arena.print("{d}K", .{@round(frequency / 1000)});
}

/// Noise, and three carriers of which one drifts.
fn receive(spectrum: *[bins]f64, gain: f64, age: f64) void {
    for (spectrum, 0..) |*level, i| {
        const at: f64 = @floatFromInt(i);
        const carriers = near(at, 22, 3) + 0.7 * near(at, 48 + age / 3, 2) + 0.35 * near(at, 66, 5);
        level.* = gain * (0.12 + carriers) * (0.8 + 0.2 * @sin(at * 2.3 + age * 1.7));
    }
}

fn near(at: f64, center: f64, width: f64) f64 {
    const distance = (at - center) / width;
    return @exp(-distance * distance);
}
