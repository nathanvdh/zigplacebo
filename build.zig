const std = @import("std");

const Build = std.Build;
const LazyPath = Build.LazyPath;

pub const Libplacebo = struct {
    module: *Build.Module,
    artifact: *Build.Step.Compile,
};

fn mesonBuildDir(b: *Build) LazyPath {
    const package_id = if (b.pkg_hash.len == 0) "checkout" else b.pkg_hash;
    const path = b.pathJoin(&.{ "libplacebo", package_id, "meson" });
    return Build.LazyPath.cache_root.path(b, path);
}

fn addMesonBuildStep(b: *Build, source_root: LazyPath) *Build.Step {
    const build_dir = mesonBuildDir(b);
    const setup = b.addSystemCommand(&.{ "meson", "setup", "--reconfigure" });
    setup.addFileArg(build_dir);
    setup.addFileArg(source_root);
    setup.addArgs(&.{
        "-Dtests=false",
        "-Ddemos=false",
        "-Dshaderc=disabled",
    });

    const ninja = b.addSystemCommand(&.{ "ninja", "-C" });
    ninja.addFileArg(build_dir);
    ninja.step.dependOn(&setup.step);
    return &ninja.step;
}

fn addLibplacebo(b: *Build, target: Build.ResolvedTarget, optimize: std.builtin.Optimize, source_root: LazyPath) Libplacebo {
    const build_step = addMesonBuildStep(b, source_root);
    const build_dir = mesonBuildDir(b);
    const generated_headers = build_dir.path(b, "src/include");
    const generated_libs = build_dir.path(b, "src");

    const wrapper = b.addLibrary(.{
        .name = "placebo-zig",
        .linkage = .dynamic,
        .root_module = b.createModule(.{
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        }),
    });
    wrapper.root_module.addLibraryPath(generated_libs);
    wrapper.root_module.addRPath(generated_libs);
    wrapper.root_module.linkSystemLibrary("placebo", .{});
    wrapper.root_module.addIncludePath(source_root.path(b, "src/include"));
    wrapper.root_module.addIncludePath(generated_headers);
    wrapper.root_module.addCSourceFile(.{
        .file = source_root.path(b, "zig/link_anchor.c"),
    });
    wrapper.step.dependOn(build_step);

    const c_header = b.addWriteFiles().add("libplacebo.h",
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
    translate_c.addIncludePath(source_root.path(b, "src/include"));
    translate_c.addIncludePath(generated_headers);
    translate_c.step.dependOn(build_step);

    const module = b.addModule("libplacebo", .{
        .root_source_file = source_root.path(b, "zig/libplacebo.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    module.addImport("libplacebo_c", translate_c.createModule());
    module.linkLibrary(wrapper);
    module.addLibraryPath(generated_libs);
    module.addRPath(generated_libs);
    module.linkSystemLibrary("placebo", .{});

    return .{ .module = module, .artifact = wrapper };
}

pub fn build(b: *Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const libplacebo = addLibplacebo(b, target, optimize, b.path("."));
    b.installArtifact(libplacebo.artifact);
}

pub fn dependency(b: *Build, target: Build.ResolvedTarget, optimize: std.builtin.Optimize) Libplacebo {
    return addLibplacebo(b, target, optimize, b.path("libplacebo"));
}
