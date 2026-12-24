//! An app that uses the library as the README says. CI builds it, so that the quickstart keeps
//! working and the package keeps what an app needs from it.
const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const exe = b.addExecutable(.{
        .name = "consumer",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const totemui = b.dependency("totemui", .{ .target = target, .optimize = optimize });
    exe.root_module.addImport("totemui", totemui.module("totemui"));
    b.installArtifact(exe);
}
