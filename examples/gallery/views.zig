//! The pages of the gallery besides the catalog. Each owns a directory with a `root.zig` that has
//! `State`, a struct with defaults, and `draw(state, shared)`.
const std = @import("std");
const Shared = @import("shared.zig").Shared;

const consoles = @import("consoles/root.zig");
const home = @import("home/root.zig");
const instrument = @import("instrument/root.zig");
const parallax = @import("parallax/root.zig");
const recipes = @import("recipes/root.zig");
const templates = @import("templates/root.zig");

pub const View = enum {
    home,
    catalog,
    recipes,
    templates,
    parallax,
    instrument,
    consoles,

    pub fn title(view: View) []const u8 {
        return switch (view) {
            .home => "HOME",
            .catalog => "CATALOG",
            .recipes => "RECIPES",
            .templates => "TEMPLATES",
            .parallax => "PARALLAX",
            .instrument => "INSTRUMENT",
            .consoles => "CONSOLES",
        };
    }
};

pub const States = struct {
    home: home.State = .{},
    recipes: recipes.State = .{},
    templates: templates.State = .{},
    parallax: parallax.State = .{},
    instrument: instrument.State = .{},
    consoles: consoles.State = .{},
};

/// Draw any view but the catalog, which needs the rest of the app.
pub fn draw(view: View, states: *States, shared: *Shared) void {
    switch (view) {
        .home => home.draw(&states.home, &states.consoles, shared),
        .catalog => unreachable,
        .recipes => recipes.draw(&states.recipes, shared),
        .templates => templates.draw(&states.templates, shared),
        .parallax => parallax.draw(&states.parallax, shared),
        .instrument => instrument.draw(&states.instrument, shared),
        .consoles => consoles.draw(&states.consoles, shared),
    }
}

test "every view but the catalog has a state" {
    inline for (@typeInfo(View).@"enum".field_names) |name| {
        try std.testing.expectEqual(!std.mem.eql(u8, name, "catalog"), @hasField(States, name));
    }
}
