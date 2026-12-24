//! Shortcuts: chords that work anywhere, or only while a field has focus.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

const dvui = totemui.dvui;
const layout = totemui.kit.layout;

const Item = struct { input: totemui.readouts.binding.Input = .key, keys: []const []const u8, face: totemui.Face };
const items = [_]Item{
    .{ .keys = &.{"1"}, .face = .blue },
    .{ .keys = &.{"2"}, .face = .green },
    .{ .input = .chord, .keys = &.{ "SHIFT", "3" }, .face = .pink },
};

pub const State = struct {
    target: enum { page, field } = .page,
    counts: [items.len]f64 = @splat(0),
    last: ?usize = null,

    fn press(state: *State, index: usize) void {
        state.counts[index] += 1;
        state.last = index;
    }
};

pub fn draw(state: *State, _: *Shared) void {
    chrome.choices(@src(), "Target", &state.target);
    drawField(state);
    chrome.remark(@src(), switch (state.target) {
        .page => "Press a key anywhere on the page.",
        .field => "Click the field first. Its keys work only while it holds focus.",
    });
}

fn drawField(state: *State) void {
    const field = chrome.focusable(@src(), state.target == .field, "Shortcuts");
    defer field.deinit();

    const when = state.target == .page or field.wd.id == dvui.focusedWidgetId();
    if (totemui.shortcut("1", .{ .when = when })) state.press(0);
    if (totemui.shortcut("2", .{ .when = when })) state.press(1);
    if (totemui.shortcut("Shift+Digit3", .{ .when = when })) state.press(2);

    for (items, state.counts, 0..) |item, count, i| {
        const row = layout.row(@src(), .{ .gap = 6, .cross = .center }, .{ .id_extra = i });
        defer row.deinit();
        totemui.stateLamp(@src(), .{ .state = if (state.last == i) .on else .off, .om = .{ .word = false } }, .{});
        totemui.binding(@src(), .{ .input = item.input, .keys = item.keys, .face = item.face }, .{});
        totemui.value(@src(), .{ .value = .{ .number = count }, .treatment = .plain }, .{});
    }
}
