//! Controls: the palette, the motion and the variants of a view. The motion is the gallery's own.
const std = @import("std");
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

const Controls = totemui.readouts.controls;

pub const State = struct { layout: Controls.Layout = .panel };

pub fn draw(state: *State, shared: *Shared) void {
    chrome.choices(@src(), "Layout", &state.layout);
    totemui.controls(@src(), .{
        .palette = "GLACIER",
        .motion = chrome.print("{d} FPS", .{shared.clock.fps.rate()}),
        .motion_control = .init(shared, drawMotion),
        .variants = switch (state.layout) {
            .@"inline" => "PX 5",
            .panel => "PX 4",
        },
        .layout = state.layout,
    }, .{ .tag = "specimen-controls" });
}

/// Steps through the rates, as the button at the top of the gallery does.
fn drawMotion(shared: *Shared, reading: Controls.Reading) void {
    // A link is 15px high. The margin fits it in the line of a text.
    const followed = chrome.link(@src(), .{ .text = reading.motion, .current = true }, .{
        .role = .button,
        .margin = .{ .y = -1, .h = -1 },
    });
    if (!followed) return;
    const rates = totemui.Fps.choices;
    const index = std.mem.findScalar(totemui.Fps, rates, shared.clock.fps).?;
    shared.clock.fps = rates[(index + 1) % rates.len];
}
