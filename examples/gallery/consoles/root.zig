//! Three consoles that each run a simulation: a receiver, a traffic sector and a sequencer. Port
//! of totemui-react's `src/demo/landing/consoles`.
//!
//! Every console is a file of its own. Its simulation is another one that draws nothing:
//! `receiver.zig`, `airspace.zig` and `synth.zig`.
const totemui = @import("totemui");
const Shared = @import("../shared.zig").Shared;
const intercept = @import("intercept.zig");
const sequencer = @import("sequencer.zig");
const traffic = @import("traffic.zig");

const layout = totemui.kit.layout;

/// The width of the whole list, where the window has it.
pub const width = 1240;

pub const State = struct {
    intercept: @import("receiver.zig").State = .{},
    traffic: @import("airspace.zig").State = .{},
    sequencer: @import("synth.zig").State = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    const list = layout.column(@src(), .{ .gap = 18 }, .{
        .expand = .horizontal,
        .padding = .{ .x = 8, .y = 12, .w = 8, .h = 56 },
        .role = .region,
        .label = .{ .text = "Instruments" },
    });
    defer list.deinit();
    const room = list.wd.borderRect().w;
    intercept.draw(@src(), &state.intercept, &shared.clock, room);
    traffic.draw(@src(), &state.traffic, &shared.clock, room);
    sequencer.draw(@src(), &state.sequencer, &shared.clock, room);
}

test {
    _ = @import("airspace.zig");
    _ = @import("bounded.zig");
    _ = @import("motion.zig");
    _ = @import("receiver.zig");
    _ = @import("synth.zig");
}
