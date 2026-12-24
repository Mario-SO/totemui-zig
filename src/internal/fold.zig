//! Text without regard to case, for searches. The standard library folds ASCII only.
const std = @import("std");

/// A character in lower case: Greek, Cyrillic and the Latin letters of living languages, with those of
/// Romanian and Vietnamese. Both forms of the small sigma are one letter, and the dotted capital I is
/// an i.
pub fn lower(character: u21) u21 {
    return switch (character) {
        'A'...'Z', 0xC0...0xD6, 0xD8...0xDE => character + 32,
        // Capitals and small letters take turns. Which come first changes at the letters without a pair.
        0x100...0x12F, 0x132...0x137, 0x14A...0x177 => character | 1,
        0x139...0x148, 0x179...0x17E => character + (character & 1),
        0x130 => 'i',
        0x178 => 0xFF,
        0x1A0, 0x1AF => character + 1,
        0x200...0x21F, 0x1E00...0x1E95, 0x1EA0...0x1EFF => character | 1,
        0x386 => 0x3AC,
        0x388...0x38A => character + 37,
        0x38C => 0x3CC,
        0x38E, 0x38F => character + 63,
        0x391...0x3A1, 0x3A3...0x3AB => character + 32,
        0x3C2 => 0x3C3,
        0x400...0x40F => character + 80,
        0x410...0x42F => character + 32,
        0x460...0x481, 0x48A...0x4BF, 0x4D0...0x52F => character | 1,
        0x4C0 => 0x4CF,
        0x4C1...0x4CE => character + (character & 1),
        else => character,
    };
}

/// Whether a string starts with another one, in any case. Text that is not UTF-8 starts with nothing.
pub fn startsWith(string: []const u8, start: []const u8) bool {
    var characters = (std.unicode.Utf8View.init(string) catch return false).iterator();
    var wanted = (std.unicode.Utf8View.init(start) catch return false).iterator();
    while (wanted.nextCodepoint()) |character| {
        if (lower(characters.nextCodepoint() orelse return false) != lower(character)) return false;
    }
    return true;
}

test "capitals become small letters, and everything else stays" {
    const pairs = [_][2][]const u8{
        .{ "AZ", "az" },
        .{ "ÀÖØÞ", "àöøþ" },
        .{ "ĀĂĮ", "āăį" },
        .{ "ĲĴĶ", "ĳĵķ" },
        .{ "ĹĻĽĿŁŃŅŇ", "ĺļľŀłńņň" },
        .{ "ŊŌŒŠŶ", "ŋōœšŷ" },
        .{ "ŸŹŻŽ", "ÿźżž" },
        .{ "ȘȚƠƯẠỆỸẀ", "șțơưạệỹẁ" },
        .{ "ΆΈΉΊΌΎΏ", "άέήίόύώ" },
        .{ "ΑΡΣΩΪΫ", "αρσωϊϋ" },
        .{ "ЀЏАЯ", "ѐџая" },
        .{ "ѠҀҊҾӀӁӍӐԮ", "ѡҁҋҿӏӂӎӑԯ" },
    };
    for (pairs) |pair| {
        var capitals = std.unicode.Utf8View.initUnchecked(pair[0]).iterator();
        var small = std.unicode.Utf8View.initUnchecked(pair[1]).iterator();
        while (capitals.nextCodepoint()) |capital| {
            const letter = small.nextCodepoint().?;
            try std.testing.expectEqual(letter, lower(capital));
            try std.testing.expectEqual(letter, lower(letter));
        }
        try std.testing.expectEqual(null, small.nextCodepoint());
    }
    // Not letters, or small ones without a pair.
    for ([_]u21{ '1', 0xD7, 0xDF, 0xF7, 0x131, 0x138, 0x149, 0x17F, 0x3A2, 0x482, 0x65E5 }) |character| {
        try std.testing.expectEqual(character, lower(character));
    }
}

test "a start in another case, letter by letter" {
    try std.testing.expect(startsWith("ŁÓDŹ", "łó"));
    try std.testing.expect(startsWith("beta", "BE"));
    try std.testing.expect(startsWith("beta", ""));
    try std.testing.expect(!startsWith("Ł", "łó"));
    try std.testing.expect(!startsWith("L", "ł"));
}
