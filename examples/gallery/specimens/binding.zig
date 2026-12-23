//! Binding: a key, a chord, a gamepad button or a MIDI control.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    input: enum { key, chord, gamepad, MIDI } = .key,
    face: totemui.Face = .blue,
    om: chrome.Parts(struct { channel: bool = false, action: bool = false }) = .{},
};

pub fn draw(state: *State, _: *Shared) void {
    chrome.choices(@src(), "Input", &state.input);
    chrome.choices(@src(), "Face", &state.face);
    chrome.optional(@src(), &state.om);
    const show = state.om.show;
    const key = switch (state.face) {
        .blue => "J",
        .green => "I",
        .red => "L",
        .pink => "K",
    };
    totemui.binding(@src(), .{
        .input = switch (state.input) {
            .key => .key,
            .chord => .chord,
            .gamepad => .gamepad,
            .MIDI => .midi,
        },
        .keys = switch (state.input) {
            .MIDI => &.{"CC 07"},
            .chord => &.{ "SHIFT", key },
            .key, .gamepad => &.{key},
        },
        .face = state.face,
        .om = .{
            .channel = if (show.channel) .{ .text = "CH 1" } else .off,
            .action = if (show.action) .{ .text = "CONFIRM" } else .off,
        },
    }, .{});
}
