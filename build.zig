const std = @import("std");

const Build = std.Build;
const LazyPath = Build.LazyPath;
const Package = @import("build.zig.zon");

pub const Libplacebo = struct {
    module: *Build.Module,
    artifact: *Build.Step.Compile,
    public_config: LazyPath,
    options: Options,
};

const Feature = enum { auto, enabled, disabled };

const Options = struct {
    opengl: bool,
    gl_proc_addr: bool,
    vulkan: bool,
    vk_proc_addr: bool,
    d3d11: bool,
    shaderc: bool,
    glslang: bool,
    lcms: bool,
    dovi: bool,
    libdovi: bool,
    xxhash: bool,
    unwind: bool,
    debug_abort: bool,
    python: []const u8,
    vulkan_registry: []const u8,
    vulkan_sdk: []const u8,
};

fn pkgConfigFound(b: *Build, name: []const u8, min_version: ?[]const u8) bool {
    const pkg_config = b.findProgram(.{ .names = &.{"pkg-config"} }) orelse return false;
    const result = if (min_version) |version|
        b.runFallible(&.{ pkg_config, b.fmt("--atleast-version={s}", .{version}), name }, .{ .stderr_behavior = .ignore })
    else
        b.runFallible(&.{ pkg_config, "--exists", name }, .{ .stderr_behavior = .ignore });
    return result == .success;
}

fn resolveFeature(requested: Feature, detected: bool) bool {
    return switch (requested) {
        .enabled => true,
        .disabled => false,
        .auto => detected,
    };
}

fn options(b: *Build, target: Build.ResolvedTarget) Options {
    const t = target.result;
    const opengl_req = b.option(Feature, "opengl", "OpenGL backend: auto, enabled, or disabled") orelse .auto;
    const vulkan_req = b.option(Feature, "vulkan", "Vulkan backend: auto, enabled, or disabled") orelse .auto;
    const gl_proc_req = b.option(Feature, "gl-proc-addr", "Built-in OpenGL loader: auto, enabled, or disabled") orelse .auto;
    const vk_proc_req = b.option(Feature, "vk-proc-addr", "Direct Vulkan loader linking: auto, enabled, or disabled") orelse .auto;
    const d3d11_req = b.option(Feature, "d3d11", "Direct3D 11 backend: auto, enabled, or disabled") orelse .auto;
    const shaderc_req = b.option(Feature, "shaderc", "shaderc GLSL compiler: auto, enabled, or disabled") orelse .auto;
    const glslang_req = b.option(Feature, "glslang", "glslang GLSL compiler: auto, enabled, or disabled") orelse .auto;
    const lcms_req = b.option(Feature, "lcms", "LittleCMS support: auto, enabled, or disabled") orelse .auto;
    const libdovi_req = b.option(Feature, "libdovi", "libdovi support: auto, enabled, or disabled") orelse .auto;
    const xxhash_req = b.option(Feature, "xxhash", "libxxhash support: auto, enabled, or disabled") orelse .auto;
    const unwind_req = b.option(Feature, "unwind", "libunwind stack traces: auto, enabled, or disabled") orelse .auto;
    const dovi_req = b.option(Feature, "dovi", "Dolby Vision reshaping: auto, enabled, or disabled") orelse .auto;
    const opengl = resolveFeature(opengl_req, true);
    const vulkan = resolveFeature(vulkan_req, true); // Vulkan-Headers are vendored with this package.
    const gl_loader_available = t.os.tag == .windows or t.os.tag.isDarwin() or t.os.tag == .freebsd or t.os.tag == .openbsd or t.os.tag == .netbsd or t.os.tag == .dragonfly or t.os.tag == .linux;
    const gl_proc_addr = opengl and resolveFeature(gl_proc_req, gl_loader_available);
    const vk_loader_available = pkgConfigFound(b, "vulkan", null);
    const vk_proc_addr = vulkan and resolveFeature(vk_proc_req, vk_loader_available);
    const shaderc = resolveFeature(shaderc_req, pkgConfigFound(b, "shaderc", "2019.1"));
    const glslang = resolveFeature(glslang_req, !shaderc and pkgConfigFound(b, "glslang", null));
    const dovi = resolveFeature(dovi_req, true);
    const libdovi = resolveFeature(libdovi_req, dovi and pkgConfigFound(b, "dovi", "1.6.7"));
    const lcms = resolveFeature(lcms_req, pkgConfigFound(b, "lcms2", "2.9"));
    const xxhash = resolveFeature(xxhash_req, pkgConfigFound(b, "libxxhash", null));
    const unwind = resolveFeature(unwind_req, pkgConfigFound(b, "libunwind", null));
    const d3d11_available = t.os.tag == .windows and pkgConfigFound(b, "spirv-cross-c-shared", "0.29.0");
    if (shaderc_req == .enabled and !pkgConfigFound(b, "shaderc", "2019.1")) @panic("shaderc >= 2019.1 was requested but pkg-config could not find it");
    if (glslang_req == .enabled and !pkgConfigFound(b, "glslang", null)) @panic("glslang was requested but pkg-config could not find it");
    if (lcms_req == .enabled and !pkgConfigFound(b, "lcms2", "2.9")) @panic("lcms2 >= 2.9 was requested but pkg-config could not find it");
    if (libdovi_req == .enabled and (!dovi or !pkgConfigFound(b, "dovi", "1.6.7"))) @panic("libdovi requires Dolby Vision support and dovi >= 1.6.7");
    if (xxhash_req == .enabled and !pkgConfigFound(b, "libxxhash", null)) @panic("libxxhash was requested but pkg-config could not find it");
    if (unwind_req == .enabled and !pkgConfigFound(b, "libunwind", null)) @panic("libunwind was requested but pkg-config could not find it");
    if (d3d11_req == .enabled and t.os.tag != .windows) @panic("-Dd3d11=enabled is only supported for Windows targets");
    if (d3d11_req == .enabled and !d3d11_available) @panic("D3D11 requires spirv-cross-c-shared >= 0.29.0");
    if (vk_proc_req == .enabled and !vk_loader_available) @panic("direct Vulkan loader linking was requested but pkg-config could not find Vulkan");
    if (gl_proc_req == .enabled and !gl_loader_available) @panic("the built-in OpenGL loader requires a platform dynamic loader");
    return .{
        .opengl = opengl,
        .gl_proc_addr = gl_proc_addr,
        .vulkan = vulkan,
        .vk_proc_addr = vk_proc_addr,
        .d3d11 = resolveFeature(d3d11_req, d3d11_available),
        .shaderc = shaderc,
        .glslang = glslang,
        .lcms = lcms,
        .dovi = dovi,
        .libdovi = libdovi,
        .xxhash = xxhash,
        .unwind = unwind,
        .debug_abort = b.option(bool, "debug-abort", "Abort on most runtime errors") orelse false,
        .python = b.option([]const u8, "python", "Python interpreter for the bundled source generators") orelse "python3",
        .vulkan_registry = b.option([]const u8, "vulkan-registry", "Override the bundled Vulkan registry XML path") orelse "",
        .vulkan_sdk = b.option([]const u8, "vulkan-sdk", "Vulkan SDK directory for glslang library lookup") orelse "",
    };
}

