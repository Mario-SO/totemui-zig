//! The theme that a disabled control paints with.
//!
//! CSS fades a disabled control as a whole. Painting its layers one by one with alpha would let the
//! lower ones show through the upper ones, so a control with overlapping layers mixes each color
//! with the ink behind it instead.
const std = @import("std");
const dvui = @import("dvui");
const theme = @import("../theme.zig");
const disabled_alpha = @import("../kit/control.zig").disabled_alpha;

pub fn tokens(disabled: bool) theme.Theme {
    var result = theme.current().*;
    if (!disabled) return result;
    const ink = result.ink;
    inline for (comptime @typeInfo(theme.Theme).@"struct".field_names) |name| {
        const token = &@field(result, name);
        if (@TypeOf(token.*) == dvui.Color) token.* = ink.lerp(token.*, disabled_alpha);
    }
    return result;
}
