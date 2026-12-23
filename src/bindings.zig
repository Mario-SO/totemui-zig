//! Keyboard shortcuts.
//!
//!     if (totemui.shortcut("Mod+S", .{})) try save();
//!     if (totemui.shortcut("Space", .{})) playing = !playing;
//!
//! Chords read like `K`, `Shift+K`, `Mod+S`, `Space`, `ArrowUp`, `?`. `Mod` is ⌘ on Apple devices
//! and Ctrl elsewhere. A chord is parsed at compile time, so a misspelled key does not build.
const std = @import("std");
const builtin = @import("builtin");
const dvui = @import("dvui");
const Keys = @import("internal/control.zig").Keys;

const Key = dvui.enums.Key;
const Mod = dvui.enums.Mod;
const apple = builtin.target.os.tag.isDarwin();

pub const Scope = struct {
    /// Turn the shortcut off without removing the call. For a shortcut that works only while focus
    /// is inside some container, pass `focusWithin` of that container.
    when: bool = true,
};

/// Whether the chord was pressed this frame. The key is then used up, so the first of two equal
/// shortcuts wins. Plain keys never fire while someone types, and a focused control keeps the
/// keys it uses.
pub fn shortcut(comptime chord: []const u8, scope: Scope) bool {
    const wanted = comptime Chord.parse(chord) catch |err|
        @compileError("the shortcut \"" ++ chord ++ "\" has an " ++ switch (err) {
            error.UnknownKey => "unknown key",
            error.UnknownModifier => "unknown modifier",
        });
    return pressed(wanted, scope);
}

/// The same for a chord known only at run time, such as one from a settings file.
pub fn pressed(chord: Chord, scope: Scope) bool {
    if (!scope.when) return false;
    for (dvui.events()) |*event| {
        if (event.handled or event.evt != .key) continue;
        const key = event.evt.key;
        if (key.action != .down or !chord.matches(key.code, key.mod, apple)) continue;
        if (!key.mod.control() and !key.mod.command() and taken(key)) continue;
        event.handle(@src(), dvui.parentGet().data());
        dvui.refresh(null, @src(), null);
        return true;
    }
    return false;
}

/// Whether focus moved into the widgets drawn since `before`, a value of
/// `dvui.lastFocusedIdInFrame()` taken ahead of them.
pub fn focusWithin(before: dvui.Id) bool {
    return dvui.lastFocusedIdInFrameSince(before) != null;
}

/// Whether the focused control has its own use for a plain key.
fn taken(key: dvui.Event.Key) bool {
    // DVUI's text widgets ask for text input on every frame that they hold focus.
    if (dvui.currentWindow().text_input_rect != null) return true;
    const id = dvui.focusedWidgetId() orelse return false;
    const keys: Keys = .of(id);
    return keys.text or
        (keys.activate and key.matchBind("activate")) or
        (keys.travel and travels(key.code));
}

fn travels(code: Key) bool {
    return switch (code) {
        .left, .right, .up, .down, .page_up, .page_down, .home, .end, .escape, .delete, .backspace => true,
        else => false,
    };
}