fn pyPath() []const u8 {
    return "3rdparty/jinja/src" ++ [_]u8{std.fs.path.delimiter} ++
        "3rdparty/markupsafe/src" ++ [_]u8{std.fs.path.delimiter} ++ "3rdparty/glad";
}

fn pythonCommand(b: *Build, root: LazyPath, python: []const u8, script: []const u8) *Build.Step.Run {
    const run = b.addSystemCommand(&.{python});
    run.setCwd(root);
    run.setEnvironmentVariable("PYTHONPATH", pyPath());
    run.setEnvironmentVariable("PYTHONDONTWRITEBYTECODE", "1");
    run.addFileArg(root.path(b, script));
    return run;
}

fn addPythonTemplateInputs(b: *Build, root: LazyPath, run: *Build.Step.Run) void {
    for ([_][]const u8{
        "3rdparty/jinja/src/jinja2/__init__.py",   "3rdparty/jinja/src/jinja2/_identifier.py",       "3rdparty/jinja/src/jinja2/async_utils.py",
        "3rdparty/jinja/src/jinja2/bccache.py",    "3rdparty/jinja/src/jinja2/compiler.py",          "3rdparty/jinja/src/jinja2/constants.py",
        "3rdparty/jinja/src/jinja2/debug.py",      "3rdparty/jinja/src/jinja2/defaults.py",          "3rdparty/jinja/src/jinja2/environment.py",
        "3rdparty/jinja/src/jinja2/exceptions.py", "3rdparty/jinja/src/jinja2/ext.py",               "3rdparty/jinja/src/jinja2/filters.py",
        "3rdparty/jinja/src/jinja2/idtracking.py", "3rdparty/jinja/src/jinja2/lexer.py",             "3rdparty/jinja/src/jinja2/loaders.py",
        "3rdparty/jinja/src/jinja2/meta.py",       "3rdparty/jinja/src/jinja2/nativetypes.py",       "3rdparty/jinja/src/jinja2/nodes.py",
        "3rdparty/jinja/src/jinja2/optimizer.py",  "3rdparty/jinja/src/jinja2/parser.py",            "3rdparty/jinja/src/jinja2/runtime.py",
        "3rdparty/jinja/src/jinja2/sandbox.py",    "3rdparty/jinja/src/jinja2/tests.py",             "3rdparty/jinja/src/jinja2/utils.py",
        "3rdparty/jinja/src/jinja2/visitor.py",    "3rdparty/markupsafe/src/markupsafe/__init__.py", "3rdparty/markupsafe/src/markupsafe/_native.py",
    }) |dep| run.addFileInput(root.path(b, dep));
}

