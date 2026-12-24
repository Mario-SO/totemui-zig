const std = @import("std");
const dvui = @import("dvui");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const backend = b.option(dvui.Backend, "backend", "DVUI backend (default: sdl3)") orelse .sdl3;
    const accesskit = b.option(dvui.AccesskitOptions, "accesskit", "Support for assistive technology (default: off)") orelse .off;

    // The library. DVUI comes along as `totemui.dvui`, and as a module for hosts that need its
    // backend directly.
    const base: Base = .{ .b = b, .target = target, .optimize = optimize };
    const library = base.library(b.addModule("totemui", base.options("src/root.zig")), backend, accesskit);
    b.modules.put(b.graph.arena, "dvui", library.import_table.get("dvui").?) catch @panic("OOM");

    // Tests run against DVUI's testing backend, which needs no display.
    const headless = base.library(b.createModule(base.options("src/root.zig")), .testing, .off);
    const test_filters = b.option([]const []const u8, "test-filter", "Run only the tests whose name contains this") orelse &.{};
    const unit_tests = b.addTest(.{ .name = "unit", .root_module = headless, .filters = test_filters });
    const interaction = b.createModule(base.options("tests/all.zig"));
    interaction.addImport("totemui", headless);
    const gallery_headless = base.gallery(headless);
    interaction.addImport("gallery", gallery_headless);
    const interaction_tests = b.addTest(.{ .name = "interaction", .root_module = interaction, .filters = test_filters });
    const gallery_tests = b.addTest(.{ .name = "gallery", .root_module = gallery_headless, .filters = test_filters });

    const test_step = b.step("test", "Run the unit and interaction tests");
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);
    test_step.dependOn(&b.addRunArtifact(interaction_tests).step);
    test_step.dependOn(&b.addRunArtifact(gallery_tests).step);

    // The gallery, and a tool that saves pictures of it.
    const gallery_module = base.gallery(library);
    const gallery_app = b.createModule(base.options("examples/gallery/main.zig"));
    gallery_app.addImport("totemui", library);
    gallery_app.addImport("gallery", gallery_module);
    const gallery = b.addExecutable(.{ .name = "totemui-gallery", .root_module = gallery_app });
    const run_gallery = b.addRunArtifact(gallery);
    run_gallery.addPassthruArgs();
    b.step("gallery", "Run the component gallery").dependOn(&run_gallery.step);
    b.installArtifact(gallery);

    const screenshot = base.screenshot(library, gallery_module);
    const run_screenshot = b.addRunArtifact(screenshot);
    run_screenshot.addPassthruArgs();
    b.step("screenshot", "Save a view or a specimen: zig build screenshot -- fader fader.png").dependOn(&run_screenshot.step);

    const paths = &.{ "build.zig", "build.zig.zon", "examples", "src", "tests", "tools" };
    // Building the consumer unpacks the dependencies there, and they have a style of their own.
    const exclude_paths = b.pathList(&.{"tests/consumer/zig-pkg"});
    const fmt = b.addFmt(.{ .paths = b.pathList(paths), .exclude_paths = exclude_paths });
    b.step("fmt", "Format the source").dependOn(&fmt.step);
    const fmt_check = b.addFmt(.{ .paths = b.pathList(paths), .exclude_paths = exclude_paths, .check = true });

    const check = b.step("check", "Compile everything and check the formatting, without running anything");
    check.dependOn(&fmt_check.step);
    check.dependOn(&unit_tests.step);
    check.dependOn(&interaction_tests.step);
    check.dependOn(&gallery_tests.step);
    check.dependOn(&gallery.step);
    // The tool hides its window through SDL.
    if (backend == .sdl3) check.dependOn(&screenshot.step);
}

const Base = struct {
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,

    fn options(base: Base, root: []const u8) std.Build.Module.CreateOptions {
        return .{
            .root_source_file = base.b.path(root),
            .target = base.target,
            .optimize = base.optimize,
        };
    }

    fn library(base: Base, module: *std.Build.Module, backend: dvui.Backend, accesskit: dvui.AccesskitOptions) *std.Build.Module {
        const dependency = base.b.dependency("dvui", .{
            .target = base.target,
            .optimize = base.optimize,
            .backend = backend,
            .accesskit = accesskit,
        });
        // With a custom backend the host links its own, through `dvui.linkBackend`.
        const name = if (backend == .custom) "dvui" else base.b.fmt("dvui_{t}", .{backend});
        module.addImport("dvui", dependency.module(name));
        return module;
    }

    fn screenshot(base: Base, totemui: *std.Build.Module, gallery_module: *std.Build.Module) *std.Build.Step.Compile {
        const module = base.b.createModule(base.options("tools/screenshot.zig"));
        module.addImport("totemui", totemui);
        module.addImport("gallery", gallery_module);
        return base.b.addExecutable(.{ .name = "totemui-screenshot", .root_module = module });
    }

    fn gallery(base: Base, totemui: *std.Build.Module) *std.Build.Module {
        const module = base.b.createModule(base.options("examples/gallery/root.zig"));
        module.addImport("totemui", totemui);
        return module;
    }
};
