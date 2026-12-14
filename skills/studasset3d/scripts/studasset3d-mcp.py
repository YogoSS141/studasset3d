# /// script
# requires-python = ">=3.11"
# dependencies = ["anyio>=4.5,<5", "mcp==1.30.0"]
# ///
"""Local MCP tools for selected Blender assets and Roblox Studio assets and folders."""

import asyncio
import json
import math
from pathlib import Path
import runpy
from uuid import UUID

from anyio import CancelScope
from mcp import types
from mcp.server import Server
from mcp.server.stdio import stdio_server


studio_client = runpy.run_path(str(Path(__file__).with_name("inspect-studio-mcp.py")))
parser = studio_client["build_parser"]()
inspect_selection = studio_client["inspect"]
blender_client = runpy.run_path(str(Path(__file__).with_name("inspect-blender-mcp.py")))
inspect_blender_selection = blender_client["inspect"]
server = Server("StudAsset3D")
studio_lock = asyncio.Lock()

BLENDER_TOOL = "check_blender_selection"
IMPORT_TOOL = "check_blender_studio_import"
REPORT_SCHEMA = {"type": "object", "properties": {"status": {"type": "string"}}, "required": ["status"]}

BLENDER_INPUT = {"type": "string", "minLength": 1, "maxLength": 512, "pattern": r"\S",
                 "description": "Exact Blender file name or connection ID. Omit only with one session."}
STUDDED_INPUT = {"type": "boolean", "default": True, "description": "Check for a stud normal map and UVs."}
AXIS_INPUT = {"type": "string", "enum": ["+X", "-X", "+Y", "-Y", "+Z", "-Z"]}
READ_ONLY = types.ToolAnnotations(readOnlyHint=True, destructiveHint=False, openWorldHint=False)
STUDIO_INPUT = {
    "type": "string",
    "minLength": 1,
    "pattern": r"\S",
    "description": "Exact connected Studio title or ID. Omit only when one Studio is connected.",
}
ACTION_INPUTS = {
    "studioId": {
        "type": "string",
        "minLength": 1,
        "pattern": r"\S",
        "description": "Exact studioId returned by the current preview. Copy the value from the preview.",
    },
    "previewId": {
        "type": "string",
        "pattern": r"^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$",
        "description": "Exact previewId returned by the current preview for this action.",
    },
}
OUTPUT_INPUT = {
    "type": "string",
    "minLength": 1,
    "description": "User-approved absolute path to a new .rbxm file in an existing directory.",
}
PREVIEW_PATH_REPLACEMENT = "preview_path_module_replacement"
APPLY_PATH_REPLACEMENT = "apply_path_module_replacement"
TEST_PATH_REPLACEMENT = "test_path_module_replacement"
TEST_GRADED_WALKWAY = "test_graded_walkway"
TEST_GATE_SCENARIOS = "test_gate_scenarios"
PREVIEW_RETESTS = "preview_walkway_retests"
RETEST_WALKWAY = "retest_walkway"
PREVIEW_RELEASE_EXPORT = "preview_release_export"
EXPORT_RELEASE_FOLDER = "export_release_folder"
PREVIEW_RELEASE_IMPORT = "preview_release_import"
IMPORT_RELEASE_PACKAGES = "import_release_packages"
ACTIONS = {"apply_stud_repair", "export_asset_package", APPLY_PATH_REPLACEMENT, TEST_PATH_REPLACEMENT,
           RETEST_WALKWAY, EXPORT_RELEASE_FOLDER, IMPORT_RELEASE_PACKAGES}
RELEASE_DIRECTORY_INPUT = {"type": "string", "minLength": 1,
                           "description": "Absolute path to an existing local directory for the .rbxm files."}
