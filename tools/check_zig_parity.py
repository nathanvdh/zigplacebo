#!/usr/bin/env python3
"""Check that the Zig build keeps up with Meson's library source/header lists."""

from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
BUILD = (ROOT / "build.zig").read_text()


def source_entries(path: str, variable: str | None, assignments: bool = False) -> set[str]:
    text = (ROOT / path).read_text()
    entries: set[str] = set()
    if variable is not None:
        match = re.search(rf"\b{re.escape(variable)}\s*=\s*\[(.*?)\]", text, re.S)
        if not match:
            raise RuntimeError(f"could not find {variable} list in {path}")
        entries.update(re.findall(r"'([^']+\.(?:c|cc))'", match.group(1)))
    if assignments:
        for match in re.finditer(r"\bsources\s*\+=\s*(?:\[(.*?)\]|'([^']+\.(?:c|cc))')", text, re.S):
            body = match.group(1) or match.group(2) or ""
            entries.update(re.findall(r"'([^']+\.(?:c|cc))'", body))
    return entries


missing_sources: list[str] = []
source_lists = (
    ("src/meson.build", "sources", "src", True),
    ("src/glsl/meson.build", None, "src", True),
    ("src/shaders/meson.build", "shader_sources", "src/shaders", False),
    ("src/opengl/meson.build", None, "src", True),
    ("src/vulkan/meson.build", None, "src", True),
    ("src/d3d11/meson.build", None, "src", True),
    ("src/dxgi/meson.build", None, "src", True),
)
for meson_file, variable, prefix, assignments in source_lists:
    for entry in source_entries(meson_file, variable, assignments):
        candidate = f"{prefix}/{entry}"
        if candidate in {"src/renderer.c", "src/shaders.c"}:
            present = '"src/{s}"' in BUILD and f'"{entry}"' in BUILD
        elif prefix == "src/shaders":
            present = '"src/shaders/{s}"' in BUILD and f'"{entry}"' in BUILD
        elif candidate == "src/utils_gen.c":
            present = '"src/vulkan/utils_gen.py"' in BUILD
        else:
            present = f'"{candidate}"' in BUILD
        if not present:
            missing_sources.append(candidate)

# Meson installs this list of public headers. The generated config.h is added separately.
meson_text = (ROOT / "src/meson.build").read_text()
header_block = re.search(r"\bheaders\s*=\s*\[(.*?)\]", meson_text, re.S)
if not header_block:
    raise RuntimeError("could not find public headers list in src/meson.build")
missing_headers = []
for header in re.findall(r"'([^']+\.h)'", header_block.group(1)):
    if f'"{header}"' not in BUILD:
        missing_headers.append(header)

# Keep Meson's feature option names and public feature macros visible in Zig.
option_text = (ROOT / "meson_options.txt").read_text()
feature_names = re.findall(r"option\('([^']+)',\s*type:\s*'feature'", option_text)
missing_features = []
for feature in feature_names:
    option_pattern = rf'b\.option\(Feature,\s*"{re.escape(feature)}".*?\)\s*orelse\s*\.auto'
    macro = "PL_HAVE_" + feature.upper().replace("-", "_")
    if not re.search(option_pattern, BUILD, re.S) or macro not in BUILD:
        missing_features.append(feature)

if missing_sources or missing_headers or missing_features:
    for item in missing_sources:
        print(f"Zig build missing Meson source: {item}", file=sys.stderr)
    for item in missing_headers:
        print(f"Zig package missing Meson public header: {item}", file=sys.stderr)
    for item in missing_features:
        print(f"Zig build missing Meson feature option or macro: {item}", file=sys.stderr)
    raise SystemExit(1)

print("Zig and Meson library source, public header, and feature option lists match.")
