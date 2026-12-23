//! What the instrument shows. The catalog's specimens own the parts that they show too.
const totemui = @import("totemui");
const lanes = totemui.readouts.event_lanes;
const marker = totemui.readouts.marker;

pub const directions = @import("../directions.zig").items;
pub const keys = @import("../specimens/face_keys.zig").keys;
pub const parameters = @import("../specimens/status.zig").parameters;
pub const targets = @import("../specimens/scope.zig").targets;

/// Signal of each target, in the order of `targets`.
pub const values = [targets.len]f64{ 68, 85, 52, 49, 77 };

pub const header: totemui.readouts.header.Om = .{
    .keys = .{ .with = .{ .keys = &keys } },
    .status = .{ .text = "READY    /    RUN 04" },
};

/// The 30-second view includes events from the lead-in before time zero.
pub const scanner = tracks: {
    const names = [_][]const u8{ "EVT", "SIG", "ERR", "IO" };
    var list: [names.len]lanes.Track = undefined;
    for (&list, names) |*track, name| track.* = .{ .id = name, .label = name, .events = &events };
    const final = list;
    break :tracks final;
};

const events = events: {
    const times = [_]f64{ -4.7, -0.2, 4.9, 9.9, 14.4 };
    const shapes = [_]marker.Shape{ .square, .tick, .dot, .square, .tick };
    var list: [times.len]lanes.Event = undefined;
    for (&list, times, shapes) |*event, time, shape| event.* = .{ .time = time, .shape = shape };
    const final = list;
    break :events final;
};