fn addGlslPreprocessor(b: *Build, root: LazyPath, python: []const u8, source: []const u8, output: []const u8) LazyPath {
    const run = pythonCommand(b, root, python, "tools/glsl_preproc/main.py");
    for ([_][]const u8{
        "tools/glsl_preproc/macros.py",
        "tools/glsl_preproc/statement.py",
        "tools/glsl_preproc/templates.py",
        "tools/glsl_preproc/variables.py",
        "tools/glsl_preproc/templates/call.c.j2",
        "tools/glsl_preproc/templates/function.c.j2",
        "tools/glsl_preproc/templates/glsl_block.c.j2",
        "tools/glsl_preproc/templates/struct.c.j2",
    }) |dep| run.addFileInput(root.path(b, dep));
    addPythonTemplateInputs(b, root, run);
    run.addFileArg(root.path(b, source));
    return run.addOutputFileArg(output);
}

fn addGlad(b: *Build, root: LazyPath, python: []const u8, gl_proc_addr: bool) LazyPath {
    const run = b.addSystemCommand(&.{ python, "-m", "glad" });
    run.setCwd(root.path(b, "3rdparty/glad/glad/files"));
    run.setEnvironmentVariable("PYTHONPATH", "../.." ++ [_]u8{std.fs.path.delimiter} ++ "../../../jinja/src" ++ [_]u8{std.fs.path.delimiter} ++ "../../../markupsafe/src");
    run.setEnvironmentVariable("PYTHONDONTWRITEBYTECODE", "1");
    for ([_][]const u8{
        "3rdparty/glad/glad/__init__.py",                           "3rdparty/glad/glad/__main__.py",                            "3rdparty/glad/glad/config.py",
        "3rdparty/glad/glad/files/__init__.py",                     "3rdparty/glad/glad/generator/__init__.py",                  "3rdparty/glad/glad/generator/c/__init__.py",
        "3rdparty/glad/glad/generator/rust/__init__.py",            "3rdparty/glad/glad/generator/util.py",                      "3rdparty/glad/glad/opener.py",
        "3rdparty/glad/glad/parse.py",                              "3rdparty/glad/glad/plugin.py",                              "3rdparty/glad/glad/sink.py",
        "3rdparty/glad/glad/specification.py",                      "3rdparty/glad/glad/util.py",                                "3rdparty/glad/glad/files/gl.xml",
        "3rdparty/glad/glad/files/egl.xml",                         "3rdparty/glad/glad/files/khrplatform.h",                    "3rdparty/glad/glad/files/eglplatform.h",
        "3rdparty/glad/glad/generator/c/templates/base_template.c", "3rdparty/glad/glad/generator/c/templates/base_template.h",  "3rdparty/glad/glad/generator/c/templates/egl.c",
        "3rdparty/glad/glad/generator/c/templates/egl.h",           "3rdparty/glad/glad/generator/c/templates/gl.c",             "3rdparty/glad/glad/generator/c/templates/gl.h",
        "3rdparty/glad/glad/generator/c/templates/glx.c",           "3rdparty/glad/glad/generator/c/templates/glx.h",            "3rdparty/glad/glad/generator/c/templates/header_only.h",
        "3rdparty/glad/glad/generator/c/templates/impl_util.c",     "3rdparty/glad/glad/generator/c/templates/loader/egl.c",     "3rdparty/glad/glad/generator/c/templates/loader/egl.h",
        "3rdparty/glad/glad/generator/c/templates/loader/gl.c",     "3rdparty/glad/glad/generator/c/templates/loader/gl.h",      "3rdparty/glad/glad/generator/c/templates/loader/gles1.c",
        "3rdparty/glad/glad/generator/c/templates/loader/gles1.h",  "3rdparty/glad/glad/generator/c/templates/loader/gles2.c",   "3rdparty/glad/glad/generator/c/templates/loader/gles2.h",
        "3rdparty/glad/glad/generator/c/templates/loader/glsc2.c",  "3rdparty/glad/glad/generator/c/templates/loader/glsc2.h",   "3rdparty/glad/glad/generator/c/templates/loader/glx.c",
        "3rdparty/glad/glad/generator/c/templates/loader/glx.h",    "3rdparty/glad/glad/generator/c/templates/loader/library.c", "3rdparty/glad/glad/generator/c/templates/loader/vulkan.c",
        "3rdparty/glad/glad/generator/c/templates/loader/vulkan.h", "3rdparty/glad/glad/generator/c/templates/loader/wgl.c",     "3rdparty/glad/glad/generator/c/templates/loader/wgl.h",
        "3rdparty/glad/glad/generator/c/templates/platform.h",      "3rdparty/glad/glad/generator/c/templates/template_utils.h", "3rdparty/glad/glad/generator/c/templates/vk.c",
        "3rdparty/glad/glad/generator/c/templates/vk.h",            "3rdparty/glad/glad/generator/c/templates/wgl.c",            "3rdparty/glad/glad/generator/c/templates/wgl.h",
    }) |dep| run.addFileInput(root.path(b, dep));
    addPythonTemplateInputs(b, root, run);
    const extensions = [_][]const u8{
        "GL_AMD_pinned_memory",              "GL_ARB_buffer_storage",               "GL_ARB_compute_shader",                  "GL_ARB_framebuffer_object",
        "GL_ARB_get_program_binary",         "GL_ARB_invalidate_subdata",           "GL_ARB_pixel_buffer_object",             "GL_ARB_program_interface_query",
        "GL_ARB_shader_image_load_store",    "GL_ARB_shader_storage_buffer_object", "GL_ARB_sync",                            "GL_ARB_texture_float",
        "GL_ARB_texture_gather",             "GL_ARB_texture_rg",                   "GL_ARB_texture_storage",                 "GL_ARB_timer_query",
        "GL_ARB_uniform_buffer_object",      "GL_ARB_vertex_array_object",          "GL_ARB_half_float_pixel",                "GL_EXT_EGL_image_storage",
        "GL_EXT_color_buffer_float",         "GL_EXT_disjoint_timer_query",         "GL_EXT_texture3D",                       "GL_EXT_texture_format_BGRA8888",
        "GL_EXT_texture_norm16",             "GL_EXT_texture_rg",                   "GL_EXT_unpack_subimage",                 "GL_KHR_debug",
        "GL_KHR_shader_subgroup",            "GL_OES_EGL_image",                    "GL_OES_EGL_image_external",              "EGL_EXT_gl_colorspace_bt2020_hlg",
        "EGL_EXT_gl_colorspace_bt2020_pq",   "EGL_EXT_image_dma_buf_import",        "EGL_EXT_image_dma_buf_import_modifiers", "EGL_EXT_platform_base",
        "EGL_EXT_surface_CTA861_3_metadata", "EGL_EXT_surface_SMPTE2086_metadata",  "EGL_KHR_debug",                          "EGL_KHR_image_base",
        "EGL_MESA_image_dma_buf_export",     "EGL_MESA_platform_surfaceless",
    };
    run.addArg("--quiet");
    run.addArg("--reproducible");
    run.addArg("--merge");
    run.addArg("--api=gl:core,gles2,egl");
    run.addArg(b.fmt("--extensions={s}", .{std.mem.join(b.allocator, ",", &extensions) catch @panic("OOM")}));
    const output = run.addOutputDirectoryArg2("opengl-glad", .{ .prefix = "--out-path=" });
    run.addArg("c");
    run.addArg("--header-only");
    run.addArg("--mx");
    if (gl_proc_addr) run.addArg("--loader");
    return output;
}

