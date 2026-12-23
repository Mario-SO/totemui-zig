//! Components that change something. One file each, as a namespace: `Props`, `Om`, `Reading` and `draw`.
//!
//! The functions are also at the top of the library: `totemui.button` is
//! `totemui.signals.button.draw`.
pub const button = @import("signals/button.zig");
pub const command_menu = @import("signals/command_menu.zig");
pub const dropdown = @import("signals/dropdown.zig");
pub const encoder = @import("signals/encoder.zig");
pub const envelope = @import("signals/envelope.zig");
pub const fader = @import("signals/fader.zig");
pub const option_row = @import("signals/option_row.zig");
pub const piano = @import("signals/piano.zig");
pub const range_selector = @import("signals/range_selector.zig");
pub const scrubber = @import("signals/scrubber.zig");
pub const selector = @import("signals/selector.zig");
pub const step_grid = @import("signals/step_grid.zig");
pub const stepper = @import("signals/stepper.zig");
pub const toggle = @import("signals/toggle.zig");
pub const tabs = @import("signals/tabs.zig");
pub const text_input = @import("signals/text_input.zig");
pub const transport = @import("signals/transport.zig");
pub const tree = @import("signals/tree.zig");
pub const trigger_pad = @import("signals/trigger_pad.zig");
pub const wheel_selector = @import("signals/wheel_selector.zig");
pub const xy_pad = @import("signals/xy_pad.zig");

test {
    @import("std").testing.refAllDecls(@This());
}
