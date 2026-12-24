# Changelog

## Unreleased

- The foundation: theme, clock, shortcuts, parallax, the painter and the layout.
- All 61 components of totemui-react: 21 signals and 40 readouts.
- `globe`: a pixel globe or flat map with blips, great-circle routes, countries to pick and a dial to turn
  through them. `totemui.countries` lists the ISO codes it knows, and `LatLon` is a place.
- The gallery's catalog, and the screenshot tool.
- The gallery opens on the panel of the React demo, over its three consoles.
- Four templates in the gallery, each with its source: Monitor, Synth, Agent and Launch. The synth plays
  through SDL3.
- Wrapping rows can `hug` their content.

Changed:

- The name of a blip that can be picked on a `scope` contains the tag that shows, for speech control.
- The building blocks are one namespace: `totemui.kit.layout`, `pixels`, `text`, `art` and `control`. The five
  names at the top level are gone.
- `kit.layout.Init` takes an `id`, for a container that keeps its children's state under another parent.

Fixed:

- An open `Dropdown` keeps its highlight on the same option when the options change, instead of crashing or
  picking another one.
- Rows, tabs, options and cells take their ids from your items, so the focus stays with an item when a list is
  sorted or changes.
- A `StepGrid` whose pattern changes its shape during a stroke drops the stroke.
- Turning a region of a component on or off no longer costs its core the focus or a drag.
- `CommandMenu` keeps the highlight when text and arrow keys arrive in the same frame.
- A `Fader` that is disabled during an edit restores the value instead of committing it.
- The `above` and `leading` regions of a `TextInput` receive its real status.
- Every control on a decorative `layer` ignores the pointer, also text fields, lists and logs. Their scroll
  bars are not drawn there.
- `Dropdown` and `CommandMenu` ignore case in Latin, Greek and Cyrillic when they search.
