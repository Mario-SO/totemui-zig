//! STUB. Port of totemui-react's `src/demo/instrument`, not written yet.
//!
//! A view keeps everything it remembers in `State` and draws itself into the page below the
//! header. Give each composition a file of its own in this directory.
const totemui = @import("totemui");
const Shared = @import("../shared.zig").Shared;

pub const unfinished = true;

pub const State = struct {};

pub fn draw(_: *State, _: *Shared) void {
    totemui.text.draw(@src(), "INSTRUMENT: NOT PORTED YET", .{ .color = totemui.theme.tone(.red) }, .{});
}
