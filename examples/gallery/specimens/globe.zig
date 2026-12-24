//! Globe: a few cities, with routes between them.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

const globe = totemui.readouts.globe;

/// Madrid, and where its routes lead.
const cities = [_]globe.Blip{
    .{ .id = "mad", .tag = "MAD", .label = "Madrid", .place = .{ .lat = 40.4, .lon = -3.7 }, .tone = .pink },
    .{ .id = "nyc", .tag = "NYC", .label = "New York", .place = .{ .lat = 40.7, .lon = -74 }, .tone = .blue },
    .{ .id = "gru", .tag = "GRU", .label = "São Paulo", .place = .{ .lat = -23.5, .lon = -46.6 }, .tone = .red },
    .{ .id = "nbo", .tag = "NBO", .label = "Nairobi", .place = .{ .lat = -1.3, .lon = 36.8 } },
    .{ .id = "sin", .tag = "SIN", .label = "Singapore", .place = .{ .lat = 1.4, .lon = 103.8 }, .tone = .blue },
};

const routes = routes: {
    var list: [cities.len - 1]globe.Route = undefined;
    for (&list, cities[1..]) |*route, city| route.* = .{ .from = .{ .blip = "mad" }, .to = .{ .blip = city.id } };
    const final = list;
    break :routes final;
};

pub const State = struct {
    projection: globe.Projection = .globe,
    region: ?[]const u8 = null,
    city: ?[]const u8 = "mad",
    /// A flat map has an axis where a globe has a dial.
    om: chrome.Parts(struct { tags: bool = false, coordinates: bool = false, dial: bool = false }) = .{},
    flat: chrome.Parts(struct { tags: bool = false, coordinates: bool = false, axis: bool = false }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    chrome.choices(@src(), "Projection", &state.projection);
    const om: globe.Om = switch (state.projection) {
        .globe => om: {
            chrome.optional(@src(), &state.om);
            const show = state.om.show;
            break :om .{ .tags = show.tags, .coordinates = if (show.coordinates) .on else .off, .dial = show.dial };
        },
        .flat => om: {
            chrome.optional(@src(), &state.flat);
            const show = state.flat.show;
            break :om .{ .tags = show.tags, .coordinates = if (show.coordinates) .on else .off, .axis = show.axis };
        },
    };
    totemui.globe(@src(), .{
        .projection = state.projection,
        .blips = &cities,
        .routes = &routes,
        .selection = &state.city,
        .region_selection = &state.region,
        .drag = true,
        .clock = &shared.clock,
        .size = switch (state.projection) {
            .globe => 184,
            .flat => 256,
        },
        .om = om,
    }, .{});
}
