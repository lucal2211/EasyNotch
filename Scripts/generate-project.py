#!/usr/bin/env python3
"""Generates a minimal Xcode project for an AppKit/SwiftUI app.
usage: genproj.py <project_root> <name> <bundle_id> <version> <deployment> [options as JSON]"""
import hashlib, json, os, sys

root, name, bundle_id, version, deployment = sys.argv[1:6]
opts = json.loads(sys.argv[6]) if len(sys.argv) > 6 else {}
src_dir = os.path.join(root, name)

def uid(*parts):
    return hashlib.md5("|".join(parts).encode()).hexdigest()[:24].upper()

objects = {}
def id_list(ids):
    return "(" + "".join(f"{i}, " for i in ids) + ")"

def add(oid, body):
    objects[oid] = body

# Collect files
sources, headers, groups = [], [], {}
variant_files = {}   # name -> {lang: relpath}
assets = []
for dirpath, dirnames, filenames in os.walk(src_dir):
    dirnames.sort()
    rel = os.path.relpath(dirpath, src_dir)
    if rel.endswith(".xcassets") or ".xcassets/" in rel:
        continue
    if rel.endswith(".lproj"):
        lang = os.path.basename(rel)[:-6]
        parent = os.path.dirname(rel)
        for f in sorted(filenames):
            variant_files.setdefault((parent, f), {})[lang] = os.path.join(rel, f)
        continue
    for d in list(dirnames):
        if d.endswith(".xcassets"):
            assets.append(os.path.join(rel, d) if rel != "." else d)
    for f in sorted(filenames):
        p = os.path.join(rel, f) if rel != "." else f
        if f.endswith((".swift", ".m")):
            sources.append(p)
        elif f.endswith(".h"):
            headers.append(p)

PROJ = uid("project"); MAIN = uid("maingroup"); PRODUCTS = uid("products")
APP = uid("app"); TARGET = uid("target")
SRC_PHASE = uid("sources"); FW_PHASE = uid("frameworks"); RES_PHASE = uid("resources")
PROJ_CFG = uid("projcfg"); TGT_CFG = uid("tgtcfg")

group_children = {}  # group rel path -> list of ids
def group_id(rel):
    return uid("group", rel)

def ensure_group(rel):
    if rel in group_children:
        return
    group_children[rel] = []
    if rel != ".":
        parent = os.path.dirname(rel) or "."
        ensure_group(parent)
        group_children[parent].append(group_id(rel))

ensure_group(".")
file_refs = []
build_sources, build_resources = [], []

def file_type(p):
    return {".swift": "sourcecode.swift", ".m": "sourcecode.c.objc", ".h": "sourcecode.c.h",
            ".strings": "text.plist.strings", ".xcassets": "folder.assetcatalog"}[os.path.splitext(p)[1]]

for p in sources + headers + assets:
    rel_dir = os.path.dirname(p) or "."
    ensure_group(rel_dir)
    fid = uid("file", p)
    add(fid, f'{{isa = PBXFileReference; lastKnownFileType = {file_type(p)}; path = "{os.path.basename(p)}"; sourceTree = "<group>"; }};')
    group_children[rel_dir].append(fid)
    if p in sources:
        bid = uid("build", p)
        add(bid, f'{{isa = PBXBuildFile; fileRef = {fid}; }};')
        build_sources.append(bid)
    if p in assets:
        bid = uid("build", p)
        add(bid, f'{{isa = PBXBuildFile; fileRef = {fid}; }};')
        build_resources.append(bid)

