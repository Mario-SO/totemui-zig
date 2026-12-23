//! The top of an instrument: its title, its keys and how fast it runs.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const face_keys = @import("face_keys.zig");
const layout = @import("../internal/layout.zig");
const part = @import("../internal/part.zig");
const text = @import("../internal/text.zig");
const value = @import("value.zig");
const Frame = @import("../internal/frame.zig").Frame;

pub const Treatment = enum { inverse, plain };

pub const Reading = struct { title: []const u8, treatment: Treatment };

pub const KeysProps = types.Owned(face_keys.Props, &.{"layout"});

/// A number is a rate, and shows with its name: `SIM 15`, `MOT 15`. Text shows as it is.
pub const Readouts = struct { simulation: value.Content, motion: value.Content };

pub const Om = struct {
    keys: types.Part(Reading, KeysProps) = .off,
    status: union(enum) { off, text: []const u8, custom: types.Region(Reading) } = .off,
    readouts: types.Part(Reading, Readouts) = .off,
};

pub const Props = struct {
    title: []const u8,
    treatment: Treatment = .inverse,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

const least: dvui.Size = .{ .w = 216, .h = 48 };

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const reading: Reading = .{ .title = props.title, .treatment = props.treatment };
    var frame: Frame(Reading) = .init(src, "Header", props.regions, reading, opts);
    defer frame.deinit();
    const header = layout.row(@src(), .{ .gap = theme.current().gap, .justify = .between }, .{
        .expand = opts.expand,
        .min_size_content = least,
    });
    defer header.deinit();
    {
        const stack = layout.column(@src(), .{ .gap = 3 }, .{});
        defer stack.deinit();
        drawTitle(props, reading);
        switch (props.om.status) {
            .off => {},
            .text => |status| text.draw(@src(), status, .{ .color = theme.tone(.muted) }, .{}),
            .custom => |region| region.draw(reading),
        }
    }
    if (props.om.readouts == .off) return;
    const readouts = layout.column(@src(), .{ .gap = 2, .cross = .end }, .{ .padding = .{ .y = 1 } });
    defer readouts.deinit();
    if (part.resolve(props.om.readouts, reading)) |shown| {
        text.draw(@src(), rate("SIM", shown.simulation), .{ .color = theme.tone(.green) }, .{});
        text.draw(@src(), rate("MOT", shown.motion), .{ .color = theme.tone(.pink) }, .{});
    }
}

fn drawTitle(props: Props, reading: Reading) void {
    const row = layout.row(@src(), .{ .cross = .center }, .{ .min_size_content = .height(22) });
    defer row.deinit();
    const inverse = props.treatment == .inverse;
    text.draw(@src(), props.title, .{
        .color = if (inverse) theme.current().ink else theme.tone(.paper),
        .background = if (inverse) theme.tone(.paper) else null,
    }, .{ .padding = if (inverse) .{ .x = 2, .w = 2, .h = 1 } else .{ .x = 2, .y = 1, .w = 2 } });
    if (part.resolve(props.om.keys, reading)) |shown| {
        var keys = types.complete(face_keys.Props, shown, .{ .layout = face_keys.Layout.keys });
        keys.shifted = keys.shifted orelse true;
        face_keys.draw(@src(), keys, .{});
    }
}

fn rate(comptime name: []const u8, content: value.Content) []const u8 {
    if (content == .text) return content.text;
    return dvui.currentWindow().arena().print(name ++ " {s}", .{content.string(null)}) catch name;
}