fn addVulkanUtils(b: *Build, root: LazyPath, python: []const u8, registry_path: []const u8) LazyPath {
    const run = pythonCommand(b, root, python, "src/vulkan/utils_gen.py");
    run.addFileInput(root.path(b, "src/vulkan/utils_gen.c.j2"));
    addPythonTemplateInputs(b, root, run);
    run.addArg(""); // The registry file is passed explicitly below.
    const registry = if (registry_path.len == 0)
        root.path(b, "3rdparty/Vulkan-Headers/registry/vk.xml")
    else
        Build.LazyPath{ .cwd_relative = registry_path };
    run.addFileArg(registry);
    return run.addOutputFileArg("utils_gen.c");
}

fn addSources(module: *Build.Module, root: LazyPath, files: []const []const u8) void {
    module.addCSourceFiles(.{ .root = root, .files = files });
}

fn addLibplacebo(b: *Build, target: Build.ResolvedTarget, optimize: std.builtin.Optimize, root: LazyPath) Libplacebo {
    const opts = options(b, target);
    const t = target.result;
    if (opts.vk_proc_addr and !opts.vulkan) @panic("-Dvk-proc-addr=enabled requires -Dvulkan=enabled");
    if (opts.gl_proc_addr and !opts.opengl) @panic("-Dgl-proc-addr=enabled requires -Dopengl=enabled");

    const package_version = std.SemanticVersion.parse(Package.version) catch unreachable;
    const parsed_version = std.SemanticVersion{ .major = package_version.major, .minor = package_version.minor, .patch = package_version.patch };
    const version_header = b.addWriteFiles().add("version.h", b.fmt("#define BUILD_VERSION \"v{f}\"\n", .{parsed_version}));

    const generated_public = b.addConfigHeader(.{
        .style = .{ .cmake = root.path(b, "src/include/libplacebo/config.h.in") },
        .include_path = "libplacebo/config.h",
    }, .{
        .majorver = @as(i64, @intCast(parsed_version.major)),
        .apiver = @as(i64, @intCast(parsed_version.minor)),
        .extra_defs = b.fmt(
            "{s}{s}{s}{s}{s}{s}{s}{s}{s}{s}{s}\n",
            .{
                if (opts.opengl) "#define PL_HAVE_OPENGL 1\n" else "#undef PL_HAVE_OPENGL\n",
                if (opts.vulkan) "#define PL_HAVE_VULKAN 1\n" else "#undef PL_HAVE_VULKAN\n",
                if (opts.d3d11) "#define PL_HAVE_D3D11 1\n" else "#undef PL_HAVE_D3D11\n",
                if (opts.shaderc) "#define PL_HAVE_SHADERC 1\n" else "#undef PL_HAVE_SHADERC\n",
                if (opts.glslang) "#define PL_HAVE_GLSLANG 1\n" else "#undef PL_HAVE_GLSLANG\n",
                if (opts.lcms) "#define PL_HAVE_LCMS 1\n" else "#undef PL_HAVE_LCMS\n",
                if (opts.libdovi) "#define PL_HAVE_LIBDOVI 1\n" else "#undef PL_HAVE_LIBDOVI\n",
                if (opts.xxhash) "#define PL_HAVE_XXHASH 1\n" else "#undef PL_HAVE_XXHASH\n",
                if (opts.dovi) "#define PL_HAVE_DOVI 1\n" else "#undef PL_HAVE_DOVI\n",
                if (opts.opengl and opts.gl_proc_addr) "#define PL_HAVE_GL_PROC_ADDR 1\n" else "#undef PL_HAVE_GL_PROC_ADDR\n",
                if (opts.vulkan and opts.vk_proc_addr) "#define PL_HAVE_VK_PROC_ADDR 1\n" else "#undef PL_HAVE_VK_PROC_ADDR\n",
            },
        ),
    });
    const generated_internal = b.addConfigHeader(.{
        .style = .blank,
        .include_path = "config_internal.h",
    }, .{
        .BUILD_API_VER = @as(i64, @intCast(parsed_version.minor)),
        .BUILD_FIX_VER = @as(i64, @intCast(parsed_version.patch)),
        .PL_DEBUG_ABORT = if (opts.debug_abort) true else null,
        .PL_HAVE_DBGHELP = if (t.os.tag == .windows) true else null,
        .PL_HAVE_UNWIND = if (opts.unwind) true else null,
        .PL_HAVE_EXECINFO = if (t.os.tag == .linux or t.os.tag.isDarwin() or t.os.tag == .freebsd or t.os.tag == .openbsd or t.os.tag == .netbsd) true else null,
        .PL_HAVE_PTHREAD = if (t.os.tag != .windows) true else null,
        .PTHREAD_HAS_SETCLOCK = if (t.os.tag == .linux and t.abi == .gnu) true else null,
        .PL_HAVE_DXGI_DEBUG = if (opts.d3d11) true else null,
        .PL_HAVE_DXGI_DEBUG_D3D11 = if (opts.d3d11) true else null,
        .PL_HAVE_SHADERC_VK_1_4 = null,
        .PL_HAVE_SHADERC_VK_1_3 = null,
    });

    const lib = b.addLibrary(.{
        .name = "placebo",
        .linkage = .dynamic,
        .version = .{ .major = parsed_version.minor, .minor = parsed_version.patch, .patch = 0 },
        .root_module = b.createModule(.{
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .link_libcpp = true,
            .pic = true,
        }),
    });
    const m = lib.root_module;
    if (t.os.tag == .windows) {
        const resource = b.addWriteFiles().add("libplacebo.rc", b.fmt(
            \\#include <winuser.h>
            \\#include <winver.h>
            \\VS_VERSION_INFO VERSIONINFO
            \\FILEVERSION {d},{d},{d},0
            \\PRODUCTVERSION {d},{d},{d},0
            \\FILEFLAGSMASK VS_FFI_FILEFLAGSMASK
            \\FILEFLAGS 0
            \\FILEOS VOS__WINDOWS32
            \\FILETYPE VFT_DLL
            \\FILESUBTYPE VFT2_UNKNOWN
            \\{{
            \\  BLOCK "StringFileInfo" {{
            \\    BLOCK "000004b0" {{
            \\      VALUE "CompanyName", "libplacebo"
            \\      VALUE "FileDescription", "libplacebo"
            \\      VALUE "FileVersion", "v{d}.{d}.{d}"
            \\      VALUE "OriginalFilename", "libplacebo-{d}.dll"
            \\      VALUE "ProductName", "libplacebo"
            \\      VALUE "ProductVersion", "v{d}.{d}.{d}"
            \\    }}
            \\  }}
            \\  BLOCK "VarFileInfo" {{
            \\    VALUE "Translation", 0, 1200
            \\  }}
            \\}}
            \\CREATEPROCESS_MANIFEST_RESOURCE_ID RT_MANIFEST "libplacebo.manifest"
        ,
            .{ parsed_version.major, parsed_version.minor, parsed_version.patch, parsed_version.major, parsed_version.minor, parsed_version.patch, parsed_version.major, parsed_version.minor, parsed_version.patch, parsed_version.minor, parsed_version.major, parsed_version.minor, parsed_version.patch },
        ));
        m.addWin32ResourceFile(.{ .file = resource, .include_paths = &.{root.path(b, "win32")} });
    }
    m.addConfigHeader(generated_public);
    m.addConfigHeader(generated_internal);
    m.addIncludePath(root.path(b, "src"));
    m.addIncludePath(root.path(b, "src/include"));
    m.addIncludePath(root.path(b, "3rdparty/Vulkan-Headers/include"));
    m.addIncludePath(root.path(b, "3rdparty/fast_float/include"));
    m.addIncludePath(root.path(b, "3rdparty"));
    m.addIncludePath(version_header.dirname());
    m.addCMacro("_ISOC99_SOURCE", "1");
    m.addCMacro("_ISOC11_SOURCE", "1");
    m.addCMacro("_GNU_SOURCE", "1");
    m.addCMacro("PL_EXPORT", "1");
    if (t.os.tag == .windows) {
        m.addCMacro("_WIN32_WINNT", "0x0601");
        m.addCMacro("_USE_MATH_DEFINES", "1");
        m.addCMacro("WIN32_LEAN_AND_MEAN", "1");
        m.addCMacro("NOMINMAX", "1");
    }

    addSources(m, root, &.{
        "src/cache.c",         "src/colorspace.c",        "src/common.c",            "src/compositor.c",   "src/convert.cc",
        "src/dither.c",        "src/dispatch.c",          "src/dummy.c",             "src/filters.c",      "src/format.c",
        "src/gamut_mapping.c", "src/glsl/spirv.c",        "src/gpu.c",               "src/gpu/utils.c",    "src/log.c",
        "src/options.c",       "src/pl_alloc.c",          "src/pl_string.c",         "src/scene.c",        "src/swapchain.c",
        "src/tone_mapping.c",  "src/utils/dolbyvision.c", "src/utils/frame_queue.c", "src/utils/upload.c",
    });

    for ([_][]const u8{
        "colorspace.c",     "custom.c",          "custom_mpv.c", "deinterlacing.c", "dithering.c", "film_grain.c",
        "film_grain_av1.c", "film_grain_h274.c", "icc.c",        "lut.c",           "motion.c",    "pyramid.c",
        "sampling.c",
    }) |name| {
        const output = addGlslPreprocessor(b, root, opts.python, b.fmt("src/shaders/{s}", .{name}), name);
        m.addCSourceFile(.{ .file = output });
    }
    for ([_][]const u8{ "renderer.c", "shaders.c" }) |name| {
        const output = addGlslPreprocessor(b, root, opts.python, b.fmt("src/{s}", .{name}), name);
        m.addCSourceFile(.{ .file = output });
    }

    if (opts.opengl) {
        const glad = addGlad(b, root, opts.python, opts.gl_proc_addr);
        m.addIncludePath(glad.path(b, "include"));
        addSources(m, root, &.{
            "src/opengl/context.c", "src/opengl/formats.c", "src/opengl/loader_gl.c", "src/opengl/loader_egl.c",
            "src/opengl/gpu.c",     "src/opengl/gpu_tex.c", "src/opengl/gpu_pass.c",  "src/opengl/swapchain.c",
            "src/opengl/utils.c",
        });
        if (opts.gl_proc_addr and t.os.tag != .windows and !t.os.tag.isDarwin()) m.linkSystemLibrary("dl", .{ .use_pkg_config = .no });
    } else addSources(m, root, &.{"src/opengl/stubs.c"});

    if (opts.vulkan) {
        addSources(m, root, &.{
            "src/vulkan/command.c",   "src/vulkan/context.c", "src/vulkan/formats.c",  "src/vulkan/gpu.c",
            "src/vulkan/gpu_buf.c",   "src/vulkan/gpu_tex.c", "src/vulkan/gpu_pass.c", "src/vulkan/malloc.c",
            "src/vulkan/swapchain.c", "src/vulkan/utils.c",
        });
        m.addCSourceFile(.{ .file = addVulkanUtils(b, root, opts.python, opts.vulkan_registry) });
        if (t.os.tag != .windows and !t.os.tag.isDarwin()) m.linkSystemLibrary("dl", .{ .use_pkg_config = .no });
        if (opts.vk_proc_addr) m.linkSystemLibrary("vulkan", .{ .use_pkg_config = .yes });
    } else addSources(m, root, &.{"src/vulkan/stubs.c"});

    if (opts.d3d11) {
        addSources(m, root, &.{
            "src/d3d11/context.c", "src/d3d11/formats.c",  "src/d3d11/gpu.c",       "src/d3d11/gpu_buf.c",
            "src/d3d11/gpu_tex.c", "src/d3d11/gpu_pass.c", "src/d3d11/swapchain.c", "src/d3d11/utils.c",
            "src/dxgi/debug.c",    "src/dxgi/formats.c",   "src/dxgi/hlsl.c",       "src/dxgi/swapchain.c",
            "src/dxgi/utils.c",
        });
        m.addCMacro("COBJMACROS", "1");
        m.linkSystemLibrary("spirv-cross-c-shared", .{ .use_pkg_config = .yes });
        m.linkSystemLibrary("version", .{ .use_pkg_config = .no });
    } else if (t.os.tag == .windows) {
        addSources(m, root, &.{"src/d3d11/stubs.c"});
    }

    if (opts.shaderc) {
        addSources(m, root, &.{"src/glsl/spirv_shaderc.c"});
        m.linkSystemLibrary("shaderc", .{ .use_pkg_config = .yes });
    }
    if (opts.glslang) {
        if (opts.vulkan_sdk.len != 0) {
            const sdk_lib = std.fs.path.join(b.allocator, &.{ opts.vulkan_sdk, "lib" }) catch @panic("OOM");
            m.addLibraryPath(.{ .cwd_relative = sdk_lib });
        }
        addSources(m, root, &.{ "src/glsl/glslang.cc", "src/glsl/glslang_resources.c", "src/glsl/spirv_glslang.c" });
        for ([_][]const u8{ "SPIRV", "glslang", "MachineIndependent", "OSDependent", "OGLCompiler", "GenericCodeGen", "SPIRV-Tools", "SPIRV-Tools-opt" }) |system_lib| {
            m.linkSystemLibrary(system_lib, .{ .use_pkg_config = .no });
        }
    }
    if (opts.lcms) m.linkSystemLibrary("lcms2", .{ .use_pkg_config = .yes });
    if (opts.libdovi) m.linkSystemLibrary("dovi", .{ .use_pkg_config = .yes });
    if (opts.xxhash) m.linkSystemLibrary("xxhash", .{ .use_pkg_config = .yes });
    if (opts.unwind) m.linkSystemLibrary("unwind", .{ .use_pkg_config = .yes });
    if (t.os.tag == .windows) m.linkSystemLibrary("shlwapi", .{ .use_pkg_config = .no });
    if (t.os.tag != .windows) {
        m.linkSystemLibrary("pthread", .{ .use_pkg_config = .no });
        m.linkSystemLibrary("m", .{ .use_pkg_config = .no });
    }

    const c_header = b.addWriteFiles().add("libplacebo.h",
        \\#include <libplacebo/config.h>
        \\#include <libplacebo/cache.h>
        \\#include <libplacebo/colorspace.h>
        \\#include <libplacebo/common.h>
        \\#include <libplacebo/compositor.h>
        \\#include <libplacebo/dispatch.h>
        \\#include <libplacebo/dither.h>
        \\#include <libplacebo/dummy.h>
        \\#include <libplacebo/filters.h>
        \\#include <libplacebo/gamut_mapping.h>
        \\#include <libplacebo/gpu.h>
        \\#include <libplacebo/log.h>
        \\#include <libplacebo/opengl.h>
        \\#include <libplacebo/options.h>
        \\#include <libplacebo/renderer.h>
        \\#include <libplacebo/shaders.h>
        \\#include <libplacebo/shaders/colorspace.h>
        \\#include <libplacebo/shaders/custom.h>
        \\#include <libplacebo/shaders/deinterlacing.h>
        \\#include <libplacebo/shaders/dithering.h>
        \\#include <libplacebo/shaders/film_grain.h>
        \\#include <libplacebo/shaders/icc.h>
        \\#include <libplacebo/shaders/lut.h>
        \\#include <libplacebo/shaders/motion.h>
        \\#include <libplacebo/shaders/sampling.h>
        \\#include <libplacebo/swapchain.h>
        \\#include <libplacebo/tone_mapping.h>
        \\#include <libplacebo/utils/dolbyvision.h>
        \\#include <libplacebo/utils/frame_queue.h>
        \\#include <libplacebo/utils/upload.h>
        \\#include <libplacebo/vulkan.h>
        \\#if defined(_WIN32) && defined(__has_include)
        \\# if __has_include(<d3d11.h>)
        \\#  include <libplacebo/d3d11.h>
        \\# endif
        \\#endif
        \\#if defined(__has_include)
        \\# if __has_include(<dav1d/dav1d.h>)
        \\#  include <libplacebo/utils/dav1d.h>
        \\# endif
        \\# if __has_include(<libavformat/avformat.h>)
        \\#  include <libplacebo/utils/libav.h>
        \\# endif
        \\#endif
        \\#undef pl_log_create
        \\pl_log pl_log_create(int api_ver, const struct pl_log_params *params);
    );
    const translate_c = b.addTranslateC(.{
        .root_source_file = c_header,
        .target = target,
        .optimize = optimize,
    });
    translate_c.addConfigHeader(generated_public);
    translate_c.addIncludePath(root.path(b, "src/include"));
    translate_c.addIncludePath(root.path(b, "3rdparty/Vulkan-Headers/include"));

    const module = b.addModule("libplacebo", .{
        .root_source_file = root.path(b, "zig/libplacebo.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    module.addImport("libplacebo_c", translate_c.createModule());
    module.linkLibrary(lib);
    module.addConfigHeader(generated_public);
    module.addIncludePath(root.path(b, "src/include"));
    module.addCSourceFile(.{ .file = root.path(b, "zig/log_create.c") });

    return .{ .module = module, .artifact = lib, .public_config = generated_public.getOutputFile(), .options = opts };
}

fn boolStr(value: bool) []const u8 {
    return if (value) "1" else "0";
}

pub fn build(b: *Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const libplacebo = addLibplacebo(b, target, optimize, b.path("."));
    b.installArtifact(libplacebo.artifact);

    const public_headers = [_][]const u8{
        "cache.h",                "colorspace.h",     "common.h",                "compositor.h",        "d3d11.h",                "dispatch.h",          "dither.h",            "dummy.h",
        "filters.h",              "gamut_mapping.h",  "gpu.h",                   "log.h",               "opengl.h",               "options.h",           "renderer.h",          "shaders.h",
        "shaders/colorspace.h",   "shaders/custom.h", "shaders/deinterlacing.h", "shaders/dithering.h", "shaders/film_grain.h",   "shaders/icc.h",       "shaders/lut.h",       "shaders/motion.h",
        "shaders/sampling.h",     "swapchain.h",      "tone_mapping.h",          "utils/dav1d.h",       "utils/dav1d_internal.h", "utils/dolbyvision.h", "utils/frame_queue.h", "utils/libav.h",
        "utils/libav_internal.h", "utils/upload.h",   "vulkan.h",
    };
    for (public_headers) |header| {
        const source = b.path(b.fmt("src/include/libplacebo/{s}", .{header}));
        const destination = b.fmt("libplacebo/{s}", .{header});
        b.getInstallStep().dependOn(&b.addInstallHeaderFile(source, destination).step);
    }
    b.getInstallStep().dependOn(&b.addInstallHeaderFile(libplacebo.public_config, "libplacebo/config.h").step);

    const version = Package.version[0 .. std.mem.indexOfScalar(u8, Package.version, '-') orelse Package.version.len];
    const pc = b.addWriteFiles().add("libplacebo.pc", b.fmt(
        "prefix=${{pcfiledir}}/../..\nlibdir=${{prefix}}/lib\nincludedir=${{prefix}}/include\n\nName: libplacebo\nDescription: Reusable library for GPU-accelerated video/image rendering\nVersion: {s}\npl_has_opengl={s}\npl_has_gl_proc_addr={s}\npl_has_vulkan={s}\npl_has_vk_proc_addr={s}\npl_has_d3d11={s}\npl_has_shaderc={s}\npl_has_glslang={s}\npl_has_lcms={s}\npl_has_dovi={s}\npl_has_libdovi={s}\npl_has_xxhash={s}\nLibs: -L${{libdir}} -lplacebo\nCflags: -I${{includedir}}\n",
        .{ version, boolStr(libplacebo.options.opengl), boolStr(libplacebo.options.gl_proc_addr), boolStr(libplacebo.options.vulkan), boolStr(libplacebo.options.vk_proc_addr), boolStr(libplacebo.options.d3d11), boolStr(libplacebo.options.shaderc), boolStr(libplacebo.options.glslang), boolStr(libplacebo.options.lcms), boolStr(libplacebo.options.dovi), boolStr(libplacebo.options.libdovi), boolStr(libplacebo.options.xxhash) },
    ));
    b.getInstallStep().dependOn(&b.addInstallFileWithDir(pc, .lib, "pkgconfig/libplacebo.pc").step);
}

pub fn dependency(b: *Build, target: Build.ResolvedTarget, optimize: std.builtin.Optimize) Libplacebo {
    return addLibplacebo(b, target, optimize, b.path("libplacebo"));
}