regions = {"en", "Base"}
for (parent, fname), langs in sorted(variant_files.items()):
    parent = parent or "."
    ensure_group(parent)
    vid = uid("variant", parent, fname)
    children = []
    for lang, path in sorted(langs.items()):
        regions.add(lang)
        fid = uid("vfile", path)
        rel_to_group = os.path.relpath(path, parent) if parent != "." else path
        add(fid, f'{{isa = PBXFileReference; lastKnownFileType = text.plist.strings; name = {lang}; path = "{rel_to_group}"; sourceTree = "<group>"; }};')
        children.append(fid)
    add(vid, f'{{isa = PBXVariantGroup; children = ({", ".join(children)}, ); name = "{fname}"; sourceTree = "<group>"; }};')
    group_children[parent].append(vid)
    bid = uid("build", "variant", parent, fname)
    add(bid, f'{{isa = PBXBuildFile; fileRef = {vid}; }};')
    build_resources.append(bid)

# Groups
for rel, children in group_children.items():
    if rel == ".":
        continue
    add(group_id(rel), f'{{isa = PBXGroup; children = ({", ".join(children)}, ); path = "{os.path.basename(rel)}"; sourceTree = "<group>"; }};')

src_group = uid("srcgroup")
add(src_group, f'{{isa = PBXGroup; children = ({", ".join(group_children["."])}, ); path = "{name}"; sourceTree = "<group>"; }};')
add(PRODUCTS, f'{{isa = PBXGroup; children = ({APP}, ); name = Products; sourceTree = "<group>"; }};')
add(MAIN, f'{{isa = PBXGroup; children = ({src_group}, {PRODUCTS}, ); sourceTree = "<group>"; }};')
add(APP, f'{{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = "{name}.app"; sourceTree = BUILT_PRODUCTS_DIR; }};')

add(SRC_PHASE, f'{{isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = {id_list(build_sources)}; runOnlyForDeploymentPostprocessing = 0; }};')
add(FW_PHASE, '{isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = ( ); runOnlyForDeploymentPostprocessing = 0; };')
add(RES_PHASE, f'{{isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = {id_list(build_resources)}; runOnlyForDeploymentPostprocessing = 0; }};')

phases = [SRC_PHASE, FW_PHASE, RES_PHASE]
for i, script in enumerate(opts.get("scripts", [])):
    sid = uid("script", str(i))
    cmd = script["command"].replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")
    add(sid, f'{{isa = PBXShellScriptBuildPhase; alwaysOutOfDate = 1; buildActionMask = 2147483647; files = ( ); inputFileListPaths = ( ); inputPaths = ( ); name = "{script["name"]}"; outputFileListPaths = ( ); outputPaths = ( ); runOnlyForDeploymentPostprocessing = 0; shellPath = /bin/bash; shellScript = "{cmd}"; showEnvVarsInLog = 0; }};')
    phases.append(sid)

def settings_block(d):
    lines = []
    for k, v in sorted(d.items()):
        if isinstance(v, list):
            lines.append(f'{k} = ({", ".join(json.dumps(x) for x in v)}, );')
        else:
            lines.append(f'{k} = {json.dumps(str(v))};')
    return "{ " + " ".join(lines) + " }"

common_proj = {"ALWAYS_SEARCH_USER_PATHS": "NO", "CLANG_ENABLE_MODULES": "YES", "CLANG_ENABLE_OBJC_ARC": "YES",
               "COPY_PHASE_STRIP": "NO", "MACOSX_DEPLOYMENT_TARGET": deployment, "SDKROOT": "macosx",
               "ENABLE_USER_SCRIPT_SANDBOXING": "NO"}
proj_debug = dict(common_proj, DEBUG_INFORMATION_FORMAT="dwarf", ENABLE_TESTABILITY="YES", GCC_OPTIMIZATION_LEVEL="0",
                  ONLY_ACTIVE_ARCH="YES", SWIFT_ACTIVE_COMPILATION_CONDITIONS="DEBUG", SWIFT_OPTIMIZATION_LEVEL="-Onone",
                  GCC_PREPROCESSOR_DEFINITIONS=["DEBUG=1", "$(inherited)"])
