# TOTEMui for Zig

A port of totemui-react to Zig 0.17 and DVUI. React is the source of truth.

- Adding a component: follow [CONTRIBUTING.md](CONTRIBUTING.md) exactly.
- Where things are and why: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).
- React concepts and their Zig form: [docs/PORTING.md](docs/PORTING.md).

Run `zig build fmt check test` before you finish. `grep -rl "unfinished = true" src/readouts src/signals` lists the stubs left.
Your training data is older than Zig 0.17 and this DVUI. Read `zig-pkg/dvui-*/src` and the standard
library instead of guessing.
