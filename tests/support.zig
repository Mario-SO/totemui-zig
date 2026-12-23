//! What every interaction test needs: a window that nobody sees, and a hand on its controls.
//!
//! DVUI calls a frame function without arguments, so a test keeps its state in a struct with
//! container variables:
//!
//!     test "a button fires" {
//!         const Scene = struct {
//!             var fired: usize = 0;
//!             fn frame() !dvui.App.Result { ... }
//!         };
//!         var stage = try support.open();
//!         defer stage.deinit();
//!         try support.settle(Scene.frame);
//!     }
const std = @import("std");
const totemui = @import("totemui");

const dvui = totemui.dvui;
const testing = dvui.testing;

pub const settle = testing.settle;
pub const step = testing.step;
const none: dvui.enums.Mod = .none;

/// Open a window with the theme installed and the pointer out of the way.
pub fn open() !testing {
    return openAt(.{ .w = 1200, .h = 900 });
}

/// The same with a window of another size, for a page that would need scrolling.
pub fn openAt(size: dvui.Size) !testing {
    var stage = try testing.init(.{ .window_size = size });
    errdefer stage.deinit();
    totemui.theme.install();
    _ = try stage.window.addEventMouseMotion(.{ .pt = .{ .x = -10, .y = -10 } });
    return stage;
}

/// Move the pointer to the middle of a logical pixel, counted from the corner of a tagged control.
pub fn moveTo(tag: []const u8, x: f32, y: f32) !void {
    const target = try testing.tagGet(tag);
    const s = dvui.windowNaturalScale();
    const corner = target.rect.topLeft();
    _ = try dvui.currentWindow().addEventMouseMotion(.{ .pt = .{
        .x = corner.x + (x + 0.5) * s,
        .y = corner.y + (y + 0.5) * s,
    } });
}

/// Click the middle of a tagged control and run the frame that reacts.
pub fn click(tag: []const u8, frame: dvui.App.frameFunction) !void {
    try testing.moveTo(tag);
    try testing.click(.left);
    _ = try step(frame);
}

pub fn press() !void {
    _ = try dvui.currentWindow().addEventMouseButton(.left, .press);
}

pub fn release() !void {
    _ = try dvui.currentWindow().addEventMouseButton(.left, .release);
}

/// Press a key and run a frame, then let go and run another, as a person would.
pub fn tap(code: dvui.enums.Key, frame: dvui.App.frameFunction) !void {
    try hold(code, none);
    _ = try step(frame);
    try letGo(code);
    _ = try step(frame);
}

pub fn hold(code: dvui.enums.Key, mod: dvui.enums.Mod) !void {
    _ = try dvui.currentWindow().addEventKey(.{ .code = code, .mod = mod, .action = .down });
}

pub fn letGo(code: dvui.enums.Key) !void {
    _ = try dvui.currentWindow().addEventKey(.{ .code = code, .mod = none, .action = .up });
}

/// Give a tagged control the keyboard, as Tab does.
pub fn focus(tag: []const u8, frame: dvui.App.frameFunction) !void {
    const target = try testing.tagGet(tag);
    dvui.focusWidget(target.id, null, null);
    _ = try step(frame);
}

/// Logical size of a tagged control.
pub fn sizeOf(tag: []const u8) !dvui.Size {
    const target = try testing.tagGet(tag);
    const s = dvui.windowNaturalScale();
    return .{ .w = target.rect.w / s, .h = target.rect.h / s };
}
