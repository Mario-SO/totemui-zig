//! Components that show something. One file each, as a namespace: `Props`, `Om`, `Reading` and `draw`.
//!
//! The functions are also at the top of the library: `totemui.alert` is
//! `totemui.readouts.alert.draw`.
pub const alert = @import("readouts/alert.zig");
pub const binding = @import("readouts/binding.zig");
pub const blip = @import("readouts/blip.zig");
pub const callout = @import("readouts/callout.zig");
pub const chart = @import("readouts/chart.zig");
pub const chat_output = @import("readouts/chat_output.zig");
pub const chip = @import("readouts/chip.zig");
pub const controls = @import("readouts/controls.zig");
pub const counter = @import("readouts/counter.zig");
pub const data_tag = @import("readouts/data_tag.zig");
pub const delta = @import("readouts/delta.zig");
pub const dialog = @import("readouts/dialog.zig");
pub const event_lanes = @import("readouts/event_lanes.zig");
pub const face_keys = @import("readouts/face_keys.zig");
pub const frequency_tag = @import("readouts/frequency_tag.zig");
pub const globe = @import("readouts/globe.zig");
pub const grid = @import("readouts/grid.zig");
pub const header = @import("readouts/header.zig");
pub const heatmap = @import("readouts/heatmap.zig");
pub const idea_wheel = @import("readouts/idea_wheel.zig");
pub const label = @import("readouts/label.zig");
pub const live = @import("readouts/live.zig");
pub const log = @import("readouts/log.zig");
pub const marker = @import("readouts/marker.zig");
pub const meter = @import("readouts/meter.zig");
pub const movement_trail = @import("readouts/movement_trail.zig");
pub const panel = @import("readouts/panel.zig");
pub const playhead = @import("readouts/playhead.zig");
pub const scale = @import("readouts/scale.zig");
pub const scope = @import("readouts/scope.zig");
pub const sparkline = @import("readouts/sparkline.zig");
pub const spectrum = @import("readouts/spectrum.zig");
pub const state_lamp = @import("readouts/state_lamp.zig");
pub const status = @import("readouts/status.zig");
pub const table = @import("readouts/table.zig");
pub const time = @import("readouts/time.zig");
pub const time_axis = @import("readouts/time_axis.zig");
pub const value = @import("readouts/value.zig");
pub const waveform = @import("readouts/waveform.zig");
pub const wheel_slot = @import("readouts/wheel_slot.zig");

test {
    @import("std").testing.refAllDecls(@This());
}