FOCUS_TOOL = "focus_folder_finding"
RELEASE_TOOL = "check_release_readiness"
FOLDER_TOOLS = {"check_asset_folder", FOCUS_TOOL, RELEASE_TOOL}
BASELINE_TOOL = "save_asset_baseline"
VERSION_TOOL = "compare_asset_version"
VERSION_TOOLS = {BASELINE_TOOL, VERSION_TOOL}
STRUCTURED_REPORT_TOOLS = ACTIONS | FOLDER_TOOLS | VERSION_TOOLS | {
    PREVIEW_PATH_REPLACEMENT, TEST_GRADED_WALKWAY, TEST_GATE_SCENARIOS, PREVIEW_RETESTS,
    PREVIEW_RELEASE_EXPORT, PREVIEW_RELEASE_IMPORT,
}
FOCUS_INPUTS = {
    "studioId": {**ACTION_INPUTS["studioId"], "description": "Exact Studio session ID from the folder results."},
    "scanId": {**ACTION_INPUTS["previewId"], "description": "Exact scan ID from the latest folder results."},
    "assetIndex": {"type": "integer", "minimum": 1, "maximum": 40, "description": "One-based asset number from the results."},
    "findingIndex": {"type": "integer", "minimum": 1, "maximum": 6, "description": "One-based finding number in that asset row."},
}
TOOLS = {
    "check_selection": (
        "--check-selection",
        "Check a selected model's structure and studs, a flat grid path's seams and clearance, "
        "an authored graded walkway, or an explicitly selected editable animal clip. A valid clip "
        "starts a temporary Play Mode test and returns to Edit Mode. Findings may move the camera "
        "and show temporary markers.",
    ),
    "check_asset_folder": (
        "--check-folder",
        "Check asset Models in one selected Workspace Folder, descending through subfolders in Edit Mode. "
        "Uses the model/stud and flat or graded walkway checkers. Returns per-asset results with numbered "
        "findings without changing selection, asset data, or camera. Up to 40 models per check.",
    ),
    RELEASE_TOOL: (
        "--check-release",
        "Summarize release readiness for the selected Studio asset folder. Combines current Studio findings "
        "with fresh measurements of paired rigid imports and graded avatar or gate tests. Rechecks the latest "
        "locally saved results for a reopened place and flags changed paths or gates for retesting. Lists "
        "visual checks still needed. Pass "
        "visual_reviewed only for exact model paths whose visual checks were completed.",
    ),
    PREVIEW_RETESTS: (
        "--preview-walkway-retests",
        "Preview which graded walkway tests are stale in the selected Studio folder and why. Shows the "
        "test mode, recorded gates, and cases that need manual setup. Present the jobs before asking the user "
        "to approve them. This preview stays in Edit Mode.",
    ),
    RETEST_WALKWAY: (
        "--retest-walkway",
        "Execute one user-approved job from the active walkway retest preview. Requires the preview's Studio ID, "
        "preview ID, and job number. Revalidates the targets, runs the avatar test, restores Edit Mode, "
        "and refreshes release readiness for the selected folder. Run approved jobs sequentially. "
        "Allow up to six minutes per gate job.",
    ),
    PREVIEW_RELEASE_EXPORT: (
        "--preview-release-export",
        "Preview portable .rbxm exports from the selected Studio asset folder. Shows ready models, final "
        "filenames in the given local directory, and why other models are skipped. Only supply visual_reviewed "
        "paths whose visual checks were completed on the current revision. Show the preview to the user.",
    ),
    EXPORT_RELEASE_FOLDER: (
        "--export-release-folder",
        "Export the user-approved release preview with its original Studio ID, preview ID, and output directory. "
        "Rechecks release status and the models, verifies each package in Studio and locally, and writes only "
        "the planned filenames. Existing files are protected. Run only after the user approves the preview.",
    ),
    PREVIEW_RELEASE_IMPORT: (
        "--preview-release-import",
        "Verify selected local StudAsset3D .rbxm packages without placing them. The destination must be one selected "
        "Workspace Folder in Studio Edit Mode. Show model names, counts, name conflicts, package findings, and any "
        "hosted dependencies to the user before asking whether to import.",
    ),
    IMPORT_RELEASE_PACKAGES: (
        "--import-release-packages",
        "Place only the approved verified packages from the active preview as one Studio Undo action. Requires "
        "the same Studio session and selected destination Folder. Rechecks local file hashes and name conflicts. "
        "Run only after the user approves this preview.",
    ),
    BASELINE_TOOL: (
        "--save-asset-baseline",
        "Save the selected Studio model or part's dimensions, pivot and attachment transforms to a new local JSON. "
        "Use after the user requests a baseline of this asset. Requires an absolute output path and refuses existing files.",
    ),
    VERSION_TOOL: (
        "--compare-asset-version",
        "Compare a selected model or part with its saved baseline JSON. Reports changed size, pivot and attachments "
        "relative to the same reference part. In Workspace, it frames the first change by default or a named changed attachment.",
    ),
    FOCUS_TOOL: (
        "--focus-folder-finding",
        "Recheck a numbered finding in the latest folder results and focus the Studio viewport there. "
        "Requires the exact studioId and scanId from check_asset_folder and the chosen asset and finding numbers.",
    ),
    "preview_stud_repair": (
        "--preview-stud-repair",
        "Preview authored stud additions and adjustments for one selected Model in Edit Mode. "
        "Shows temporary markers and returns a preview ID without applying any changes to the model.",
    ),
    PREVIEW_PATH_REPLACEMENT: (
        "--preview-path-module-replacement",
        "Preview swapping one installed flat-path module for the separate selected template. Checks neighboring "
        "seams, headroom, collidable overlaps, and matching named attachments. In Studio, ghost blocks and markers "
        "show the proposed location. Returns a preview ID only if the replacement passes.",
    ),
    APPLY_PATH_REPLACEMENT: (
        "--apply-path-module-replacement",
        "Apply a passing flat-path module replacement preview as one Studio Undo action. "
        "Call only after showing the preview and the user explicitly asks to apply it. "
        "Requires the exact studioId and previewId; keep both models selected. Rechecks the path before swapping.",
    ),
    TEST_PATH_REPLACEMENT: (
        "--test-path-module-replacement",
        "Walk an avatar across both ends of a passing flat-path replacement preview in both directions "
        "without jumping. Requires the exact studioId and previewId; keep both models selected. "
        "Starts a temporary Play Mode session and returns to Edit Mode, showing any failure positions. "
        "Use when the user requests a traversal test. The installed module is retained in Edit Mode.",
    ),
    TEST_GRADED_WALKWAY: (
        "--test-graded-walkway",
        "Walk a copy of the spawned avatar without jumping along the selected assembled graded walkway. "
        "Tests both directions on a linear route, all six trips through one T-junction, or all twelve trips "
        "through two linked junctions. A supported four-way pair can retry via a second corridor when blocked. "
        "Groups trips that encounter the same obstruction in the two-junction tests. "
        "Starts a temporary Play Mode session and returns to Edit Mode, showing any failure positions. "
        "Use when the user requests a graded walkway traversal test.",
    ),
    TEST_GATE_SCENARIOS: (
        "--test-gate-scenarios",
        "Test open gates, the primary gate closed, and both gates closed in one temporary Studio Play session. "
        "In Edit Mode, select a graded walkway with two corridors and two anchored gate parts. "
        "Each gate needs its StudAsset3DPrimaryClosed or StudAsset3DAlternateClosed Attachment at the closed pose. "
        "Walks 12 trips per scenario without jumping, checks collisions against the selected gates, "
        "and verifies their original poses after returning to Edit Mode. Allow up to six minutes.",
    ),
    "preview_asset_package": (
        "--preview-package",
        "Preview an editable .rbxm package for one selected Model in Edit Mode. "
        "Returns the suggested filename, contents, dependencies, and a preview ID if ready. "
        "This preview creates no file.",
    ),
    "apply_stud_repair": (
        "--apply-stud-repair",
        "Apply an active stud repair preview as one Studio Undo action, then verify the stud grid. "
        "Call only after showing the preview and the user explicitly asks to apply it. "
        "The same model must still be selected in the same Studio session.",
    ),
    "export_asset_package": (
        "--export-package",
        "Save an active asset package preview to the approved absolute .rbxm path. "
        "Call only after showing the preview and the user explicitly asks to export to this path. "
        "The same model must still be selected in the same Studio session. Checks reimport in Studio "
        "and verifies transferred bytes before creating the local package. Refuses existing files.",
    ),
}


