//! Save a picture of a view or a specimen of the gallery, without showing a window.
//!
//!     zig build screenshot -- fader fader.png
//!     zig build screenshot -- catalog catalog.png
//!
//!     zig build screenshot -- fader fader.png maximal
//!     zig build screenshot -- recipes recipes.png 1144x2300
//!     zig build screenshot -- template-synth synth.png 1248x1000
//!     zig build screenshot -- template-synth-source source.png
//!
//! Pictures are at 2x scale. A specimen is cropped to its cell, and `maximal` turns on all of its
//! optional parts. A size sets the page that a view gets, to see all of a long one.
const std = @import("std");
const gallery = @import("gallery");
const dvui = @import("totemui").dvui;

const scale = 2;
var page: dvui.Rect.Natural = .{ .x = 0, .y = 0, .w = 1144, .h = 1200 };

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
    const size = if (arguments.len == 4 and !maximal) parseSize(arguments[3]) else null;
    if (arguments.len != 3 and !maximal and size == null) {
        std.log.err("usage: zig build screenshot -- <view or specimen> <file.png> [maximal | <width>x<height>]", .{});
        return 1;
    }
    if (size) |wanted| page = .{ .x = 0, .y = 0, .w = wanted.w, .h = wanted.h };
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

fn parseSize(string: []const u8) ?dvui.Size {
    const width, const height = std.mem.cutScalar(u8, string, 'x') orelse return null;
    return .{
        .w = @floatFromInt(std.fmt.parseInt(u16, width, 10) catch return null),
        .h = @floatFromInt(std.fmt.parseInt(u16, height, 10) catch return null),
    };
}

fn find(name: []const u8) ?Subject {
    if (std.meta.stringToEnum(gallery.View, name)) |view| {
        app.view = view;
        return .{ .view = view };
    }
    if (std.mem.cutPrefix(u8, name, "template-")) |rest| {
        const source = std.mem.cutSuffix(u8, rest, "-source");
        const template = std.meta.stringToEnum(gallery.Template, source orelse rest) orelse return null;
        app.view = .templates;
        app.views.templates.open(template, if (source == null) .preview else .source);
        return .{ .view = .templates };
    }
    if (gallery.registry.find(name)) |index| return .{ .specimen = index };
    return null;
}
