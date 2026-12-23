//! The instrument board: every part of the instrument on one face.
const board = @import("board.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = board.State;
/// Width of the board at full size. Without that much room it shows at half size.
pub const width = board.width;

pub fn draw(state: *State, shared: *Shared) void {
    board.draw(state, shared);
}