@server.list_tools()
async def list_tools() -> list[types.Tool]:
    tools = [types.Tool(
        name=BLENDER_TOOL,
        description="Inspect selected Blender meshes in Object Mode through the enabled StudAsset3D add-on. "
                    "Reports size, origin, axes, UV and stud normal-map packing issues. "
                    "Use studded=false for an intentional smooth finish. Changes no Blender scene data.",
        inputSchema={
            "type": "object",
            "properties": {"blender": BLENDER_INPUT, "studded": STUDDED_INPUT},
            "additionalProperties": False,
        },
        outputSchema=REPORT_SCHEMA,
        annotations=READ_ONLY,
    ), types.Tool(
        name=IMPORT_TOOL,
        description="Compare one selected rigid Blender mesh and its selected Roblox Studio import. "
                    "Read only. Checks dimensions, relative pivot, front/up directions and identifiable texture "
                    "channels. Requires the intended studs per Blender unit. Check the actual Studio front axis "
                    "visually if it is not authored. Does not import, upload, or modify either asset.",
        inputSchema={
            "type": "object",
            "properties": {
                "blender": BLENDER_INPUT, "studio": STUDIO_INPUT, "studded": STUDDED_INPUT,
                "studs_per_unit": {"type": "number", "exclusiveMinimum": 0, "maximum": 1e6,
                                   "description": "Intended conversion from Blender geometry units to Roblox studs."},
                "studio_front": {**AXIS_INPUT, "description": "Observed front in MeshPart local axes. Omit to read the mesh's StudAsset3DFrontAxis attribute."},
                "studio_up": {**AXIS_INPUT, "default": "+Y", "description": "Observed up in MeshPart local axes. Defaults to +Y."},
            },
            "required": ["studs_per_unit"], "additionalProperties": False,
        },
        outputSchema=REPORT_SCHEMA,
        annotations=READ_ONLY,
    )]
    for name, (_, description) in TOOLS.items():
        required = []
        if name == FOCUS_TOOL:
            properties = FOCUS_INPUTS
            required = list(properties)
        elif name in ACTIONS:
            properties = dict(ACTION_INPUTS)
            if name == "export_asset_package":
                properties["output"] = OUTPUT_INPUT
            if name == EXPORT_RELEASE_FOLDER:
                properties["outputDirectory"] = RELEASE_DIRECTORY_INPUT
            if name == RETEST_WALKWAY:
                properties["jobIndex"] = {"type": "integer", "minimum": 1, "maximum": 40,
                                          "description": "One-based job number approved from the preview."}
            required = list(properties)
        else:
            properties = {"studio": STUDIO_INPUT}
        if name == BASELINE_TOOL:
            properties["output"] = {"type": "string", "minLength": 1,
                                    "description": "Absolute path to a new local .json baseline."}
            required = ["output"]
        if name == VERSION_TOOL:
            properties["baseline"] = {"type": "string", "minLength": 1,
                                      "description": "Absolute path to an existing StudAsset3D baseline .json."}
            properties["focus_attachment"] = {
                "type": "array", "minItems": 1, "items": {"type": "string"},
                "description": "Exact path segments of a changed attachment from the preceding report.",
            }
            required = ["baseline"]
        if name == "preview_asset_package":
            properties["allow_hosted"] = {
                "type": "boolean",
                "default": False,
                "description": "Keep hosted Roblox links only after the user reviews those dependencies and agrees.",
            }
        if name == PREVIEW_RELEASE_EXPORT:
            properties["outputDirectory"] = RELEASE_DIRECTORY_INPUT
            required = ["outputDirectory"]
        if name == PREVIEW_RELEASE_IMPORT:
            properties["files"] = {"type": "array", "minItems": 1, "items": {"type": "string", "minLength": 1},
                                   "description": "Absolute paths to the local StudAsset3D .rbxm files to verify."}
            required = ["files"]
        if name in {RELEASE_TOOL, PREVIEW_RELEASE_EXPORT}:
            properties["visual_reviewed"] = {
                "type": "array", "items": {"type": "string", "minLength": 1},
                "uniqueItems": True, "maxItems": 40,
                "description": "Exact Studio model paths whose listed visual checks were confirmed for the current revision.",
            }
        if name == PREVIEW_PATH_REPLACEMENT:
            properties["clearance_height"] = {
                "type": "number", "minimum": 1, "maximum": 30, "default": 6,
                "description": "Required avatar headroom in studs.",
            }
        tools.append(types.Tool(
            name=name,
            description=description,
            inputSchema={"type": "object", "properties": properties,
                         "required": required, "additionalProperties": False},
            outputSchema=REPORT_SCHEMA,
            annotations=types.ToolAnnotations(
                readOnlyHint=name in {"check_asset_folder", RELEASE_TOOL, PREVIEW_RETESTS,
                                      PREVIEW_RELEASE_EXPORT, PREVIEW_RELEASE_IMPORT},
                destructiveHint=name in {"apply_stud_repair", APPLY_PATH_REPLACEMENT}, openWorldHint=False,
            ),
        ))
    return tools


