//! How a message's level looks and reads.
const types = @import("../types.zig");

pub const LogLevel = enum {
    info,
    good,
    warn,
    @"error",

    pub fn tone(level: LogLevel) types.Tone {
        return switch (level) {
            .info => .blue,
            .good => .green,
            .warn => .pink,
            .@"error" => .red,
        };
    }

    pub fn word(level: LogLevel) []const u8 {
        return switch (level) {
            .info => "INF",
            .good => "OK",
            .warn => "WRN",
            .@"error" => "ERR",
        };
    }
};
