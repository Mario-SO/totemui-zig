//! The gallery draws every view and every specimen, so this is the smoke test of the whole library.
const std = @import("std");
const totemui = @import("totemui");
const gallery = @import("gallery");
const support = @import("support.zig");

const dvui = totemui.dvui;

const Scene = struct {
    var app: gallery.App = .{};

    fn frame() !dvui.App.Result {
        gallery.frame(&app);
        return .ok;
    }
};

test "every view draws, and the catalog settles" {
    var stage = try support.open();
    defer stage.deinit();
    gallery.init();
    Scene.app = .{ .view = .catalog };
    try support.settle(Scene.frame);
    for (std.enums.values(gallery.View)) |view| {
        Scene.app.view = view;
        for (0..4) |_| _ = try support.step(Scene.frame);
    }
}

test "specimens draw with every optional part" {
    var stage = try support.open();
    defer stage.deinit();
    gallery.init();
    Scene.app = .{ .view = .catalog };
    inline for (gallery.registry.entries) |entry| gallery.registry.maximize(entry, &Scene.app.specimens);
    for (0..4) |_| _ = try support.step(Scene.frame);
    try std.testing.expect(Scene.app.specimens.btn.om.show.count);
}

test "a fader's specimen moves the state that others share" {
    var stage = try support.open();
    defer stage.deinit();
    gallery.init();
    Scene.app = .{ .view = .catalog };
    try support.settle(Scene.frame);
    try support.moveTo("specimen-fader", 0, 10);
    try dvui.testing.click(.left);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqual(0, Scene.app.shared.level.gain);
    try std.testing.expectEqual(0, Scene.app.shared.level.samples[27]);
    Scene.app.reset();
    try std.testing.expectEqual(70, Scene.app.shared.level.gain);
}

test "a stub and its specimen say so together" {
    const Component = struct {
        /// `XYPad` lives in `xy_pad.zig`.
        fn module(comptime name: []const u8) []const u8 {
            comptime {
                if (std.mem.eql(u8, name, "Switch")) return "toggle";
                var snake: []const u8 = "";
                for (name, 0..) |c, i| {
                    const upper = std.ascii.isUpper(c);
                    const starts = upper and i > 0 and
                        (std.ascii.isLower(name[i - 1]) or (i + 1 < name.len and std.ascii.isLower(name[i + 1])));
                    if (starts) snake = snake ++ "_";
                    snake = snake ++ .{std.ascii.toLower(c)};
                }
                return snake;
            }
        }
    };
    @setEvalBranchQuota(20_000);
    var unfinished: usize = 0;
    inline for (gallery.registry.entries) |entry| {
        const family = switch (entry.stream) {
            .signal => totemui.signals,
            .readout => totemui.readouts,
            .helper => continue,
        };
        // Every component of React has a module here, under a name anyone can guess.
        const component = @field(family, Component.module(entry.name));
        const stub = @hasDecl(component, "unfinished");
        try std.testing.expectEqual(stub, @hasDecl(entry.Specimen, "unfinished"));
        unfinished += @intFromBool(stub);
    }
    std.debug.print("{d} of 60 components are still stubs\n", .{unfinished});
}