pub const Chord = struct {
    key: Key,
    shift: bool = false,
    control: bool = false,
    alt: bool = false,
    command: bool = false,
    /// ⌘ on Apple devices, Ctrl elsewhere.
    mod: bool = false,

    pub const Error = error{ UnknownKey, UnknownModifier };

    pub fn parse(text: []const u8) Error!Chord {
        @setEvalBranchQuota(20_000);
        var chord: Chord = .{ .key = .unknown };
        var rest = text;
        // Leave a final `+` to be the key itself.
        while (std.mem.findScalar(u8, rest, '+')) |plus| {
            if (plus + 1 >= rest.len) break;
            const name = std.mem.trim(u8, rest[0..plus], " ");
            if (is(name, "shift")) chord.shift = true //
            else if (is(name, "ctrl")) chord.control = true //
            else if (is(name, "alt")) chord.alt = true //
            else if (is(name, "meta")) chord.command = true //
            else if (is(name, "mod")) chord.mod = true //
            else return error.UnknownModifier;
            rest = rest[plus + 1 ..];
        }
        const name = std.mem.trim(u8, rest, " ");
        for (shifted) |entry| if (is(name, entry[0])) {
            chord.key = entry[1];
            chord.shift = true;
            return chord;
        };
        chord.key = keyNamed(name) orelse return error.UnknownKey;
        return chord;
    }

    fn matches(chord: Chord, code: Key, mod: Mod, on_apple: bool) bool {
        return code == chord.key and mod.shift() == chord.shift and mod.alt() == chord.alt and
            mod.control() == (chord.control or (chord.mod and !on_apple)) and
            mod.command() == (chord.command or (chord.mod and on_apple));
    }

    fn keyNamed(name: []const u8) ?Key {
        if (name.len == 1 and std.ascii.isDigit(name[0])) return digits[name[0] - '0'];
        const prefixes = [_][]const u8{ "digit", "key" };
        for (prefixes) |prefix| {
            if (name.len == prefix.len + 1 and is(name[0..prefix.len], prefix)) return keyNamed(name[prefix.len..]);
        }
        for (names) |entry| if (is(name, entry[0])) return entry[1];
        const info = @typeInfo(Key).@"enum";
        inline for (info.field_names) |field| if (is(name, field)) return @field(Key, field);
        return null;
    }

    fn is(a: []const u8, b: []const u8) bool {
        return std.ascii.eqlIgnoreCase(a, b);
    }

    const Entry = struct { []const u8, Key };
    const digits = [_]Key{ .zero, .one, .two, .three, .four, .five, .six, .seven, .eight, .nine };
    const names = [_]Entry{
        .{ "esc", .escape },       .{ "arrowup", .up },     .{ "arrowdown", .down },     .{ "arrowleft", .left },
        .{ "arrowright", .right }, .{ "pageup", .page_up }, .{ "pagedown", .page_down }, .{ "-", .minus },
        .{ "=", .equal },          .{ "[", .left_bracket }, .{ "]", .right_bracket },    .{ "\\", .backslash },
        .{ ";", .semicolon },      .{ "'", .apostrophe },   .{ ",", .comma },            .{ ".", .period },
        .{ "/", .slash },          .{ "`", .grave },
    };
    /// Characters that need Shift on a US keyboard, which is the layout DVUI's key codes describe.
    const shifted = [_]Entry{ .{ "?", .slash }, .{ "+", .equal }, .{ "plus", .equal }, .{ ":", .semicolon } };
};

test "chords name their key and modifiers" {
    try std.testing.expectEqual(Chord{ .key = .k, .shift = true }, try Chord.parse("Shift+K"));
    try std.testing.expectEqual(Chord{ .key = .s, .mod = true }, try Chord.parse("mod + s"));
    try std.testing.expectEqual(Chord{ .key = .three, .shift = true }, try Chord.parse("Shift+Digit3"));
    try std.testing.expectEqual(Chord{ .key = .up }, try Chord.parse("ArrowUp"));
    try std.testing.expectEqual(Chord{ .key = .slash, .shift = true }, try Chord.parse("?"));
    try std.testing.expectEqual(Chord{ .key = .equal, .control = true, .shift = true }, try Chord.parse("Ctrl++"));
    try std.testing.expectError(error.UnknownKey, Chord.parse("Shift+Banana"));
    try std.testing.expectError(error.UnknownModifier, Chord.parse("Hyper+K"));
}

test "mod follows the platform, and extra modifiers do not match" {
    const save: Chord = try .parse("Mod+S");
    try std.testing.expect(save.matches(.s, .lcommand, true));
    try std.testing.expect(!save.matches(.s, .lcontrol, true));
    try std.testing.expect(save.matches(.s, .rcontrol, false));
    const plain: Chord = try .parse("S");
    try std.testing.expect(plain.matches(.s, .none, true));
    try std.testing.expect(!plain.matches(.s, .lshift, true));
}