proj_release = dict(common_proj, DEBUG_INFORMATION_FORMAT="dwarf-with-dsym", ENABLE_NS_ASSERTIONS="NO",
                    SWIFT_COMPILATION_MODE="wholemodule", SWIFT_OPTIMIZATION_LEVEL="-O")
target = {"CODE_SIGN_IDENTITY": "-", "CODE_SIGN_STYLE": "Manual", "DEVELOPMENT_TEAM": "", "COMBINE_HIDPI_IMAGES": "YES",
          "CURRENT_PROJECT_VERSION": "1", "MARKETING_VERSION": version, "ENABLE_APP_SANDBOX": "NO",
          "ENABLE_HARDENED_RUNTIME": "NO", "GENERATE_INFOPLIST_FILE": "YES", "INFOPLIST_KEY_LSUIElement": "YES",
          "INFOPLIST_KEY_CFBundleDisplayName": name,
          "INFOPLIST_KEY_LSApplicationCategoryType": "public.app-category.utilities",
          "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/../Frameworks"],
          "PRODUCT_BUNDLE_IDENTIFIER": bundle_id, "PRODUCT_NAME": "$(TARGET_NAME)", "SWIFT_VERSION": "5.0"}
if assets:
    target["ASSETCATALOG_COMPILER_APPICON_NAME"] = "AppIcon"
target.update(opts.get("target_settings", {}))

cfgs = {}
for cid, nm, st in [(uid("pd"), "Debug", proj_debug), (uid("pr"), "Release", proj_release),
                    (uid("td"), "Debug", target), (uid("tr"), "Release", target)]:
    add(cid, f'{{isa = XCBuildConfiguration; buildSettings = {settings_block(st)}; name = {nm}; }};')
    cfgs[cid] = nm
add(PROJ_CFG, f'{{isa = XCConfigurationList; buildConfigurations = ({uid("pd")}, {uid("pr")}, ); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; }};')
add(TGT_CFG, f'{{isa = XCConfigurationList; buildConfigurations = ({uid("td")}, {uid("tr")}, ); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; }};')

add(TARGET, f'{{isa = PBXNativeTarget; buildConfigurationList = {TGT_CFG}; buildPhases = ({", ".join(phases)}, ); buildRules = ( ); dependencies = ( ); name = "{name}"; productName = "{name}"; productReference = {APP}; productType = "com.apple.product-type.application"; }};')
region_list = ", ".join(sorted(regions))
add(PROJ, f'{{isa = PBXProject; attributes = {{ BuildIndependentTargetsInParallel = 1; LastSwiftUpdateCheck = 2700; LastUpgradeCheck = 2700; }}; buildConfigurationList = {PROJ_CFG}; compatibilityVersion = "Xcode 14.0"; developmentRegion = en; hasScannedForEncodings = 0; knownRegions = ({region_list}, ); mainGroup = {MAIN}; productRefGroup = {PRODUCTS}; projectDirPath = ""; projectRoot = ""; targets = ({TARGET}, ); }};')

out = ["// !$*UTF8*$!", "{", "\tarchiveVersion = 1;", "\tclasses = {", "\t};", "\tobjectVersion = 56;", "\tobjects = {"]
for oid in sorted(objects):
    out.append(f"\t\t{oid} = {objects[oid]}")
out += ["\t};", f"\trootObject = {PROJ};", "}", ""]

proj_dir = os.path.join(root, f"{name}.xcodeproj")
os.makedirs(os.path.join(proj_dir, "project.xcworkspace"), exist_ok=True)
open(os.path.join(proj_dir, "project.pbxproj"), "w").write("\n".join(out))
open(os.path.join(proj_dir, "project.xcworkspace", "contents.xcworkspacedata"), "w").write(
    '<?xml version="1.0" encoding="UTF-8"?>\n<Workspace\n   version = "1.0">\n   <FileRef\n      location = "self:">\n   </FileRef>\n</Workspace>\n')
print(f"{len(sources)} sources, {len(build_resources)} resources, regions: {region_list}")
