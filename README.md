# TOTEMui for Zig

Pixel-sharp instruments for native apps: faders, meters, scopes and the small readouts around them.
Written in Zig on top of [DVUI](https://github.com/david-vanderson/dvui), for macOS, Linux and Windows.

**[TOTEMui](https://github.com/iltimasd/totemui) is the work of Iltimas Doha**, who created the
concept, design and components for Svelte 5. This is an unofficial port of
[totemui-react](https://github.com/Mario-SO/totemui-react).

![The fader's specimen in the gallery, with all of its optional parts](docs/media/fader.png)

## Quickstart

You need Zig 0.17. The first build downloads DVUI and, on Linux, what SDL needs. If a server does not
answer, run it again.

On Linux the build may stop with `unable to unpack tarball` at `libdecor-0.2.5.tar.gz`: GitLab sometimes
serves that file as bzip2, which Zig cannot read under this name. Unpack it yourself and build again:

```sh
curl -L https://gitlab.freedesktop.org/libdecor/libdecor/-/archive/0.2.5/libdecor-0.2.5.tar.gz -o libdecor.tar
tar -xf libdecor.tar && zig fetch ./libdecor-0.2.5
```

```sh
zig fetch --save=totemui git+https://github.com/Mario-SO/totemui-zig
```

```zig
// build.zig
const totemui = b.dependency("totemui", .{ .target = target, .optimize = optimize });
exe.root_module.addImport("totemui", totemui.module("totemui"));
```

```zig
// src/main.zig
const std = @import("std");
const totemui = @import("totemui");
const dvui = totemui.dvui;

pub const dvui_app: dvui.App = .{
    .config = .{ .options = .{ .size = .{ .w = 400, .h = 200 }, .title = "Gain", .app = "gain", .org = "com.example" } },
    .initFn = init,
    .frameFn = frame,
};
pub const main = dvui.App.main;
pub const panic = dvui.App.panic;
pub const std_options: std.Options = .{ .logFn = dvui.App.logFn };

var gain: f64 = 70;

fn init(_: *dvui.Window) !void {
    totemui.theme.install();
}

fn frame() !dvui.App.Result {
    const result = totemui.fader(@src(), .{
        .label = "GAIN",
        .value = &gain,
        .om = .{ .label = .on, .value = .on, .scale = .on },
    }, .{});
    if (result.commit) |commit| std.log.info("settled on {d}", .{commit.value});
    return .ok;
}
```

Take DVUI from `totemui.dvui`. A second copy in your build would have a window of its own.

## How it works

Every component is a function that draws one frame: the call site, its `Props`, and the usual
`dvui.Options` for placement, tags and accessibility.

- **Signals** take input. They write to the pointer you give them and return what happened: `changed`
  while a value moves, `commit` once when an edit settles, with its source.
- **Readouts** show a value. Most return nothing. `alert` and `table`, which people can act on, return
  what happened, and `panel` and `dialog` return a container to draw into until its `deinit`.
- **Optionally maximal.** `om` turns on the parts around a component. A part is `.off`, `.on`, a
  configured readout (`.{ .with = ... }`), or your own drawing (`.{ .custom = ... }`).
- **Regions.** `above`, `leading`, `trailing` and `below` draw your content around a component and
  receive its live reading.
- **Values that nothing else owns** can live with the widget: `totemui.local(@src(), f64, 70)`.
- **Ids are borrowed.** A choice, such as the `value` of a `dropdown` or the `selected` of a `table`, is
  the id of an item, and picking one points your value at the slice you passed in `options` or `rows`.
  Ids must therefore outlive the frame: use literals or memory of your own, not the frame's arena. Within
  one list they must be unique.

The namespaces hold the types: `totemui.signals.fader.Props`, `totemui.readouts.meter.Fill`. For
components of your own, `totemui.kit` has the layout, painter, text and focusable control that these
are made of.

## Commands

| Command | |
| --- | --- |
| `zig build gallery` | Run the gallery |
| `zig build test` | Unit and interaction tests, without a display |
| `zig build check` | Compile everything and check the formatting |
| `zig build fmt` | Format |
| `zig build screenshot -- fader fader.png` | Save a specimen or a view at 2x |

Options: `-Dbackend` selects DVUI's backend (`sdl3` by default) and `-Daccesskit=static` includes
support for screen readers. Both exist on the dependency too.

## More

- [Architecture](docs/ARCHITECTURE.md)
- [From React to Zig](docs/PORTING.md)
- [Contributing](CONTRIBUTING.md)

`globe` draws its land and borders from [Natural Earth](https://www.naturalearthdata.com/), which is in the
public domain, at one degree of detail.

MIT licensed. The fonts are under the SIL Open Font License.
