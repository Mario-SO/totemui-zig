//! Items of a list whose keyboard belongs to something else: the field above it, or the button that
//! opened it. Pointing at an item and clicking it never moves the focus.
const dvui = @import("dvui");
const Layer = @import("../parallax.zig").Layer;

pub const Touch = struct {
    /// The pointer moved over it this frame. A list that scrolls under a still pointer does not count.
    moved: bool = false,
    hovered: bool = false,
    clicked: bool = false,
};

/// Handle the pointer over an item, which is any widget that has been registered.
pub fn touch(wd: *dvui.WidgetData, disabled: bool) Touch {
    if (wd.accesskit_node()) |node| if (disabled) {
        dvui.AccessKit.nodeSetDisabled(node);
    } else {
        dvui.AccessKit.nodeAddAction(node, dvui.AccessKit.Action.click);
    };
    var result: Touch = .{};
    if (Layer.decorative()) return result;
    for (dvui.events()) |*event| {
        if (event.evt != .mouse or !dvui.eventMatchSimple(event, wd)) continue;
        const mouse = event.evt.mouse;
        switch (mouse.action) {
            // Whoever has the keyboard keeps it.
            .focus => event.handle(@src(), wd),
            .press => if (mouse.button.pointer()) {
                event.handle(@src(), wd);
                if (disabled) continue;
                dvui.captureMouse(wd, event.num);
                dvui.dragPreStart(mouse.button, mouse.p, .{});
            },
            .motion => if (!mouse.button.touch()) {
                result.moved = !disabled;
            } else if (dvui.captured(wd.id) and dvui.dragging(mouse, null) != null) {
                // A finger that moves scrolls the list instead.
                dvui.captureMouse(null, event.num);
                dvui.dragEnd(mouse.button);
            },
            .release => if (mouse.button.pointer() and dvui.captured(wd.id)) {
                event.handle(@src(), wd);
                dvui.captureMouse(null, event.num);
                dvui.dragEnd(mouse.button);
                result.clicked = !disabled and wd.borderRectScale().r.contains(mouse.p);
            },
            .position => {
                result.hovered = !disabled;
                dvui.cursorSet(if (disabled) .arrow else .hand);
            },
            else => {},
        }
    }
    if (result.moved or result.clicked) dvui.refresh(null, @src(), wd.id);
    return result;
}

/// Keep the keyboard where it is when a click lands between the items. Call it after them.
pub fn keepFocus(wd: *dvui.WidgetData) void {
    if (Layer.decorative()) return;
    for (dvui.events()) |*event| {
        if (event.evt != .mouse or event.evt.mouse.action != .focus) continue;
        if (dvui.eventMatchSimple(event, wd)) event.handle(@src(), wd);
    }
}
