//! ChatOutput: an answer with its numbers marked.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const response = [_]totemui.readouts.chat_output.Run{
    .{ .text = "Play a click every " },
    .{ .text = "10\u{a0}ms", .highlight = .blue },
    .{ .text = " and you get 100 clicks a second. They blend into a low buzz at " },
    .{ .text = "100\u{a0}Hz", .highlight = .green },
    .{ .text = ".\n\nCut the gap to " },
    .{ .text = "5\u{a0}ms", .highlight = .pink },
    .{ .text = ". Twice as many clicks fit into each second, so the pitch rises an octave to " },
    .{ .text = "200\u{a0}Hz", .highlight = .red },
    .{ .text = "." },
};

pub const State = struct {
    highlight: totemui.readouts.chat_output.Highlight = .marker,
    size: totemui.readouts.chat_output.Size = .compact,
    om: chrome.Parts(struct { header: bool = true, time: bool = true, streaming: bool = false }) = .{},
};

pub fn draw(state: *State, _: *Shared) void {
    chrome.choices(@src(), "Highlight", &state.highlight);
    chrome.choices(@src(), "Size", &state.size);
    chrome.optional(@src(), &state.om);
    const show = state.om.show;
    totemui.chatOutput(@src(), .{
        .runs = &response,
        .highlight = state.highlight,
        .size = state.size,
        .om = .{
            .header = if (show.header) .{ .text = "TOTEMUI" } else .off,
            .time = if (show.time) .{ .value = 12 } else .off,
            .streaming = if (show.streaming) .on else .off,
        },
    }, .{ .tag = "specimen-chat-output", .expand = .horizontal });
}
