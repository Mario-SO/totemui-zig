//! State that lives as long as the widget that asks for it.
const std = @import("std");
const dvui = @import("dvui");

/// Storage for a value that nothing else needs to own. Controls take a pointer to their value:
/// point them at your own model, or at this.
///
///     const gain = totemui.local(@src(), f64, 70);
///     _ = totemui.fader(@src(), .{ .label = "GAIN", .value = gain }, .{});
///
/// The value follows `initial` when that changes. It is dropped after a frame that does not ask
/// for it. In a loop, give the surrounding container an `id_extra`.
pub fn local(src: std.lang.SourceLocation, comptime T: type, initial: T) *T {
    const Slot = struct { value: T, seen: T };
    const id = dvui.parentGet().extendId(src, 0);
    const slot = dvui.dataGetPtrDefault(null, id, "_local", Slot, .{ .value = initial, .seen = initial });
    if (!std.meta.eql(slot.seen, initial)) slot.* = .{ .value = initial, .seen = initial };
    return &slot.value;
}
