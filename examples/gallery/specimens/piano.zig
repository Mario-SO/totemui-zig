//! Piano: an octave and a third, with the last note played.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

const dvui = totemui.dvui;

pub const State = struct {
    disabled: bool = false,
    om: chrome.Parts(struct { names: bool = false }) = .{},
    last: ?totemui.signals.piano.Event.On = null,
};

/// Room for ten white keys.
const comfortable = 200;

pub fn draw(state: *State, _: *Shared) void {
    chrome.signal(@src(), &state.disabled, &state.om);
    {
        const specimen = chrome.specimen(@src());
        defer specimen.deinit();
        const narrow = dvui.parentGet().data().contentRect().w < comfortable;
        const result = totemui.piano(@src(), .{
            .label = "Keys",
            .cell = if (narrow) 16 else 20,
            .disabled = state.disabled,
            .om = .{ .names = if (state.om.show.names) .all else .octaves },
        }, .{ .tag = "specimen-piano" });
        for (result.events) |event| if (event == .on) {
            state.last = event.on;
        };
    }
    chrome.note(@src(), if (state.last) |on|
        chrome.print("NOTE {d} / {d}", .{ on.note, on.velocity })
    else
        "NOTE --");
}
