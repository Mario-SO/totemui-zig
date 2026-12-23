//! STUB. The CommandMenu specimen, waiting for the component.
const totemui = @import("totemui");
const Shared = @import("../shared.zig").Shared;

pub const unfinished = true;

pub const State = struct {};

pub fn draw(_: *State, _: *Shared) void {
    totemui.commandMenu(@src(), .{}, .{});
}
