const std = @import("std");

const Build = std.Build;

pub fn addLibplaceboModule(
    b: *Build,
    target: Build.ResolvedTarget,
    optimize: std.builtin.Optimize,
    source_root: []const u8,
) *Build.Module {
    const headers = b.addWriteFiles();
    const c_header = headers.add("libplacebo.h",
        \\#include <libplacebo/log.h>
        \\#include <libplacebo/opengl.h>
        \\#include <libplacebo/swapchain.h>
        \\static inline pl_log peek_pl_log_create(int api_ver, const struct pl_log_params *params) {
        \\    return pl_log_create(api_ver, params);
        \\}
    );

    const translate_c = b.addTranslateC(.{
        .root_source_file = c_header,
        .target = target,
        .optimize = optimize,
    });
    translate_c.addIncludePath(b.path(b.pathJoin(&.{ source_root, "src/include" })));
    translate_c.addIncludePath(b.path(b.pathJoin(&.{ source_root, "build/src/include" })));

    const module = b.addModule("libplacebo", .{
        .root_source_file = b.path(b.pathJoin(&.{ source_root, "zig/libplacebo.zig" })),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    module.addImport("libplacebo_c", translate_c.createModule());
    module.addLibraryPath(b.path(b.pathJoin(&.{ source_root, "build/src" })));
    module.addRPath(b.path(b.pathJoin(&.{ source_root, "build/src" })));
    module.linkSystemLibrary("placebo", .{});
    return module;
}

pub fn addBuildStep(b: *Build, source_root: []const u8) *Build.Step {
    const source_path = if (source_root.len == 0) "." else source_root;
    const setup = b.addSystemCommand(&.{
        "meson",
        "setup",
        "--reconfigure",
        b.pathJoin(&.{ source_path, "build" }),
        source_path,
        "-Dtests=false",
        "-Ddemos=false",
        "-Dshaderc=disabled",
    });
    const ninja = b.addSystemCommand(&.{
        "ninja",
        "-C",
        b.pathJoin(&.{ source_path, "build" }),
    });
    ninja.step.dependOn(&setup.step);
    return &ninja.step;
}

pub fn build(b: *Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    _ = addLibplaceboModule(b, target, optimize, ".");
    b.getInstallStep().dependOn(addBuildStep(b, "."));
}