@server.call_tool()
async def call_tool(name: str, arguments: dict) -> types.CallToolResult:
    if name == BLENDER_TOOL:
        try:
            report = await inspect_blender_selection(**arguments)
        except (OSError, RuntimeError, ValueError) as error:
            report = {"status": "ERROR", "reason": blender_client["explain_error"](error)}
        return tool_result(report, check_error=True)
    if name == IMPORT_TOOL:
        return tool_result(await check_import(**arguments), check_error=True)

    flag, _ = TOOLS[name]
    is_action = name in ACTIONS
    try:
        if name == FOCUS_TOOL:
            scan_id = UUID(arguments["scanId"])
            command = [flag, str(scan_id), str(arguments["assetIndex"]), str(arguments["findingIndex"]),
                       "--studio=" + arguments["studioId"]]
        elif is_action:
            preview_id = UUID(arguments["previewId"])
            if name == RETEST_WALKWAY:
                command = [flag, str(preview_id), str(arguments["jobIndex"]), "--studio=" + arguments["studioId"]]
            else:
                command = [f"{flag}={preview_id}", "--studio=" + arguments["studioId"]]
            if name == "export_asset_package":
                output = arguments["output"]
                if not Path(output).is_absolute():
                    raise ValueError("Choose an absolute output path to a new .rbxm file.")
                command.append("--output=" + output)
        else:
            if name in VERSION_TOOLS:
                argument = "output" if name == BASELINE_TOOL else "baseline"
                command = [flag + "=" + arguments[argument]]
                command.extend("--focus-attachment=" + part for part in arguments.get("focus_attachment", []))
            elif name == PREVIEW_RELEASE_IMPORT:
                command = [f"{flag}={path}" for path in arguments["files"]]
            else:
                command = [flag]
            if "studio" in arguments:
                command.append("--studio=" + arguments["studio"])
            if name == "preview_asset_package" and arguments.get("allow_hosted"):
                command.append("--allow-hosted")
            if name in {RELEASE_TOOL, PREVIEW_RELEASE_EXPORT}:
                command.extend("--visual-reviewed=" + path for path in arguments.get("visual_reviewed", []))
            if name == PREVIEW_PATH_REPLACEMENT and "clearance_height" in arguments:
                height = arguments["clearance_height"]
                if not math.isfinite(height) or not 1 <= height <= 30:
                    raise ValueError("Use a headroom height from 1 to 30 studs.")
                command.append(f"--clearance-height={height}")
        if name in {PREVIEW_RELEASE_EXPORT, EXPORT_RELEASE_FOLDER}:
            directory = arguments["outputDirectory"]
            if not Path(directory).is_absolute():
                raise ValueError("Choose an absolute path to an existing local output directory.")
            command.append("--output-directory=" + directory)
        args = parser.parse_args(command)
        args.exact_studio_id = is_action or name == FOCUS_TOOL
        async with studio_lock:
            # Let Studio finish the action or restore Edit Mode if the MCP client cancels.
            with CancelScope(shield=True):
                report = await inspect_selection(args)
    except (OSError, RuntimeError, ValueError) as error:
        if name not in STRUCTURED_REPORT_TOOLS:
            raise
        report = {"status": "ERROR", "reason": str(error)}
        if isinstance(error, RuntimeError) and name == "apply_stud_repair":
            report["nextStep"] = "Check the stud grid in Studio before retrying Apply."
    return tool_result(report, check_error=name in STRUCTURED_REPORT_TOOLS)


