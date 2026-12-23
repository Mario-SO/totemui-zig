//! What assistive technology hears beyond a role and a name.
//!
//! Every function does nothing when DVUI was built without AccessKit.
const dvui = @import("dvui");
const types = @import("../types.zig");

const AccessKit = dvui.AccessKit;

pub const Range = struct {
    value: f64,
    min: f64,
    max: f64,
    step: ?f64 = null,
    orientation: types.Orientation = .horizontal,
    /// Whether assistive technology may set the value. The control then receives it as text.
    editable: bool = false,
};

pub fn range(wd: *const dvui.WidgetData, info: Range) void {
    const node = wd.accesskit_node() orelse return;
    AccessKit.nodeSetNumericValue(node, info.value);
    AccessKit.nodeSetMinNumericValue(node, info.min);
    AccessKit.nodeSetMaxNumericValue(node, info.max);
    if (info.step) |step| AccessKit.nodeSetNumericValueStep(node, step);
    AccessKit.nodeSetOrientation(node, switch (info.orientation) {
        .horizontal => AccessKit.Orientation.horizontal,
        .vertical => AccessKit.Orientation.vertical,
    });
    if (info.editable) AccessKit.nodeAddAction(node, AccessKit.Action.set_value);
}

/// A key that works while the control has focus.
pub fn shortcut(wd: *const dvui.WidgetData, key: []const u8) void {
    const node = wd.accesskit_node() orelse return;
    AccessKit.nodeSetKeyboardShortcutWithLength(node, key.ptr, key.len);
}

/// Read out what changes inside a widget: once the user pauses, or right away if it is urgent.
pub fn announce(wd: *const dvui.WidgetData, urgent: bool) void {
    const node = wd.accesskit_node() orelse return;
    AccessKit.nodeSetLive(node, if (urgent) AccessKit.Live.assertive else AccessKit.Live.polite);
}

pub fn toggled(wd: *const dvui.WidgetData, on: bool) void {
    const node = wd.accesskit_node() orelse return;
    AccessKit.nodeSetToggled(node, if (on) AccessKit.Toggled.ak_true else AccessKit.Toggled.ak_false);
}

/// The value in words, where the bare number says too little: "24 of 60 seconds".
pub fn valueText(wd: *const dvui.WidgetData, words: []const u8) void {
    const node = wd.accesskit_node() orelse return;
    AccessKit.nodeSetValueWithLength(node, words.ptr, words.len);
}

/// Whether an item of a list, a tree or a row of tabs is the chosen one.
pub fn selected(wd: *const dvui.WidgetData, on: bool) void {
    const node = wd.accesskit_node() orelse return;
    AccessKit.nodeSetSelected(node, on);
}

/// Whether what the widget opens is open.
pub fn expanded(wd: *const dvui.WidgetData, on: bool) void {
    const node = wd.accesskit_node() orelse return;
    AccessKit.nodeSetExpanded(node, on);
}

/// Where an item is among its siblings, counted from zero, and how deep in a tree, from one.
pub fn place(wd: *const dvui.WidgetData, index: usize, count: usize, level: usize) void {
    const node = wd.accesskit_node() orelse return;
    AccessKit.nodeSetPositionInSet(node, index);
    AccessKit.nodeSetSizeOfSet(node, count);
    AccessKit.nodeSetLevel(node, level);
}
