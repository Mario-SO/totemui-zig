//! The boxes and lines that frame other readouts.
const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;
const layout = totemui.kit.layout;

const keys = [_]totemui.readouts.face_keys.Key{
    .{ .key = "J", .action = "CONFIRM", .face = .blue },
    .{ .key = "I", .action = "LIVE", .face = .green },
    .{ .key = "L", .action = "EJECT", .face = .red },
    .{ .key = "K", .action = "PIN", .face = .pink },
};

const Scene = struct {
    var content: @FieldType(totemui.readouts.panel.Om, "content") = .on;
    var regions: usize = 0;
    var room: f32 = 400;

    fn count(_: totemui.readouts.panel.Reading) void {
        regions += 1;
    }

    fn frame() !dvui.App.Result {
        const column = layout.column(@src(), .{}, .{
            .min_size_content = .width(room),
            .max_size_content = .width(room),
        });
        defer column.deinit();
        totemui.chip(@src(), .{ .label = "GAIN", .value = .{ .text = "0.72" } }, .{ .tag = "chip" });
        totemui.status(@src(), .{
            .items = &.{
                .{ .label = "GAIN", .value = .{ .number = 0.72 } },
                .{ .label = "BIAS", .value = .{ .text = "-0.1" } },
                .{ .label = "GATE", .value = .{ .text = "ON" } },
            },
            .om = .{ .footer = .{ .with = .{ .rate = .{ .number = 122 }, .depth = .{ .number = 49 } } } },
        }, .{ .tag = "status" });
        {
            const panel = totemui.panel(@src(), .{ .title = "PAN", .om = .{ .content = content } }, .{ .tag = "panel" });
            defer panel.deinit();
            if (panel.filled) _ = totemui.button(@src(), .{ .action = "INSIDE" }, .{ .tag = "inside" });
        }
        {
            const panel = totemui.panel(@src(), .{ .title = "WIDE" }, .{ .tag = "wide" });
            defer panel.deinit();
            var i: usize = 0;
            while (i < 4) : (i += 1) totemui.meter(@src(), .{ .value = 40, .om = .{ .scale = .off } }, .{ .id_extra = i });
        }
        totemui.faceKeys(@src(), .{ .keys = &keys, .title = "TOTEMUI" }, .{ .tag = "legend", .expand = .horizontal });
        totemui.faceKeys(@src(), .{ .keys = &keys, .layout = .keys }, .{ .tag = "keys" });
        totemui.header(@src(), .{ .title = "TOTEMUI", .om = .{
            .keys = .{ .with = .{ .keys = &keys } },
            .status = .{ .text = "READY" },
            .readouts = .{ .with = .{ .simulation = .{ .number = 15 }, .motion = .{ .number = 15 } } },
        } }, .{ .tag = "header" });
        totemui.controls(@src(), .{ .palette = "GLACIER", .motion = "15 FPS", .variants = "PX 4" }, .{ .tag = "controls" });
        totemui.controls(@src(), .{
            .palette = "GLACIER",
            .motion = "15 FPS",
            .variants = "PX 5",
            .layout = .@"inline",
        }, .{ .tag = "controls inline" });
        return .ok;
    }

    fn start() !dvui.testing {
        content = .on;
        regions = 0;
        room = 400;
        const stage = try support.open();
        try support.settle(frame);
        return stage;
    }
};

fn expectSize(tag: []const u8, w: f32, h: f32) !void {
    const size = try support.sizeOf(tag);
    std.testing.expectEqual(dvui.Size{ .w = w, .h = h }, size) catch |err| {
        std.debug.print("in {s}\n", .{tag});
        return err;
    };
}

test "panels have the size of their React originals" {
    var stage = try Scene.start();
    defer stage.deinit();
    try expectSize("chip", 144, 15);
    try expectSize("status", 144, 88);
    try expectSize("panel", 128, 56);
    try expectSize("keys", 88, 22);
    try expectSize("header", 216, 48);
    try expectSize("controls", 180, 145 + 1);
    try expectSize("controls inline", 59 + 4 + 35 + 4 + 48, 15);
    // A panel grows with its children: four meters, the content's margins and its rim.
    try expectSize("wide", 181 + 4 + 4, 4 + 13 + 6 + 40);
}

test "a legend wraps to its width, or to a narrower parent" {
    var stage = try Scene.start();
    defer stage.deinit();
    try std.testing.expectEqual(22 + 6 + 2 * 15, (try support.sizeOf("legend")).h);
    Scene.room = 150;
    try support.settle(Scene.frame);
    // The keys go under the title, too.
    try expectSize("legend", 150, 14 + 4 + 22 + 6 + 2 * 15);
}

test "a panel says whether to draw its children" {
    var stage = try Scene.start();
    defer stage.deinit();
    _ = try dvui.testing.tagGet("inside");
    Scene.content = .off;
    try support.settle(Scene.frame);
    try std.testing.expect(dvui.tagGet("inside") == null or !dvui.tagGet("inside").?.visible);
    try std.testing.expectEqual(0, Scene.regions);
    Scene.content = .{ .custom = .plain(Scene.count) };
    try support.settle(Scene.frame);
    try std.testing.expect(Scene.regions > 0);
    try expectSize("panel", 128, 56);
}