async def check_import(*, studs_per_unit, blender=None, studio=None, studded=True,
                       studio_front=None, studio_up=None):
    if not math.isfinite(studs_per_unit) or not 0 < studs_per_unit <= 1e6:
        return {"status": "INVALID", "reason": "Provide an intended scale greater than 0 and at most 1,000,000 studs per Blender unit."}
    try:
        source = await inspect_blender_selection(blender=blender, studded=studded)
    except (OSError, RuntimeError, ValueError) as error:
        return {"status": "ERROR", "reason": blender_client["explain_error"](error), "side": "Blender"}
    if source["status"] in {"ERROR", "INVALID"}:
        return {"status": source["status"], "reason": source["reason"], "side": "Blender"}
    if len(source["objects"]) != 1 or source["ignoredNonMeshes"]:
        return {"status": "INVALID", "reason": "Select one rigid Blender mesh in Object Mode.", "side": "Blender"}

    obj = source["objects"][0]
    triangles = obj.get("triangles")
    if triangles is not None and (type(triangles) is not int or triangles < 1):
        return {"status": "INVALID", "reason": "The selected Blender mesh needs evaluated faces.", "side": "Blender"}
    # Cache the minimum source measurements used by the comparison for this Studio session.
    snapshot = {key: source[key] for key in ("status", "fileName", "issueCount", "reviewCount") if key in source}
    snapshot["objects"] = [{
        key: obj[key] for key in (
            "name", "triangles", "frontAxis", "frontWorld", "worldAxes", "boundsKind",
            "worldMinimum", "worldMaximum", "origin",
        ) if key in obj
    }]
    snapshot["objects"][0]["materials"] = [
        {key: material[key] for key in ("mapChannels", "mapChannelsComplete") if key in material}
        for material in obj["materials"]
    ]
    snapshot["findings"] = [
        {key: finding.get(key) for key in ("severity", "code", "message")}
        for finding in source["findings"][:12]
    ]
    options = {"source": snapshot, "studsPerUnit": studs_per_unit}
    if studio_front is not None:
        options["front"] = studio_front
    if studio_up is not None:
        options["up"] = studio_up
    args = parser.parse_args(["--studio=" + studio] if studio else [])
    try:
        async with studio_lock:
            target = await inspect_selection(args, import_options=options)
    except (OSError, RuntimeError, ValueError) as error:
        return {"status": "ERROR", "reason": str(error), "side": "Studio"}

    compare = runpy.run_path(str(Path(__file__).with_name("compare-import-measurements.py")))["compare"]
    return compare(source, target, studs_per_unit=studs_per_unit)


def tool_result(report, *, check_error):
    return types.CallToolResult(
        content=[types.TextContent(type="text", text=json.dumps(report, ensure_ascii=False))],
        structuredContent=report,
        isError=check_error and report["status"] in ("ERROR", "INVALID", "BLOCKED", "PARTIAL_EXPORT"),
    )


async def main():
    async with stdio_server() as (read_stream, write_stream):
        await server.run(read_stream, write_stream, server.create_initialization_options())


if __name__ == "__main__":
    asyncio.run(main())
