//! Save a picture of a view or a specimen of the gallery, without showing a window.
//!
//!     zig build screenshot -- fader fader.png
//!     zig build screenshot -- catalog catalog.png
//!
//!     zig build screenshot -- fader fader.png maximal
//!
//! Pictures are at 2x scale. A specimen is cropped to its cell, and `maximal` turns on all of its
//! optional parts.
const std = @import("std");
const gallery = @import("gallery");
const dvui = @import("totemui").dvui;

const scale = 2;
const page: dvui.Rect.Natural = .{ .x = 0, .y = 0, .w = 1144, .h = 1200 };

const Subject = union(enum) { view: gallery.View, specimen: usize };

var app: gallery.App = .{};
var subject: Subject = undefined;

/// DVUI reports every font it loads. Only problems matter here.
pub const std_options: std.Options = .{ .log_level = .info, .log_scope_levels = &.{
    .{ .scope = .dvui, .level = .warn },
    .{ .scope = .SDLBackend, .level = .warn },
} };

pub fn main(init: std.process.Init) !u8 {
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    const maximal = arguments.len == 4 and std.mem.eql(u8, arguments[3], "maximal");
    if (arguments.len != 3 and !maximal) {
        std.log.err("usage: zig build screenshot -- <view or specimen> <file.png> [maximal]", .{});
        return 1;
    }
    subject = find(arguments[1]) orelse {
        std.log.err("there is no view or specimen called {s}. A specimen goes by its id or its name, " ++
            "such as btn or Button", .{arguments[1]});
        return 1;
    };
    if (maximal) inline for (gallery.registry.entries) |entry| gallery.registry.maximize(entry, &app.specimens);

    // The window exists but never shows. Ask for room at 2x, because its density depends on the
    // display, and settle the scale once the density is known.
    dvui.io = init.io;
    var backend: dvui.backend = try .initWindow(.{
        .io = init.io,
        .size = .{ .w = page.w * scale, .h = page.h * scale },
        .vsync = false,
        .title = "",
        .app = "",
        .org = "",
        .hidden = true,
        .persist_window_geometry = false,
    });
    defer backend.deinit();
    var window: dvui.Window = try .init(@src(), init.gpa, backend.backend(), .{ .color_scheme = .dark });
    defer window.deinit();
    try window.begin(0);
    defer _ = window.end(.{}) catch {};
    window.content_scale *= scale / window.natural_scale;
    gallery.init();
    // Nothing should depend on where the pointer happens to be.
    _ = try window.addEventMouseMotion(.{ .pt = .{ .x = -100, .y = -100 } });
    for (0..8) |_| _ = try dvui.testing.step(frame);

    const area = switch (subject) {
        .view => page.scale(scale, dvui.Rect.Physical),
        .specimen => |index| area: {
            inline for (gallery.registry.entries, 0..) |entry, i| {
                if (i == index) break :area (try dvui.testing.tagGet(gallery.cellTag(entry))).rect;
            }
            unreachable;
        },
    };
    var file = try std.Io.Dir.cwd().createFile(init.io, arguments[2], .{});
    defer file.close(init.io);
    var buffer: [4096]u8 = undefined;
    var writer = file.writer(init.io, &buffer);
    try dvui.testing.capturePng(frame, area, &writer.interface);
    try writer.end();
    std.log.info("saved {s}, {d} by {d}", .{ arguments[2], area.w, area.h });
    return 0;
}

fn frame() !dvui.App.Result {
    switch (subject) {
        .view => gallery.drawPage(&app, page),
        .specimen => |index| gallery.drawSpecimen(&app, index, page),
    }
    return .ok;
}

fn find(name: []const u8) ?Subject {
    if (std.meta.stringToEnum(gallery.View, name)) |view| {
        app.view = view;
        return .{ .view = view };
    }
    if (gallery.registry.find(name)) |index| return .{ .specimen = index };
    return null;
}
