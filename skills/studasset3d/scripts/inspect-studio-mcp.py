"""Inspect, repair, package, or test the selected asset or folder through Roblox Studio MCP."""

import argparse
import asyncio
import base64
import ctypes
import hashlib
import json
import os
from pathlib import Path, PureWindowsPath
import re
import runpy
import subprocess
import sys
import tempfile
from uuid import UUID, uuid4

traversal_history = runpy.run_path(str(Path(__file__).with_name("studio-traversal-history.py")))
check_glb_backup = runpy.run_path(str(Path(__file__).with_name("check-local-glb-backup.py")))["check"]
glb_import_history = runpy.run_path(str(Path(__file__).with_name("studio-glb-import-history.py")))


class StudioToolRejected(RuntimeError):
    """Studio MCP explicitly rejected a tool call."""


def studio_mcp_executable():
    if sys.platform == "win32" and os.environ.get("LOCALAPPDATA"):
        versions = Path(os.environ["LOCALAPPDATA"]) / "Roblox" / "Versions"
        candidates = [path for path in versions.glob("*/StudioMCP.exe") if path.is_file()]
        if candidates:
            return max(candidates, key=lambda path: path.stat().st_mtime)
    if sys.platform == "darwin":
        executable = Path("/Applications/RobloxStudio.app/Contents/MacOS/StudioMCP")
        if executable.is_file():
            return executable
    raise RuntimeError("Roblox Studio MCP executable was not found in the standard installation.")


def select_studio(studios, target, *, id_only=False):
    if not studios:
        raise RuntimeError("No Studio is connected. Open the intended place and enable Studio as MCP server.")
    if id_only:
        matches = [studio for studio in studios if studio["id"] == target]
        if len(matches) != 1:
            raise RuntimeError("The original Studio session is no longer connected. Start again in the intended place.")
    elif target:
        matches = [studio for studio in studios if any(
            str(studio.get(field, "")).casefold() == target.casefold() for field in ("id", "name", "file")
        )]
    else:
        matches = studios
    if len(matches) != 1:
        options = ", ".join(f"{studio['name']} ({studio['id']})" for studio in studios)
        raise RuntimeError(f"Choose one connected Studio with --studio. Available: {options}")
    studio = matches[0]
    if studio.get("mode") != "Edit":
        raise RuntimeError(f"{studio['name']} must be in Edit Mode. Stop the playtest before checking.")
    return studio


def inspection_code(args):
    scripts = Path(__file__).resolve().parent
    structure = (scripts / "inspect-studio-asset.luau").read_text(encoding="utf-8")
    studs = (scripts / "check-studio-studs.luau").read_text(encoding="utf-8")
    selection = (scripts / "inspect-selected-studio-model.luau").read_text(encoding="utf-8")
    repair = (scripts / "repair-selected-studio-studs.luau").read_text(encoding="utf-8")
    kind_literal = json.dumps(args.kind) if args.kind else "nil"
    preview_literal = json.dumps(str(args.apply_stud_repair)) if args.apply_stud_repair else "nil"
    return (
        "local checkedModel, quiet = ...\n"
        f"local kind = {kind_literal}\n"
        f"local previewRepair = {str(args.preview_stud_repair).lower()}\n"
        f"local approvedPreview = {preview_literal}\n"
        f"local function inspectStructure(...)\n{structure}\nend\n"
        f"local function loadStudChecker(...)\nlocal script = nil\n{studs}\nend\n"
        + repair + "\n" + selection
    )


def asset_package_loader():
    module = Path(__file__).with_name("package-studio-asset.luau").read_text(encoding="utf-8")
    return f"local function loadAssetPackage()\n{module}\nend\n"


def package_loaders():
    transfer = Path(__file__).with_name("package-studio-transfer.luau").read_text(encoding="utf-8")
    return (asset_package_loader() + glb_import_loader()
            + f"local function loadPackageTransfer()\n{transfer}\nend\n")


def glb_import_loader():
    module = Path(__file__).with_name("track-studio-glb-import.luau").read_text(encoding="utf-8")
    return f"local function loadGlbImport()\n{module}\nend\n"


def glb_settings_args(args):
    settings = {"studsPerUnit": args.import_scale, "pivot": args.import_pivot, "front": args.import_front}
    if all(value is None for value in settings.values()):
        return None
    if not (args.record_glb_import or args.preview_glb_restore):
        raise ValueError("GLB settings require --record-glb-import or --preview-glb-restore.")
    if not glb_import_history["valid_settings"](settings):
        raise ValueError("Supply a valid import scale, pivot setting, and world front together.")
    return settings


async def track_glb_import(args, studio, run_studio, settings):
    if args.begin_glb_import:
        action, import_id, file = "begin", str(uuid4()), args.begin_glb_import
    else:
        token, file = args.record_glb_import
        action, import_id = "record", str(UUID(token))
    checked = check_glb_backup(file, {"geometry"})
    if checked["status"] != "LOCAL_GLB_CANDIDATE":
        return {"status": "BLOCKED", "sourceGlb": checked,
                "reason": "Choose the same valid local GLB used in the Importer."}
    file_key = hashlib.sha256(os.fsencode(os.path.normcase(checked["file"]))).hexdigest()
    place = glb_import_history["place_key"](studio) if action == "record" else None
    options = {"importId": import_id, "sha256": checked["sha256"], "fileKey": file_key, "persist": place is not None}
    if settings is not None:
        options["settings"] = settings
    report = await run_studio(glb_import_code(action, options))
    report["sourceGlb"] = checked
    if report["status"] != "IMPORT_FILE_RECORDED":
        return report

    entry = report.pop("historyEntry", None)
    report["storage"] = "session"
    if place is None:
        report["storageReason"] = "Studio did not identify a saved local file or a published place."
    elif not glb_import_history["store"](place, entry):
        report["storageReason"] = "Could not write the local GLB import history."
    else:
        try:
            link = await run_studio(glb_import_code("link", {"importId": import_id}))
        except (OSError, RuntimeError, ValueError, TimeoutError):
            report["storageReason"] = "Studio did not confirm the saved model reference. Check the package preview."
        else:
            if link["status"] == "LINKED":
                report["storage"] = "local"
            else:
                report["storageReason"] = link["reason"]
    return report


def glb_import_code(action, options):
    return asset_package_loader() + glb_import_loader() + (
        f"return game:GetService('HttpService'):JSONEncode(loadGlbImport().{action}({luau_json(options)}))"
    )


def package_code(args, transfer_id):
    action = Path(__file__).with_name("package-selected-studio-model.luau").read_text(encoding="utf-8")
    preview_literal = json.dumps(str(args.export_package)) if args.export_package else "nil"
    return package_loaders() + (
        f"local allowHosted = {str(args.allow_hosted).lower()}\n"
        f"local approvedPreview = {preview_literal}\n"
        f"local transferId = {json.dumps(transfer_id)}\n"
        + action
    )


def release_package_code(action, options):
    source = Path(__file__).with_name("package-studio-release-folder.luau").read_text(encoding="utf-8")
    return package_loaders() + (
        f"local releasePackage = (function()\n{source}\nend)()\n"
        f"return game:GetService('HttpService'):JSONEncode(releasePackage.{action}({luau_json(options)}))"
    )


def suggested_filename(model_name):
    safe = re.sub(r'[<>:"/\\|?*\x00-\x1f]', "_", model_name).strip(" .")[:64].rstrip(" .")
    return f"StudAsset3D-{safe or 'Asset'}.rbxm"


def glb_source(portability, studio):
    source = portability.get("glbImport", {"status": "NO_RECORD"})
    if source["status"] != "LOOKUP":
        return source
    entry = glb_import_history["load"](studio, source["historyId"])
    if entry is None:
        return source.get("session") or {"status": "NO_RECORD"}
    review = {"status": "STALE", "recordedAt": entry["recordedAt"], "storage": "local"}
    if source.get("meshMatches") and source.get("revision") == entry["revision"]:
        review.update(status="RECORDED", sha256=entry["sha256"])
        if "settings" in entry:
            review["settings"] = entry["settings"]
    return review


def add_glb_backup(portability, studio, candidate=None):
    source = glb_source(portability, studio)
    portability["glbImport"] = source
    components = portability["components"]
    mesh_depends_on_content = any(
        item["class"] == "MeshPart" and item["component"] == "geometry"
        and item["location"] not in {"STUDIO_RESOURCE", "UNASSIGNED"}
        for item in components
    )
    if not mesh_depends_on_content:
        if candidate is not None or source["status"] == "STALE":
            portability["backupGlb"] = {
                "status": "NOT_APPLICABLE", "reason": "No linked or place-scoped MeshPart geometry was found.",
                "sourceMatch": {key: value for key, value in source.items() if key != "sha256"},
            }
        return
    required = {"geometry"} | {
        item["component"] for item in components
        if item["class"] in {"MeshPart", "SurfaceAppearance"} and item["location"] != "UNASSIGNED"
    }
    if candidate is None:
        backup = {
            "status": "SUGGESTED",
            "reason": "Keep the matching local Blender GLB with embedded geometry and images for reimport.",
        }
    else:
        backup = check_glb_backup(candidate, required)
    backup["requiredComponents"] = sorted(required)
    status = source["status"]
    if status == "RECORDED":
        if candidate is None:
            status = "NO_CANDIDATE"
        elif "sha256" not in backup:
            status = "UNVERIFIED"
        else:
            status = "MATCH" if backup["sha256"] == source["sha256"] else "MISMATCH"
    backup["sourceMatch"] = {"status": status}
    for key in ("recordedAt", "storage", "settings"):
        if key in source:
            backup["sourceMatch"][key] = source[key]
    portability["backupGlb"] = backup


async def preview_glb_restore(file, studio, run_studio, verified_settings):
    report = await run_studio(glb_import_code("previewRestore", {}))
    if report["status"] != "MEASURED":
        return report

    portability = report.pop("portability")
    add_glb_backup(portability, studio, file)
    backup = portability["backupGlb"]
    report["sourceGlb"] = backup
    source_status = backup["sourceMatch"]["status"]
    if source_status == "MISMATCH":
        report.update(status="BLOCKED", reason="This GLB is different from the recorded import file.")
    elif backup["status"] != "LOCAL_GLB_CANDIDATE":
        report.update(status="BLOCKED", reason=backup.get("reason", "The GLB is missing required embedded data."))
    elif source_status == "STALE":
        report.update(status="BLOCKED", reason="The selected model's mesh or texture references changed since import.")
    elif source_status != "MATCH":
        report.update(status="BLOCKED", reason="The selected model has no verified GLB import record.")
    else:
        recorded_settings = backup["sourceMatch"].get("settings")
        if recorded_settings is None:
            report.update(settingsStatus="NOT_RECORDED", settingsMessage="Settings not recorded")
            if verified_settings is None:
                report.update(status="MANUAL_SETTINGS_REQUIRED",
                              reason="Verify the import scale, pivot, and intended front manually before reimporting.")
                return report
        elif verified_settings is not None and verified_settings != recorded_settings:
            report.update(status="BLOCKED", reason="The supplied settings differ from the recorded import settings.")
            return report
        else:
            report["settingsStatus"] = "RECORDED"
        report.update(status="RESTORE_PREVIEW", importMode="NEW_MODEL", uploadToRoblox=False,
                      importSettings=recorded_settings if recorded_settings is not None else verified_settings,
                      settingsSource="history" if recorded_settings is not None else "manual")
    return report


async def verify_glb_restore(args, run_studio):
    options = {"sourceModel": args.verify_glb_restore or args.save_glb_restore_baseline}
    if args.source_local_front:
        options["sourceFront"] = args.source_local_front
    if args.restored_local_front:
        options["restoredFront"] = args.restored_local_front
    compare = runpy.run_path(str(Path(__file__).with_name("compare-import-measurements.py")))["compare_glb_restore"]
    if args.recheck_glb_restore:
        measurement = await run_studio(restore_baseline_code("recheck", {}))
        report = compare(measurement, expected_front=measurement.get("expectedFront"))
        report.update({key: measurement[key] for key in ("visualReview", "reviewId") if key in measurement})
        return report
    if not args.save_glb_restore_baseline:
        measurement = await run_studio(
            importer_code() + f"local report = loadStudioImport().measureRestorePair({luau_json(options)})\n"
            "return game:GetService('HttpService'):JSONEncode(report)"
        )
        return compare(measurement, expected_front=args.restore_front)

    capture_id = str(uuid4())
    options["captureId"] = capture_id
    measurement = await run_studio(restore_baseline_code("capture", options))
    comparison = compare(measurement, expected_front=args.restore_front)
    if comparison["status"] != "PASS":
        return {**comparison, "baselineStatus": "NOT_SAVED"}
    saved = await run_studio(restore_baseline_code(
        "save", {"captureId": capture_id, "expectedFront": args.restore_front}
    ))
    return {**saved, "comparison": comparison}


def restore_baseline_loader():
    module = Path(__file__).with_name("studio-glb-restore-baseline.luau").read_text(encoding="utf-8")
    return f"local function loadGlbRestoreBaseline()\n{module}\nend\n"


def restore_baseline_code(action, options):
    with_package = action in {"recheck", "recordVisual"}
    package_loader = asset_package_loader() if with_package else ""
    package = "loadAssetPackage()" if with_package else "nil"
    return importer_code() + package_loader + restore_baseline_loader() + (
        f"local report = loadGlbRestoreBaseline()(loadStudioImport(), {json.dumps(action)}, {luau_json(options)}, {package})\n"
        "return game:GetService('HttpService'):JSONEncode(report)"
    )


async def save_package(destination, report, run_studio, transfer_id):
    size = report["bytes"]
    length = report.pop("encodedLength")
    digest = report["sha256"]
    if size < 8 or length != 4 * ((size + 2) // 3):
        raise RuntimeError("Studio returned invalid package lengths.")

    key = f"_G.StudAsset3DPackageMcp.transfers[{json.dumps(transfer_id)}]"
    chunk_size = 20_000
    temporary = None
    hasher = hashlib.sha256()
    received = 0
    try:
        with tempfile.NamedTemporaryFile(dir=destination.parent, prefix=".studasset3d-", delete=False) as output:
            temporary = Path(output.name)
            for start in range(0, length, chunk_size):
                end = min(start + chunk_size, length)
                chunk = await run_studio(
                    f"local data = {key}; assert(data, 'The Studio export expired.'); "
                    "return game:GetService('HttpService'):JSONEncode("
                    f"{{data = string.sub(data, {start + 1}, {end})}})"
                )
                if len(chunk["data"]) != end - start:
                    raise RuntimeError("An incomplete Studio package chunk was received.")
                decoded = base64.b64decode(chunk["data"], validate=True)
                if start == 0 and not decoded.startswith(b"<roblox!"):
                    raise RuntimeError("Studio did not return a binary Roblox model.")
                output.write(decoded)
                hasher.update(decoded)
                received += len(decoded)
            if received != size or hasher.hexdigest() != digest:
                raise RuntimeError("The downloaded package did not match Studio's verified bytes.")
            output.flush()
            os.fsync(output.fileno())

        publish_new_file(temporary, destination)
        report.update(status="EXPORTED", output=str(destination))
    finally:
        if temporary is not None:
            temporary.unlink(missing_ok=True)


async def transfer_package(code, destination, run_studio, transfer_id):
    key = f"_G.StudAsset3DPackageMcp.transfers[{json.dumps(transfer_id)}]"
    try:
        report = await run_studio(code)
        if report["status"] == "PACKAGE_READY":
            await save_package(destination, report, run_studio, transfer_id)
        return report
    finally:
        try:
            await run_studio(f"if _G.StudAsset3DPackageMcp then {key} = nil end; return 'true'")
        except (OSError, RuntimeError, ValueError):
            pass  # Studio also expires incomplete transfers.


def publish_new_file(temporary, destination):
    # Publish a complete file without replacing an existing file, even if another writer wins the race.
    if os.name == "nt":
        temporary.rename(destination)
    else:
        os.link(temporary, destination)


def output_destination(output, suffix):
    if output is None:
        raise ValueError(f"Supply a new {suffix} output path in an existing directory.")
    output = output.expanduser()
    if output.suffix.lower() != suffix:
        raise ValueError(f"The output must have the {suffix} extension.")
    if os.name == "nt":
        windows_device_path = output.drive.startswith(("\\\\?\\", "\\\\.\\"))
        reserved_name = PureWindowsPath(output.name).is_reserved()
        if windows_device_path or reserved_name or re.search(r'[<>:"/\\|?*\x00-\x1f]', output.name):
            raise ValueError(f"The output must be a regular {suffix} filename.")
        require_local_windows_drive(output.absolute(), suffix)
    directory = output.parent.resolve(strict=True)
    if os.name == "nt":
        require_local_windows_drive(directory, suffix)
    if not directory.is_dir():
        raise NotADirectoryError(f"The output directory is not a directory: {directory}")
    destination = directory / output.name
    if os.path.lexists(destination):
        raise FileExistsError(f"The output already exists: {destination}")
    return destination


def require_local_windows_drive(path, suffix):
    drive_remote = 4
    if path.drive.startswith("\\\\") or ctypes.windll.kernel32.GetDriveTypeW(str(path.anchor)) == drive_remote:
        raise ValueError(f"Choose a local {suffix} path instead of a network share.")


def release_output_directory(directory):
    if directory is None or not directory.is_absolute():
        raise ValueError("Choose an absolute path to an existing local output directory.")
    if os.name == "nt":
        require_local_windows_drive(directory, ".rbxm")
    resolved = directory.resolve(strict=True)
    if os.name == "nt":
        require_local_windows_drive(resolved, ".rbxm")
    if not resolved.is_dir():
        raise NotADirectoryError(f"The output is not a directory: {resolved}")
    return resolved


def release_filenames(assets, directory):
    used_names = {entry.name.casefold() for entry in directory.iterdir()}
    jobs = []
    for index, asset in enumerate(assets, 1):
        if asset["readiness"] != "READY":
            continue
        name = suggested_filename(asset["name"])
        stem = Path(name).stem
        count = 2
        while name.casefold() in used_names:
            name = f"{stem}-{count}.rbxm"
            count += 1
        used_names.add(name.casefold())
        jobs.append({"index": index, "path": asset["path"], "filename": name})
    return jobs


def placed_path_code(filename, height):
    module = (Path(__file__).resolve().parent / filename).read_text(encoding="utf-8")
    height_literal = str(height) if height is not None else "nil"
    return (
        f"local function loadPath()\n{module}\nend\n"
        f"local report = loadPath()(model, 'inspectPlaced', {height_literal}, not quiet)\n"
        "return game:GetService('HttpService'):JSONEncode(report)"
    )


def path_replacement_code(args):
    scripts = Path(__file__).resolve().parent
    grid = (scripts / "preview-path-grid.luau").read_text(encoding="utf-8")
    replacement = (scripts / "replace-studio-path-module.luau").read_text(encoding="utf-8")
    options = {"clearance": args.clearance_height or 6}
    if args.apply_path_module_replacement:
        options["previewId"] = str(args.apply_path_module_replacement)
    if args.test_path_module_replacement:
        options["prepareTraversalId"] = str(args.test_path_module_replacement)
    return (
        (path_traversal_fingerprint_code() if args.test_path_module_replacement else "")
        + f"local function loadGrid()\n{grid}\nend\n"
        f"local function loadReplacement()\n{replacement}\nend\n"
        f"local report = loadReplacement()(loadGrid(), {luau_json(options)})\n"
        "return game:GetService('HttpService'):JSONEncode(report)"
    )


def luau_json(options):
    payload = json.dumps(options, ensure_ascii=False, allow_nan=False)
    equals = "="
    while f"]{equals}]" in payload:
        equals += "="
    return f"game:GetService('HttpService'):JSONDecode([{equals}[{payload}]{equals}])"


def importer_code():
    module = Path(__file__).resolve().with_name("measure-studio-import.luau").read_text(encoding="utf-8")
    return f"local function loadStudioImport()\n{module}\nend\n"


def import_rotation_code(preview_id):
    module = Path(__file__).with_name("align-studio-import.luau").read_text(encoding="utf-8")
    approved = json.dumps(str(preview_id)) if preview_id else "nil"
    return (
        importer_code() + f"local function loadRotation()\n{module}\nend\n"
        f"local report = loadRotation()(loadStudioImport(), {approved})\n"
        "return game:GetService('HttpService'):JSONEncode(report)"
    )


def seat_import_loaders():
    scripts = Path(__file__).resolve().parent
    inspection = (scripts / "inspect-studio-asset.luau").read_text(encoding="utf-8")
    placement = (scripts / "seat-studio-import.luau").read_text(encoding="utf-8")
    viewport = (scripts / "seat-studio-import-viewport.luau").read_text(encoding="utf-8")
    return (
        f"local function inspectStructure(...)\n{inspection}\nend\n"
        f"local move = (function()\n{placement}\nend)()\n"
        f"local viewport = (function()\n{viewport}\nend)()\n"
        "local function openSeat(approved, finding, testRecording)\n"
        "    return move(inspectStructure, approved, viewport, finding, testRecording)\nend\n"
    )


def seat_import_code(preview_id):
    approved = json.dumps(str(preview_id)) if preview_id else "nil"
    return seat_import_loaders() + (
        f"return game:GetService('HttpService'):JSONEncode(openSeat({approved}))"
    )


def import_visual_loaders():
    module = Path(__file__).with_name("review-studio-import-visual.luau").read_text(encoding="utf-8")
    return (
        importer_code() + asset_package_loader()
        + f"local makeImportVisualReviews = (function()\n{module}\nend)()\n"
        "local studioImport = loadStudioImport()\n"
        "local importVisualReviews = makeImportVisualReviews(loadAssetPackage(), studioImport)\n"
    )


def import_visual_code(view):
    module = Path(__file__).with_name("focus-studio-import-visual.luau").read_text(encoding="utf-8")
    return (
        import_visual_loaders() + f"local function loadVisual()\n{module}\nend\n"
        f"local report = loadVisual()(studioImport, importVisualReviews, {json.dumps(view)})\n"
        "return game:GetService('HttpService'):JSONEncode(report)"
    )


def record_import_visual_code(review_id, verdict, reason):
    options = {"reviewId": str(UUID(review_id)), "verdict": verdict, "reason": reason}
    return import_visual_loaders() + (
        f"local report = importVisualReviews.record({luau_json(options)})\n"
        "return game:GetService('HttpService'):JSONEncode(report)"
    )


def attach_import_comparison(report, studio):
    compare = runpy.run_path(str(Path(__file__).with_name("compare-import-measurements.py")))["compare"]
    measurement = report.pop("measurement")
    measurement.update(studio=studio["name"], studioId=studio["id"])
    report["comparison"] = compare(report.pop("source"), measurement, studs_per_unit=report.pop("studsPerUnit"))


def version_code(options):
    module = Path(__file__).resolve().with_name("compare-studio-asset-version.luau").read_text(encoding="utf-8")
    return (
        f"local function loadVersionCheck()\n{module}\nend\n"
        f"local report = loadVersionCheck()({luau_json(options)})\n"
        "return game:GetService('HttpService'):JSONEncode(report)"
    )


def write_baseline(destination, data):
    temporary = None
    try:
        with tempfile.NamedTemporaryFile(dir=destination.parent, prefix=".studasset3d-", delete=False) as output:
            temporary = Path(output.name)
            output.write(data)
            output.flush()
            os.fsync(output.fileno())
        publish_new_file(temporary, destination)
    finally:
        if temporary is not None:
            temporary.unlink(missing_ok=True)


def motion_code(stage, options):
    scripts = Path(__file__).resolve().parent
    source = (scripts / "check-selected-animal-motion.luau").read_text(encoding="utf-8")
    loaders = ""
    if stage == "play":
        motion = (scripts / "control-animal-motion.luau").read_text(encoding="utf-8")
        checker = (scripts / "check-animal-motion.luau").read_text(encoding="utf-8")
        loaders = f"local function loadMotion()\n{motion}\nend\nlocal function loadMotionCheck()\n{checker}\nend\n"
    return (
        f'local motionStage = "{stage}"\n'
        f'local options = {luau_json(options)}\n'
        + loaders + source
    )


def path_traversal_fingerprint_code():
    source = Path(__file__).with_name("fingerprint-studio-path-module.luau").read_text(encoding="utf-8")
    return f"local fingerprintPathModule = (function()\n{source}\nend)()\n"


def graded_traversal_loader():
    source = Path(__file__).with_name("test-studio-graded-traversal.luau").read_text(encoding="utf-8")
    return f"local gradedTraversal = (function()\n{source}\nend)()\n"


def gate_scenarios_loader():
    source = Path(__file__).with_name("test-studio-gate-scenarios.luau").read_text(encoding="utf-8")
    return f"local gateScenarios = (function()\n{source}\nend)()\n"


def traversal_evidence_loader():
    source = Path(__file__).with_name("studio-traversal-evidence.luau").read_text(encoding="utf-8")
    return path_traversal_fingerprint_code() + gate_scenarios_loader() + (
        f"local traversalEvidence = (function()\n{source}\nend)()\n"
    )


def graded_traversal_prepare_loaders():
    checker = Path(__file__).with_name("preview-graded-path.luau").read_text(encoding="utf-8")
    return (
        f"local function loadGraded()\n{checker}\nend\n"
        + graded_traversal_loader() + traversal_evidence_loader()
    )


def graded_traversal_prepare_code(*, gate_scenarios=False):
    if gate_scenarios:
        run = "gateScenarios.prepare(gradedTraversal, loadGraded())"
    else:
        run = "gradedTraversal('prepare', nil, loadGraded())"
    return graded_traversal_prepare_loaders() + (
        f"local prepared = {run}\n"
        "if prepared.status == 'READY' then\n"
        "    local captured = traversalEvidence.capture(prepared)\n"
        "    prepared.revision = captured.revision\n"
        "    prepared.revisionError = captured.reason\n"
        "end\n"
        "return game:GetService('HttpService'):JSONEncode(prepared)"
    )


def retest_code(action, options):
    source = Path(__file__).with_name("preview-studio-walkway-retests.luau").read_text(encoding="utf-8")
    return graded_traversal_prepare_loaders() + (
        f"local retests = (function()\n{source}\nend)()\n"
        f"return game:GetService('HttpService'):JSONEncode(retests.{action}({luau_json(options)}))"
    )


def path_traversal_code(phase, token, prepared, *, graded=False, report=None):
    source = Path(__file__).with_name("test-studio-path-traversal.luau").read_text(encoding="utf-8")
    options = {"phase": phase, "token": token, "prepared": prepared}
    loaders = path_traversal_fingerprint_code()
    if graded:
        options["graded"] = True
        loaders += graded_traversal_loader()
    if "gates" in prepared:
        loaders += gate_scenarios_loader()
    if report is not None:
        options["report"] = report
    return loaders + f"local traversalOptions = {luau_json(options)}\n" + source


def selection_code(args, *, release_scan=False, retest_preview_id=None, seat_refresh_id=None):
    release = args.check_release or release_scan or seat_refresh_id is not None
    scripts = Path(__file__).resolve().parent
    router = (scripts / "check-studio-selection.luau").read_text(encoding="utf-8")
    folder = "local checkFolder = nil\n"
    if args.check_folder or release or args.focus_folder_finding:
        options = {"scanId": str(uuid4())}
        if retest_preview_id is not None:
            options["retestPreviewId"] = retest_preview_id
        if seat_refresh_id is not None:
            options["seatRefreshId"] = str(UUID(seat_refresh_id))
        if args.focus_folder_finding:
            scan_id, asset_index, finding_index = args.focus_folder_finding
            asset_index, finding_index = int(asset_index), int(finding_index)
            if not 1 <= asset_index <= 40 or not 1 <= finding_index <= 6:
                raise ValueError("Choose asset and finding numbers from the folder results.")
            options = {"scanId": str(UUID(scan_id)), "assetIndex": asset_index, "findingIndex": finding_index}
            if getattr(args, "preview_seat_finding", False):
                options["previewSeat"] = True
        source = (scripts / "check-studio-folder.luau").read_text(encoding="utf-8")
        release_loaders = ""
        release_inputs = ""
        if release:
            release_loaders = import_visual_loaders() + traversal_evidence_loader() + restore_baseline_loader() + (
                'local readRestore = loadGlbRestoreBaseline()(studioImport, "releaseReader", nil, loadAssetPackage())\n'
            )
            release_inputs = ", studioImport.pairedMeasurement, traversalEvidence, importVisualReviews, readRestore"
        preview_loaders = ""
        if options.get("previewSeat"):
            preview_loaders = seat_import_loaders() + (
                "local function openSeatFinding(finding) return openSeat(nil, finding) end\n"
            )
            release_inputs = ", nil, nil, nil, nil, openSeatFinding"
        folder = (
            release_loaders + preview_loaders
            + f"local function loadFolderCheck()\n{source}\nend\n"
            f"local folderOptions = {luau_json(options)}\n"
            f"local function checkFolder(inspectModel) return loadFolderCheck()(inspectModel, folderOptions{release_inputs}) end\n"
        )
    return (
        f"local pathOnly = {str(args.check_path).lower()}\n"
        f"local function checkAsset(...)\n{inspection_code(args)}\nend\n"
        f"local function checkPath(model, quiet)\n{placed_path_code('preview-path-grid.luau', args.clearance_height or 6)}\nend\n"
        f"local function checkGradedPath(model, quiet)\n{placed_path_code('preview-graded-path.luau', args.clearance_height)}\nend\n"
        f"local function prepareMotion()\n{motion_code('prepare', {})}\nend\n"
        + folder + router
    )


async def wait_for_studio_mode(studio, call_tool, datamodel):
    for _ in range(80):
        connected = (await call_tool("list_roblox_studios", {}))["studios"]
        for entry in connected:
            if entry["id"] != studio["id"]:
                continue
            if datamodel == "Edit" and entry.get("mode") == "Edit":
                return
            if datamodel == "Server" and entry.get("mode") != "Edit" and "Server" in entry.get("state", ""):
                return
        await asyncio.sleep(0.25)
    raise RuntimeError(f"{studio['name']} did not reach {datamodel} Mode.")


async def stop_traversal_play(studio, call_tool):
    stop = {"studio_id": studio["id"], "is_start": False}
    for attempt in range(2):
        try:
            await call_tool("start_stop_play", stop, decode_json=False)
        except (OSError, RuntimeError, ValueError):
            pass  # Studio can stop even if its reply was lost or a stop is already pending.
        try:
            await wait_for_studio_mode(studio, call_tool, "Edit")
            return
        except RuntimeError:
            if attempt == 1:
                raise
            studios = (await call_tool("list_roblox_studios", {}))["studios"]
            mode = next((entry.get("mode") for entry in studios if entry["id"] == studio["id"]), None)
            if mode == "Edit":
                return
            if mode != "Play":
                raise


def summarize_gate_scenarios(report, prepared):
    expected_cases = {
        "open": "primaryPassed",
        "primaryClosed": "alternatePassed",
        "bothClosed": "blockedOnBoth",
    }
    cross_outcomes = {
        ("PASS", (("PASS", None),)): "primaryPassed",
        ("PASS", (("BLOCKED", "primary"), ("PASS", None))): "alternatePassed",
        ("BLOCKED", (("BLOCKED", "primary"), ("BLOCKED", "alternate"))): "blockedOnBoth",
    }
    expected_trips = {
        (trip["fromPort"], trip["toPort"]): trip["fromLanding"] == trip["toLanding"]
        for trip in prepared["trips"]
    }
    scenarios = report["scenarios"]
    if [scenario["case"] for scenario in scenarios] != list(expected_cases):
        report.update(status="INCOMPLETE", reason="Not every gate scenario was measured in order.")
        return None

    for scenario in scenarios:
        expected_cross = expected_cases[scenario["case"]]
        counts = {"localPassed": 0, "primaryPassed": 0, "alternatePassed": 0, "blockedOnBoth": 0, "jumps": 0}
        remaining = set(expected_trips)
        unexpected = []
        timed_out = []
        for trip in scenario.get("directions", ()):
            key = (trip.get("fromPort"), trip.get("toPort"))
            valid = key in remaining
            remaining.discard(key)
            jumps = trip["jumps"]
            counts["jumps"] += jumps
            if expected_trips.get(key):
                outcome = "localPassed" if trip["status"] == "PASS" else None
                expected = "localPassed"
            else:
                attempts = tuple((attempt["status"], attempt.get("gate")) for attempt in trip.get("attempts", ()))
                outcome = cross_outcomes.get((trip["status"], attempts))
                expected = expected_cross
            if valid and outcome and jumps == 0:
                counts[outcome] += 1
            if not valid or outcome != expected or jumps:
                if valid and jumps == 0 and trip["status"] in ("TIMED_OUT", "NOT_RUN"):
                    timed_out.append(trip["direction"])
                else:
                    unexpected.append(trip["direction"])

        scenario["summary"] = counts
        missing = [f"{origin} to {target}" for origin, target in sorted(remaining)]
        scenario["unexpectedTrips"] = unexpected + timed_out + missing
        scenario["expectation"] = (
            "ISSUE" if unexpected else "INCOMPLETE" if timed_out or missing else "PASS"
        )

    report["status"] = next(
        (status for status in ("ISSUE", "INCOMPLETE") if any(case["expectation"] == status for case in scenarios)),
        "PASS",
    )
    return next((case for case in scenarios if case["expectation"] == "ISSUE"),
                next((case for case in scenarios if case["expectation"] == "INCOMPLETE"), scenarios[-1]))


def traversal_release_summary(report, gate_scenarios):
    evidence = {
        "status": report["status"],
        "mode": "gate_scenarios" if gate_scenarios else "graded_walkway",
        "rigType": report.get("rigType"),
    }
    if gate_scenarios:
        evidence["scenarios"] = [
            {"case": phase["case"], "status": phase["expectation"], **phase["summary"]}
            for phase in report.get("scenarios", ()) if "expectation" in phase
        ]
        directions = [trip for phase in report.get("scenarios", ()) for trip in phase.get("directions", ())]
    else:
        directions = report["directions"]
    evidence.update(
        directionCount=len(directions),
        passed=sum(trip["status"] == "PASS" for trip in directions),
        blocked=sum(trip["status"] == "BLOCKED" for trip in directions),
        jumps=sum(trip["jumps"] for trip in directions),
    )
    return evidence


async def test_path_traversal(args, studio, call_tool, run_studio, *, prepared=None):
    token = str(uuid4())
    gate_scenarios = args.test_gate_scenarios or (prepared is not None and "gates" in prepared)
    graded = args.test_graded_walkway or gate_scenarios or prepared is not None
    if prepared is None:
        prepare = graded_traversal_prepare_code(gate_scenarios=gate_scenarios) if graded else path_replacement_code(args)
        prepared = await run_studio(prepare)
    if prepared["status"] != "READY":
        return prepared

    studio_id = studio["id"]
    may_have_started = True
    try:
        try:
            await call_tool("start_stop_play", {"studio_id": studio_id, "is_start": True}, decode_json=False)
        except StudioToolRejected:
            may_have_started = False
            raise
        await wait_for_studio_mode(studio, call_tool, "Server")
        report = await run_studio(path_traversal_code("play", token, prepared, graded=graded), "Server")
        if report["status"] == "STARTED":
            poll = path_traversal_code("poll", token, prepared, graded=graded)
            loop = asyncio.get_running_loop()
            poll_seconds = 270 if gate_scenarios else 95 if prepared.get("junction") == "Cross" else 65 if graded else 40
            deadline = loop.time() + poll_seconds
            while loop.time() < deadline:
                report = await run_studio(poll, "Server")
                if report["status"] != "RUNNING":
                    break
                await asyncio.sleep(0.3)
            else:
                raise RuntimeError("Studio did not finish the traversal test.")
    finally:
        # A lost Play reply can still leave Studio playing, so request Stop even if it times out.
        if may_have_started:
            await stop_traversal_play(studio, call_tool)

    report["playModeEnded"] = True
    if args.test_path_module_replacement:
        report["previewId"] = str(args.test_path_module_replacement)
    viewport_report = report
    if gate_scenarios:
        viewport_report = summarize_gate_scenarios(report, prepared) if report["status"] == "MEASURED" else None
        verify = gate_scenarios_loader() + (
            f"local gates, reason = gateScenarios.resolve({luau_json(prepared['gates'])})\n"
            "return game:GetService('HttpService'):JSONEncode({gatesRestored = gates ~= nil, reason = reason})"
        )
        try:
            gate_state = await run_studio(verify)
            report["gatesRestored"] = gate_state["gatesRestored"]
            if not report["gatesRestored"]:
                report["gateVerificationError"] = gate_state["reason"]
        except (OSError, RuntimeError, ValueError) as error:
            report["gatesRestored"] = False
            report["gateVerificationError"] = str(error)
        if report["status"] == "PASS" and not report["gatesRestored"]:
            report["status"] = "ISSUE"

    if viewport_report and viewport_report["status"] in ("PASS", "ISSUE", "INCOMPLETE"):
        try:
            report["viewport"] = await run_studio(
                path_traversal_code("show", token, prepared, graded=graded, report=viewport_report)
            )
        except (OSError, RuntimeError, ValueError) as error:
            report["viewportError"] = str(error)
    if graded and report["status"] in ("PASS", "ISSUE", "INCOMPLETE"):
        if not prepared.get("revision"):
            reason = prepared.get("revisionError", "Studio could not capture the tested walkway revision.")
            report["releaseEvidence"] = {"status": "INVALID", "reason": reason}
        else:
            evidence = traversal_release_summary(report, gate_scenarios)
            save = traversal_evidence_loader() + (
                f"local result = traversalEvidence.record({luau_json(prepared)}, {luau_json(evidence)})\n"
                "return game:GetService('HttpService'):JSONEncode(result)"
            )
            try:
                recorded = await run_studio(save)
                entry = recorded.pop("historyEntry", None)
                if entry is not None:
                    recorded.update(traversal_history["store"](studio, entry))
                report["releaseEvidence"] = recorded
            except (OSError, RuntimeError, ValueError) as error:
                report["releaseEvidence"] = {"status": "ERROR", "reason": str(error)}
    return report


def traversal_history_requests(report, studio):
    requests = []
    for index, asset in enumerate(report.get("assets", ()), 1):
        path = asset.pop("traversalPath", None)
        if path:
            entries = traversal_history["load"](studio, path)
            if entries:
                requests.append({"index": index, "path": path, "entries": entries})
    return requests


async def include_traversal_history(report, studio, run_studio):
    requests = traversal_history_requests(report, studio)
    if not requests:
        return
    history = traversal_evidence_loader() + (
        f"local results = traversalEvidence.reviewHistory({luau_json(report['scanId'])}, {luau_json(requests)})\n"
        "return game:GetService('HttpService'):JSONEncode(results)"
    )
    try:
        results = await run_studio(history)
    except (OSError, ValueError, RuntimeError):
        results = []
    checks = {result["index"]: result["evidence"] for result in results}
    for request in requests:
        index = request["index"]
        report["assets"][index - 1]["traversalCheck"] = checks.get(index, {
            "status": "INCOMPLETE", "reason": "Studio could not recheck the saved traversal result. Run the release check again.",
        })


async def release_summary(report, studio, run_studio, *, visual_reviewed=()):
    await include_traversal_history(report, studio, run_studio)
    summarize = runpy.run_path(str(Path(__file__).with_name("summarize-release-readiness.py")))["summarize"]
    return summarize(report, visual_reviewed=visual_reviewed)


async def scan_release(args, studio, run_studio, reviewed, *, seat_refresh_id=None):
    scan = await run_studio(selection_code(args, release_scan=True, seat_refresh_id=seat_refresh_id))
    scan.update(studio=studio["name"], studioId=studio["id"])
    return await release_summary(scan, studio, run_studio, visual_reviewed=reviewed)


async def seat_import(args, studio, run_studio):
    report = await run_studio(seat_import_code(args.apply_seat_import))
    refresh_id = report.pop("releaseRefreshId", None)
    if report["status"] == "APPLIED" and refresh_id is not None:
        try:
            identified_studio = traversal_history["with_local_file"](studio)
            report["release"] = await scan_release(args, identified_studio, run_studio, (), seat_refresh_id=refresh_id)
        except (OSError, RuntimeError, ValueError) as error:
            report["release"] = {"status": "ERROR", "reason": str(error)}
    return report


def seat_regression_code(action, options, *, release_loader=None):
    fixture = Path(__file__).with_name("studio-seat-regression.luau").read_text(encoding="utf-8")
    apply_loader = seat_import_loaders() if action == "apply" else ""
    inputs = ""
    if release_loader:
        apply_loader += (
            f"local function readReleaseJson()\n{release_loader}\nend\n"
            "local function readRelease() return game:GetService('HttpService'):JSONDecode(readReleaseJson()) end\n"
        )
        inputs = ", openSeat, readRelease"
    return apply_loader + (
        f"local run = (function()\n{fixture}\nend)()\n"
        f"local result = run({json.dumps(action)}, {luau_json(options)}{inputs})\n"
        "return game:GetService('HttpService'):JSONEncode(result)"
    )


async def test_seat_import(args, studio, run_studio):
    token = str(uuid4())
    report = {"status": "PASS", "checks": []}

    async def fixture(action, **options):
        release_loader = selection_code(args, seat_refresh_id=options["previewId"]) if action == "apply" else None
        return await run_studio(seat_regression_code(action, {"id": token, **options}, release_loader=release_loader))

    def check(condition, name, detail):
        report["checks"].append({"check": name, "status": "PASS" if condition else "FAIL", **detail})
        if not condition:
            raise ValueError(f"The {name} check failed.")

    async def preview_finding(scan, target):
        asset_index, asset = next(
            ((index, asset) for index, asset in enumerate(scan.get("assets", ()), 1) if asset["path"] == target),
            (None, {}),
        )
        finding_index = next(
            (index for index, finding in enumerate(asset.get("findings", ()), 1) if finding.get("previewSeat")), None
        )
        if finding_index is None:
            return {"status": "INVALID", "reason": scan.get("reason", "The scan has no numbered mesh gap finding.")}
        focus = argparse.Namespace(**vars(args))
        focus.focus_folder_finding = (scan["scanId"], asset_index, finding_index)
        focus.preview_seat_finding = True
        return await run_studio(selection_code(focus))

    async def apply_and_undo(preview_id):
        scheduled = await fixture("apply", previewId=preview_id)
        if scheduled["status"] != "SCHEDULED":
            return scheduled
        await asyncio.sleep(1)
        for _ in range(25):
            result = await fixture("pollApply")
            if result["status"] != "WAITING":
                return result
            await asyncio.sleep(0.5)
        return {"status": "ERROR", "reason": "Studio did not finish the test placement and Undo."}

    def measured_gap(summary, path, status):
        asset = next((row for row in summary.get("assets", ()) if row["path"] == path), {})
        if not asset:
            return None, []
        reading = next((row for row in asset.get("meshSupport", ()) if row["status"] == status), {})
        return reading.get("minGap"), asset["findings"]

    try:
        setup = await fixture("setup")
        if setup["status"] != "READY":
            return setup
        scan = await scan_release(args, studio, run_studio, ())
        first, other = setup["first"], setup["other"]
        preview = await preview_finding(scan, first)
        gap = preview.get("moveDown")
        check(preview["status"] == "PREVIEW" and gap is not None and abs(gap - 0.25) <= 0.002
              and preview.get("support") == setup["support"], "preview from release finding",
              {"gap": gap, "reason": preview.get("reason")})

        obstacle = await fixture("obstruct", previewId=preview["previewId"])
        if obstacle["status"] != "READY":
            raise ValueError(obstacle["reason"])
        blocked = await run_studio(seat_import_code(preview["previewId"]))
        rejected_state = await fixture("clearObstruction")
        check(blocked["status"] == "BLOCKED" and blocked.get("blocker") == obstacle["blocker"]
              and rejected_state["unmoved"] and rejected_state.get("scanId") == scan["scanId"],
              "obstruction rejected", {"reason": blocked.get("reason")})

        preview = await preview_finding(scan, first)
        if preview["status"] != "PREVIEW":
            raise ValueError(preview.get("reason", "The test could not reopen the placement preview."))
        completed = await apply_and_undo(preview["previewId"])
        applied = completed.get("placement", completed)
        gap_after = applied.get("maxGapAfter")
        check(applied["status"] == "APPLIED" and gap_after is not None and abs(gap_after) <= 0.002,
              "placement verified", {"gap": gap_after, "reason": applied.get("reason")})

        summary = completed.get("release", {})
        if summary:
            summary.update(studio=studio["name"], studioId=studio["id"])
            summary = await release_summary(summary, studio, run_studio)
        first_gap, first_findings = measured_gap(summary, first, "PASS")
        other_gap, other_findings = measured_gap(summary, other, "ISSUE")
        check(summary.get("folder") == setup["folder"] and summary.get("scanId") != scan["scanId"]
              and first_gap is not None and abs(first_gap) <= 0.002
              and other_gap is not None and abs(other_gap - 0.5) <= 0.002
              and not any(row.get("previewSeat") for row in first_findings)
              and any(row.get("previewSeat") for row in other_findings),
              "release summary refreshed", {"seatedGap": first_gap, "otherGap": other_gap, "reason": summary.get("reason")})

        undone = completed.get("undo", {})
        check(undone.get("status") == "UNDONE" and undone["firstRestored"] and undone["otherUnchanged"],
              "one Undo", {"reason": undone.get("reason"), "firstRestored": undone.get("firstRestored"),
                           "otherUnchanged": undone.get("otherUnchanged"), "firstDelta": undone.get("firstDelta"),
                           "otherDelta": undone.get("otherDelta")})
    except (OSError, RuntimeError, ValueError) as error:
        report.update(status="ISSUE", reason=str(error))
    finally:
        try:
            cleanup = await fixture("cleanup")
        except (OSError, RuntimeError, ValueError) as error:
            cleanup = {"status": "ERROR", "reason": str(error)}
        report["cleanup"] = cleanup
        if cleanup["status"] != "CLEANED" or cleanup.get("sourceUnchanged") is False:
            report["status"] = "ISSUE"
    return report


async def preview_release_export(args, studio, run_studio, directory):
    summary = await scan_release(args, studio, run_studio, args.visual_reviewed)
    if "assets" not in summary:
        return summary
    backups = dict(args.release_backup_glb)
    if len(backups) != len(args.release_backup_glb) or any(
        sum(asset["path"] == path for asset in summary["assets"]) != 1 for path in backups
    ):
        return {"status": "INVALID", "reason": "Each backup GLB must name a different, unique model in the selected folder."}
    options = {"previewId": str(uuid4()), "scanId": summary["scanId"], "directory": str(directory),
               "jobs": release_filenames(summary["assets"], directory)}
    preview = await run_studio(release_package_code("preview", options))
    if preview["status"] == "BLOCKED":
        return preview
    portability = preview.pop("portability")
    preview.update(folder=summary["folder"], directory=str(directory), skipped=list(preview.get("skipped", ())))
    for index, asset in enumerate(summary["assets"], 1):
        if asset["readiness"] == "READY":
            continue
        entry = {"model": asset["path"], "status": asset["readiness"], "findings": asset["findings"], "assetIndex": index}
        for key in ("visualChecks", "traversalCheck", "importCheck", "importVisualReview", "restoreCheck", "blockingReviewCodes"):
            if key in asset:
                entry[key] = asset[key]
        traversal = asset.get("traversalCheck", {})
        reason = asset.get("reason") or traversal.get("reason")
        visual = asset.get("importVisualReview", {})
        if visual.get("status") == "FAIL" or asset["readiness"] == "NEEDS_VISUAL_REVIEW":
            reason = visual.get("reason") or reason
        if not reason and "restoreCheck" in asset:
            restore = asset["restoreCheck"]
            restore_visual = restore.get("visualReview", {})
            if restore["status"] != "PASS":
                finding = next(iter(restore.get("findings", ())), {})
                reason = restore.get("reason") or finding.get("message")
            elif restore_visual.get("status") == "FAIL" or asset["readiness"] == "NEEDS_VISUAL_REVIEW":
                if restore_visual.get("status") != "PASS":
                    reason = restore_visual.get("reason")
        if not reason:
            material_finding = next(
                (item for item in asset.get("importCheck", {}).get("findings", ())
                 if item["code"] == "MATERIAL_MAP_MISSING"), None,
            )
            if material_finding:
                reason = material_finding["message"]
        if not reason and asset["readiness"] == "NEEDS_VISUAL_REVIEW":
            reason = "Complete the visual checks for the current model."
        if not reason and asset.get("blockingReviewCodes"):
            reason = "Outstanding Studio checks: " + ", ".join(asset["blockingReviewCodes"]) + "."
        if reason:
            entry["reason"] = reason
        preview["skipped"].append(entry)
    for entry in preview["jobs"] + preview["skipped"]:
        check = portability[entry.pop("assetIndex") - 1]
        add_glb_backup(check, studio, backups.get(entry["model"]))
        entry["portability"] = check
    return preview


async def check_approved_readiness(args, studio, run_studio, approved):
    reviewed = [job["model"] for job in approved["jobs"]]
    summary = await scan_release(args, studio, run_studio, reviewed)
    if summary.get("folder") != approved["folder"] or "assets" not in summary:
        return {"status": "BLOCKED", "reason": summary.get("reason") or "Select the original release folder."}
    readiness = {row["path"]: row["readiness"] for row in summary["assets"]}
    for job in approved["jobs"]:
        path = job["model"]
        if readiness.get(path) != "READY":
            return {"status": "BLOCKED", "model": path, "readiness": readiness.get(path),
                    "reason": "An approved model no longer passes release readiness. Preview the folder again."}
    return None


async def export_release_folder(args, studio, run_studio, directory):
    owner = str(uuid4())
    claim = {"previewId": str(args.export_release_folder), "owner": owner, "directory": str(directory)}
    exported = []
    try:
        approved = await run_studio(release_package_code("claim", claim))
        if approved["status"] != "CLAIMED":
            return approved
        jobs = approved["jobs"]
        paths = []
        for job in jobs:
            filename = job["filename"]
            if Path(filename).name != filename:
                raise ValueError("The preview returned an invalid package filename.")
            paths.append(output_destination(directory / filename, ".rbxm"))
        problem = await check_approved_readiness(args, studio, run_studio, approved)
        if problem:
            return problem

        # Stage verified bytes on the destination volume before making any output file visible.
        with tempfile.TemporaryDirectory(dir=directory, prefix=".studasset3d-") as staging:
            packages = []
            for index, destination in enumerate(paths, 1):
                transfer_id = str(uuid4())
                code = release_package_code("stage", {"owner": owner, "index": index, "transferId": transfer_id})
                temporary = Path(staging) / destination.name
                package = await transfer_package(code, temporary, run_studio, transfer_id)
                if package["status"] != "EXPORTED":
                    return package
                packages.append((temporary, destination, package))
            problem = await check_approved_readiness(args, studio, run_studio, approved)
            if problem:
                return problem
            verification = await run_studio(release_package_code("verify", {"owner": owner}))
            if verification["status"] != "VERIFIED":
                return verification
            for _, destination, _ in packages:
                output_destination(destination, ".rbxm")
            for temporary, destination, package in packages:
                publish_new_file(temporary, destination)
                exported.append({key: package[key] for key in ("model", "bytes", "sha256", "counts")}
                                | {"output": str(destination)})
        return {"status": "EXPORTED", "folder": approved["folder"], "directory": str(directory), "files": exported}
    except (OSError, RuntimeError, ValueError) as error:
        if exported:
            return {"status": "PARTIAL_EXPORT", "reason": str(error), "files": exported,
                    "directory": str(directory)}
        return {"status": "BLOCKED", "reason": str(error)}
    finally:
        try:
            await run_studio(release_package_code("finish", {"owner": owner}))
        except (OSError, RuntimeError, ValueError):
            pass  # An abandoned claim expires in Studio.


def import_package_code(action, options):
    scripts = Path(__file__).resolve().parent
    source = (scripts / "import-studio-release.luau").read_text(encoding="utf-8")
    loader = ""
    if action == "stage":
        module = (scripts / "package-studio-asset.luau").read_text(encoding="utf-8")
        loader = f"local function loadAssetPackage()\n{module}\nend\n"
    return loader + (
        f"local importer = (function()\n{source}\nend)()\n"
        f"return game:GetService('HttpService'):JSONEncode(importer.{action}({luau_json(options)}))"
    )


def package_input(path):
    if not path.is_absolute() or path.suffix.lower() != ".rbxm":
        raise ValueError("Choose an absolute path to a local .rbxm file.")
    if os.name == "nt":
        if (path.drive.startswith(("\\\\?\\", "\\\\.\\"))
                or PureWindowsPath(path.name).is_reserved() or re.search(r'[<>:"/\\|?*\x00-\x1f]', path.name)):
            raise ValueError("Choose a regular .rbxm file.")
        require_local_windows_drive(path, ".rbxm")
    resolved = path.resolve(strict=True)
    if os.name == "nt":
        require_local_windows_drive(resolved, ".rbxm")
    if not resolved.is_file():
        raise ValueError("Choose a regular .rbxm file.")
    return resolved


async def preview_release_import(files, run_studio):
    request = {"previewId": str(uuid4())}
    ready = False
    begun = await run_studio(import_package_code("begin", request))
    if begun["status"] != "READING":
        return begun
    skipped = []
    seen = set()
    try:
        for path in files:
            try:
                resolved = package_input(path)
                if resolved in seen:
                    skipped.append({"file": str(path), "status": "DUPLICATE_FILE", "reason": "This file was already listed."})
                    continue
                seen.add(resolved)
                with resolved.open("rb") as stream:
                    header = stream.read(8)
                    if header != b"<roblox!":
                        raise ValueError("This file is not a binary Roblox model.")
                    contents = header + stream.read()
            except (OSError, ValueError) as error:
                skipped.append({"file": str(path), "status": "INVALID_PACKAGE", "reason": str(error)})
                continue

            chunk_size = 48_000
            for index, start in enumerate(range(0, len(contents), chunk_size), 1):
                data = base64.b64encode(contents[start:start + chunk_size]).decode("ascii")
                response = await run_studio(import_package_code("chunk", request | {"index": index, "data": data}))
                if response["status"] != "RECEIVED":
                    return response
            row = await run_studio(import_package_code("stage", request | {
                "file": str(path), "bytes": len(contents), "sha256": hashlib.sha256(contents).hexdigest(),
            }))
            if row["status"] == "BLOCKED":
                return row
            if row["status"] != "READY":
                skipped.append(row)

        report = await run_studio(import_package_code("preview", request))
        ready = report["status"] == "PREVIEW"
        report["skipped"] = skipped
        return report
    finally:
        if not ready:
            try:
                await run_studio(import_package_code("cancel", request))
            except (OSError, RuntimeError, ValueError):
                pass  # Detached models also expire in Studio.


async def import_release_packages(preview_id, run_studio):
    request = {"previewId": str(preview_id)}
    review = await run_studio(import_package_code("review", request))
    if review["status"] != "READY":
        return review
    for job in review["jobs"]:
        try:
            with package_input(Path(job["file"])).open("rb") as stream:
                digest = hashlib.file_digest(stream, "sha256").hexdigest()
        except (OSError, ValueError):
            digest = None
        if digest != job["sha256"]:
            return {"status": "BLOCKED", "file": job["file"],
                    "reason": "An approved package was changed or is unavailable. Preview again."}
    try:
        return await run_studio(import_package_code("importPackages", request))
    except (OSError, RuntimeError, ValueError) as error:
        return {"status": "ERROR", "reason": str(error),
                "nextStep": "Check the destination folder in Studio before retrying the import."}


async def preview_walkway_retests(args, studio, run_studio):
    scan = await run_studio(selection_code(args, release_scan=True))
    if "assets" not in scan:
        return scan
    history = {str(row["index"]): row["entries"] for row in traversal_history_requests(scan, studio)}
    return await run_studio(retest_code("preview", {"scanId": scan["scanId"], "previewId": str(uuid4()), "history": history}))


async def retest_walkway(args, studio, call_tool, run_studio):
    preview_id, job_index = args.retest_walkway
    preview_id = str(UUID(preview_id))
    job_index = int(job_index)
    if not 1 <= job_index <= 40:
        raise ValueError("Choose a job number from the walkway retest preview.")
    prepared = await run_studio(retest_code("take", {"previewId": preview_id, "jobIndex": job_index}))
    if prepared["status"] != "READY":
        return prepared
    test = await test_path_traversal(args, studio, call_tool, run_studio, prepared=prepared)
    gate_scenarios = "gates" in prepared
    result = {"status": test["status"], "model": test.get("model") or ".".join(["Workspace", *prepared["path"]]),
              "mode": "gate_scenarios" if gate_scenarios else "graded_walkway", "jobIndex": job_index}
    for key in ("reason", "playModeEnded", "gatesRestored", "gateVerificationError", "releaseEvidence", "viewport", "viewportError"):
        if key in test:
            result[key] = test[key]
    if "releaseEvidence" in test and test["status"] in {"PASS", "ISSUE", "INCOMPLETE"}:
        result["test"] = traversal_release_summary(test, gate_scenarios)
    try:
        scan = await run_studio(selection_code(args, release_scan=True, retest_preview_id=preview_id))
        scan.update(studio=studio["name"], studioId=studio["id"])
        result["release"] = await release_summary(scan, studio, run_studio)
    except (OSError, RuntimeError, ValueError) as error:
        result["release"] = {"status": "ERROR", "reason": str(error)}
    return result


async def check_motion(args, studio, call_tool, run_studio, *, prepared=None):
    if prepared is None:
        prepared = await run_studio(motion_code("prepare", {"clipName": args.clip}))
    if prepared["status"] != "READY":
        return prepared
    studio_id = studio["id"]
    job = str(uuid4())
    paths = {name: prepared[name] for name in ("modelPath", "clipPath")}

    started = False
    try:
        await call_tool("start_stop_play", {"studio_id": studio_id, "is_start": True}, decode_json=False)
        started = True
        await wait_for_studio_mode(studio, call_tool, "Server")
        reply = await run_studio(
            motion_code("play", {**paths, "origin": prepared["origin"], "job": job, "maxSlide": args.max_slide or 0.10}),
            "Server",
        )
        if reply["status"] != "STARTED":
            return reply
        poll = (
            "local state = _G._StudAsset3D_MotionCheck; "
            f'assert(state and state.job == "{job}", "The motion check was interrupted."); '
            "return game:GetService('HttpService'):JSONEncode(state.report or {status = 'RUNNING'})"
        )
        loop = asyncio.get_running_loop()
        deadline = loop.time() + 45
        while loop.time() < deadline:
            report = await run_studio(poll, "Server")
            if report["status"] != "RUNNING":
                break
            await asyncio.sleep(0.3)
        else:
            raise RuntimeError("Studio did not finish sampling the motion clip.")
    finally:
        if started:
            await call_tool("start_stop_play", {"studio_id": studio_id, "is_start": False}, decode_json=False)
            await wait_for_studio_mode(studio, call_tool, "Edit")

    if report["status"] in ("PASS", "ISSUE"):
        try:
            overlay = await run_studio(motion_code("show", {**paths, "issues": report["issues"]}))
            if overlay.get("status") == "INVALID":
                report["viewportError"] = overlay["reason"]
            else:
                report.update(overlay)
        except RuntimeError as error:
            report["viewportError"] = str(error)
    return report


async def inspect(args, *, import_options=None):
    glb_settings = glb_settings_args(args)
    output = output_destination(args.output, ".rbxm") if args.export_package else None
    directory = release_output_directory(args.output_directory) if args.preview_release_export or args.export_release_folder else None
    baseline_path = args.save_asset_baseline or args.compare_asset_version
    if baseline_path:
        baseline_io = runpy.run_path(str(Path(__file__).with_name("studio-asset-baseline.py")))
        if not baseline_path.is_absolute():
            raise ValueError("Choose an absolute path to a local baseline .json file.")
        if args.save_asset_baseline:
            baseline_path = output_destination(baseline_path, ".json")
            version_options = {}
        else:
            version_options = {"baseline": baseline_io["read"](baseline_path)}
            if args.focus_attachment:
                version_options["focusAttachment"] = args.focus_attachment
    executable = studio_mcp_executable()
    startup = {"creationflags": subprocess.CREATE_NO_WINDOW} if sys.platform == "win32" else {}
    process = await asyncio.create_subprocess_exec(
        str(executable), stdin=asyncio.subprocess.PIPE, stdout=asyncio.subprocess.PIPE,
        stderr=asyncio.subprocess.DEVNULL, limit=1024 * 1024, **startup
    )
    request_id = 0

    async def exchange(method, params, *, timeout=10):
        nonlocal request_id
        request = {"jsonrpc": "2.0", "method": method, "params": params}
        if not method.startswith("notifications/"):
            request_id += 1
            request["id"] = request_id
        process.stdin.write(json.dumps(request).encode("utf-8") + b"\n")
        await process.stdin.drain()
        if "id" not in request:
            return None

        async def read_response():
            while line := await process.stdout.readline():
                response = json.loads(line)
                if response.get("id") == request["id"]:
                    if "error" in response:
                        raise RuntimeError(response["error"].get("message", method))
                    return response["result"]
            raise RuntimeError("Studio MCP closed the connection.")

        try:
            return await asyncio.wait_for(read_response(), timeout)
        except asyncio.TimeoutError as error:
            raise RuntimeError(f"Studio MCP timed out during {params.get('name', method)}.") from error

    async def call_tool(name, arguments, timeout=10, *, decode_json=True):
        result = await exchange("tools/call", {"name": name, "arguments": arguments}, timeout=timeout)
        message = "\n".join(item["text"] for item in result.get("content", []) if item.get("type") == "text")
        if result.get("isError"):
            raise StudioToolRejected(message or f"Studio MCP could not run {name}.")
        if not decode_json:
            return message
        try:
            return json.loads(message)
        except json.JSONDecodeError as error:
            raise RuntimeError(message or f"Studio MCP returned no result for {name}.") from error

    try:
        await exchange("initialize", {
            "protocolVersion": "2024-11-05", "capabilities": {},
            "clientInfo": {"name": "StudAsset3D", "version": "1"},
        })
        await exchange("notifications/initialized", {})
        # The Studio proxy may start listening before the open place registers.
        for attempt in range(12):
            studios = (await call_tool("list_roblox_studios", {}))["studios"]
            if studios or attempt == 11:
                break
            await asyncio.sleep(0.35)
        studio = select_studio(studios, args.studio, id_only=getattr(args, "exact_studio_id", False))
        if (args.check_release or args.test_graded_walkway or args.test_gate_scenarios
                or args.preview_walkway_retests or args.retest_walkway or args.preview_release_export or args.export_release_folder
                or args.record_glb_import or args.preview_glb_restore or args.preview_package):
            studio = traversal_history["with_local_file"](studio)

        async def run_studio(code, datamodel="Edit"):
            return await call_tool("execute_luau", {
                "studio_id": studio["id"], "datamodel_type": datamodel, "code": code,
            }, timeout=30)

        if import_options is not None:
            report = await run_studio(
                importer_code() + f"local options = {luau_json(import_options)}\n"
                "return game:GetService('HttpService'):JSONEncode(loadStudioImport().inspectSelected(options))"
            )
        elif args.preview_glb_restore:
            report = await preview_glb_restore(args.preview_glb_restore, studio, run_studio, glb_settings)
        elif args.verify_glb_restore or args.save_glb_restore_baseline or args.recheck_glb_restore:
            report = await verify_glb_restore(args, run_studio)
        elif args.record_glb_restore_visual:
            review_id, verdict = args.record_glb_restore_visual
            report = await run_studio(restore_baseline_code(
                "recordVisual", {"reviewId": str(UUID(review_id)), "verdict": verdict, "reason": args.visual_review_reason}
            ))
        elif args.begin_glb_import or args.record_glb_import:
            report = await track_glb_import(args, studio, run_studio, glb_settings)
        elif args.preview_import_rotation or args.apply_import_rotation:
            report = await run_studio(import_rotation_code(args.apply_import_rotation))
            if report["status"] == "APPLIED":
                attach_import_comparison(report, studio)
        elif args.test_seat_import:
            report = await test_seat_import(args, studio, run_studio)
        elif args.preview_seat_import or args.apply_seat_import:
            report = await seat_import(args, studio, run_studio)
        elif args.focus_import_visual:
            report = await run_studio(import_visual_code(args.focus_import_visual))
            if report["status"] == "REVIEW":
                attach_import_comparison(report, studio)
        elif args.record_import_visual_review:
            review_id, verdict = args.record_import_visual_review
            report = await run_studio(record_import_visual_code(review_id, verdict, args.visual_review_reason))
        elif baseline_path:
            report = await run_studio(version_code(version_options))
            if args.save_asset_baseline and report["status"] == "MEASURED":
                baseline = report.pop("baseline")
                write_baseline(baseline_path, baseline_io["encode"](baseline))
                report.update(status="BASELINE_SAVED", model=baseline["model"], dimensions=baseline["dimensions"],
                              referencePart=baseline["referencePart"], attachmentCount=len(baseline["attachments"]))
            report["baselineFile"] = str(baseline_path)
        elif args.preview_path_module_replacement or args.apply_path_module_replacement:
            report = await run_studio(path_replacement_code(args))
        elif args.test_path_module_replacement or args.test_graded_walkway or args.test_gate_scenarios:
            report = await test_path_traversal(args, studio, call_tool, run_studio)
        elif args.preview_walkway_retests:
            report = await preview_walkway_retests(args, studio, run_studio)
        elif args.retest_walkway:
            report = await retest_walkway(args, studio, call_tool, run_studio)
        elif args.preview_release_export:
            report = await preview_release_export(args, studio, run_studio, directory)
        elif args.export_release_folder:
            report = await export_release_folder(args, studio, run_studio, directory)
        elif args.preview_release_import:
            report = await preview_release_import(args.preview_release_import, run_studio)
        elif args.import_release_packages:
            report = await import_release_packages(args.import_release_packages, run_studio)
        elif args.preview_package or args.export_package:
            transfer_id = str(uuid4())
            if args.preview_package:
                report = await run_studio(package_code(args, transfer_id))
                if "name" in report:
                    report["suggestedFilename"] = suggested_filename(report["name"])
                if "portability" in report:
                    add_glb_backup(report["portability"], studio, args.backup_glb)
            else:
                report = await transfer_package(package_code(args, transfer_id), output, run_studio, transfer_id)
        elif args.check_selection or args.check_path or args.check_folder or args.check_release or args.focus_folder_finding:
            report = await run_studio(selection_code(args))
            if report.get("route") == "motion" and report["status"] == "READY":
                report = await check_motion(args, studio, call_tool, run_studio, prepared=report)
                report["route"] = "motion"
        elif args.check_motion:
            report = await check_motion(args, studio, call_tool, run_studio)
        else:
            report = await run_studio(inspection_code(args))
        report["studio"] = studio["name"]
        report["studioId"] = studio["id"]
        if args.check_release:
            report = await release_summary(report, studio, run_studio, visual_reviewed=args.visual_reviewed)
        return report
    finally:
        if process.returncode is None:
            try:
                process.terminate()
            except ProcessLookupError:
                pass
        await process.wait()


def build_parser():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--studio", help="exact Studio title or ID, required with several connected places")
    parser.add_argument("--kind", choices=("inanimate", "plant", "animal"),
                        help="use this stud rule for the current check without saving it on the model")
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--check-selection", action="store_true",
                        help="choose the Studio check for a selected model, assembled path, or editable clip")
    action.add_argument("--check-folder", action="store_true",
                        help="check models in a selected Workspace folder and its subfolders in Edit Mode")
    action.add_argument("--check-release", action="store_true",
                        help="summarize release readiness for models in a selected Workspace folder")
    action.add_argument("--preview-walkway-retests", action="store_true",
                        help="preview retests for changed graded walkways in the selected folder")
    action.add_argument("--retest-walkway", nargs=2, metavar=("PREVIEW_ID", "JOB_NUMBER"),
                        help="run one approved walkway retest from the same Studio folder preview")
    action.add_argument("--save-asset-baseline", type=Path, metavar="OUTPUT_JSON",
                        help="save the selected asset's dimensions, pivot, and attachments to a new JSON file")
    action.add_argument("--compare-asset-version", type=Path, metavar="BASELINE_JSON",
                        help="compare the selected asset with a saved version baseline")
    action.add_argument("--focus-folder-finding", nargs=3, metavar=("SCAN_ID", "ASSET_NUMBER", "FINDING_NUMBER"),
                        help="recheck and show one finding from the latest folder check; use --studio with its studioId")
    action.add_argument("--preview-stud-repair", action="store_true", help="show an authored stud repair in Studio")
    action.add_argument("--preview-import-rotation", action="store_true",
                        help="preview a world-Y rotation for the selected paired Blender import")
    action.add_argument("--apply-import-rotation", type=UUID, metavar="PREVIEW_ID",
                        help="apply the approved import rotation in one Undo action")
    action.add_argument("--test-seat-import", action="store_true",
                        help="run the floor-placement regression on temporary copies of the selected imported mesh")
    action.add_argument("--preview-seat-import", action="store_true",
                        help="preview lowering one imported mesh onto its verified flat support")
    action.add_argument("--apply-seat-import", type=UUID, metavar="PREVIEW_ID",
                        help="apply the approved lowering in one Undo action")
    action.add_argument("--preview-glb-restore", type=Path, metavar="FILE",
                        help="check an exact GLB backup before restoring the selected model as a new import")
    action.add_argument("--verify-glb-restore", metavar="SOURCE_MODEL",
                        help="compare two selected Models, using the exact original Model path from the GLB preview")
    action.add_argument("--save-glb-restore-baseline", metavar="SOURCE_MODEL",
                        help="save the source measurements for the restored Model if the selected pair passes")
    action.add_argument("--recheck-glb-restore", action="store_true",
                        help="compare the one selected restored Model with its saved measurements and visual verdict")
    action.add_argument("--record-glb-restore-visual", nargs=2, metavar=("REVIEW_ID", "VERDICT"),
                        help="record pass, fail, or pending for the selected restored Model's reviewed appearance")
    action.add_argument("--begin-glb-import", type=Path, metavar="FILE",
                        help="capture the selected local GLB before opening it in Studio's Importer")
    action.add_argument("--record-glb-import", nargs=2, metavar=("IMPORT_ID", "FILE"),
                        help="record the confirmed Importer file for the newly imported selected Model")
    parser.add_argument("--import-scale", type=float, metavar="STUDS_PER_UNIT",
                        help="confirmed scale in studs per Blender unit for a GLB record or legacy restore")
    parser.add_argument("--import-pivot", choices=("scene_origin", "importer_default"),
                        help="confirmed state of Set Pivot to Scene Origin")
    parser.add_argument("--import-front", choices=("+X", "-X", "+Z", "-Z"),
                        help="confirmed intended Studio world front; use --import-front=-Z for a negative axis")
    parser.add_argument("--restore-front", choices=("+X", "-X", "+Z", "-Z"),
                        help="intended Studio world front from the GLB restore preview")
    parser.add_argument("--source-local-front", choices=("+X", "-X", "+Z", "-Z"),
                        help="observed local front of the original mesh when comparing or saving the restore pair")
    parser.add_argument("--restored-local-front", choices=("+X", "-X", "+Z", "-Z"),
                        help="observed local front of the restored mesh when comparing or saving the restore pair")
    action.add_argument("--focus-import-visual", choices=("front", "upper", "opposite", "underside"),
                        help="frame the paired import for a visual texture check in Studio")
    action.add_argument("--record-import-visual-review", nargs=2, metavar=("REVIEW_ID", "VERDICT"),
                        help="record pass, fail, or pending for the reviewed import revision")
    parser.add_argument("--visual-review-reason", default="",
                        help="short viewport observation for a visual verdict (required for fail)")
    action.add_argument("--preview-path-module-replacement", action="store_true",
                        help="preview replacing one installed flat-path module with the selected template")
    action.add_argument("--apply-path-module-replacement", type=UUID, metavar="PREVIEW_ID",
                        help="apply the selected module's passing preview as one Studio Undo action")
    action.add_argument("--test-path-module-replacement", type=UUID, metavar="PREVIEW_ID",
                        help="walk both directions with the passing replacement temporarily installed in Play Mode")
    action.add_argument("--test-graded-walkway", action="store_true",
                        help="walk every direction of a graded route or linked junctions in Play Mode")
    action.add_argument("--test-gate-scenarios", action="store_true",
                        help="test three gate states on the selected dual-corridor walkway in Play Mode")
    action.add_argument("--apply-stud-repair", metavar="PREVIEW_ID", type=UUID,
                        help="apply this still-active preview to its selected model")
    action.add_argument("--preview-release-export", action="store_true", help="preview portable releases from the selected asset folder")
    action.add_argument("--export-release-folder", metavar="PREVIEW_ID", type=UUID, help="export the approved folder preview")
    action.add_argument("--preview-release-import", metavar="PACKAGE", type=Path, action="append",
                        help="preview a .rbxm in the selected destination folder; repeat for multiple packages")
    action.add_argument("--import-release-packages", metavar="PREVIEW_ID", type=UUID,
                        help="place verified packages from the approved import preview")
    action.add_argument("--preview-package", action="store_true", help="show the selected model's package contents")
    action.add_argument("--export-package", metavar="PREVIEW_ID", type=UUID, help="save the previewed model as .rbxm")
    action.add_argument("--check-path", action="store_true", help="check an assembled flat or graded walkway")
    action.add_argument("--check-motion", action="store_true", help="play the selected editable clip and measure planted paws")
    parser.add_argument("--clearance-height", type=float, help="required headroom in studs for path checks and replacement previews (default 6)")
    parser.add_argument("--clip", help="exact editable clip name under the selected model for --check-motion")
    parser.add_argument("--max-slide", type=float, help="allowed planted paw slide in studs for --check-motion (default 0.10)")
    parser.add_argument("--output-directory", type=Path, help="existing local folder for the release export preview and action")
    parser.add_argument("--output", type=Path, help="new .rbxm path for --export-package")
    parser.add_argument("--allow-hosted", action="store_true", help="include reviewed hosted Roblox asset references")
    parser.add_argument("--backup-glb", type=Path, metavar="FILE",
                        help="verify a matching local GLB as a backup for the selected model's package preview")
    parser.add_argument("--release-backup-glb", nargs=2, action="append", default=[], metavar=("MODEL_PATH", "FILE"),
                        help="verify a local GLB backup for an exact release folder model; repeat per model")
    parser.add_argument("--preview-seat-finding", action="store_true",
                        help="open a placement preview for a numbered mesh gap finding selected with --focus-folder-finding")
    parser.add_argument("--visual-reviewed", action="append", default=[], metavar="MODEL_PATH",
                        help="exact path of a model with completed visual review; repeat for --check-release")
    parser.add_argument("--focus-attachment", action="append", default=[], metavar="NAME",
                        help="one segment of a changed attachment's relative path; repeat from parent to attachment")
    return parser


def main():
    parser = build_parser()
    args = parser.parse_args()
    if args.verify_glb_restore is not None or args.save_glb_restore_baseline is not None:
        source_model = args.verify_glb_restore if args.verify_glb_restore is not None else args.save_glb_restore_baseline
        if not source_model.strip() or not args.restore_front:
            parser.error("Comparing or saving the restore pair requires the original Model path and --restore-front from the preview.")
    elif args.restore_front or args.source_local_front or args.restored_local_front:
        parser.error("Restore direction options require --verify-glb-restore or --save-glb-restore-baseline.")
    if args.kind and (args.preview_stud_repair or args.apply_stud_repair or args.preview_package
                      or args.export_package or args.check_selection or args.check_path or args.check_motion
                      or args.preview_import_rotation or args.apply_import_rotation or args.focus_import_visual
                      or args.record_import_visual_review or args.begin_glb_import or args.record_glb_import or args.preview_glb_restore
                      or args.verify_glb_restore or args.save_glb_restore_baseline or args.recheck_glb_restore
                      or args.record_glb_restore_visual
                      or args.preview_seat_import or args.apply_seat_import
                      or args.check_folder or args.check_release or args.focus_folder_finding
                      or args.preview_walkway_retests or args.retest_walkway or args.preview_release_export or args.export_release_folder
                      or args.preview_release_import or args.import_release_packages
                      or args.save_asset_baseline or args.compare_asset_version
                      or args.preview_path_module_replacement or args.apply_path_module_replacement
                      or args.test_path_module_replacement or args.test_graded_walkway or args.test_gate_scenarios):
        parser.error("--kind is only available for inspection.")
    if args.clearance_height is not None and (
        not (args.check_path or args.preview_path_module_replacement) or not 1 <= args.clearance_height <= 30
    ):
        parser.error("--clearance-height must be 1 to 30 studs and requires a path check or replacement preview.")
    if args.clip is not None and (not args.check_motion or not args.clip.strip()):
        parser.error("--clip requires --check-motion and a non-empty clip name.")
    if args.max_slide is not None and (not args.check_motion or not 0 < args.max_slide <= 10):
        parser.error("--max-slide must be greater than 0 and at most 10 studs and requires --check-motion.")
    if args.allow_hosted and not args.preview_package:
        parser.error("--allow-hosted is only available for --preview-package.")
    if args.backup_glb and not args.preview_package:
        parser.error("--backup-glb requires --preview-package.")
    if args.release_backup_glb and not args.preview_release_export:
        parser.error("--release-backup-glb requires --preview-release-export.")
    if args.visual_reviewed and not (args.check_release or args.preview_release_export):
        parser.error("--visual-reviewed requires --check-release or --preview-release-export.")
    if args.visual_review_reason and not (args.record_import_visual_review or args.record_glb_restore_visual):
        parser.error("--visual-review-reason requires a visual recording action.")
    if args.record_import_visual_review and not args.studio:
        parser.error("--record-import-visual-review requires --studio with the returned studioId.")
    if args.record_glb_restore_visual and not args.studio:
        parser.error("--record-glb-restore-visual requires --studio with the returned studioId.")
    if args.record_glb_import and not args.studio:
        parser.error("--record-glb-import requires --studio with the returned studioId.")
    if args.focus_attachment and not args.compare_asset_version:
        parser.error("--focus-attachment requires --compare-asset-version.")
    if bool(args.output) != bool(args.export_package):
        parser.error("--export-package and --output must be used together.")
    if bool(args.output_directory) != bool(args.preview_release_export or args.export_release_folder):
        parser.error("Release export preview and action require --output-directory.")
    if args.export_release_folder and not args.studio:
        parser.error("--export-release-folder requires --studio with the returned studioId.")
    if args.import_release_packages and not args.studio:
        parser.error("--import-release-packages requires --studio with the returned studioId.")
    if args.preview_seat_finding and not args.focus_folder_finding:
        parser.error("--preview-seat-finding requires --focus-folder-finding.")
    if args.focus_folder_finding and not args.studio:
        parser.error("--focus-folder-finding requires --studio with the returned studioId.")
    if args.apply_path_module_replacement and not args.studio:
        parser.error("--apply-path-module-replacement requires --studio with the returned studioId.")
    if args.apply_import_rotation and not args.studio:
        parser.error("--apply-import-rotation requires --studio with the returned studioId.")
    if args.apply_seat_import and not args.studio:
        parser.error("--apply-seat-import requires --studio with the returned studioId.")
    if args.test_path_module_replacement and not args.studio:
        parser.error("--test-path-module-replacement requires --studio with the returned studioId.")
    if args.retest_walkway and not args.studio:
        parser.error("--retest-walkway requires --studio with the returned studioId.")
    args.exact_studio_id = bool(args.focus_folder_finding or args.apply_path_module_replacement or args.retest_walkway
                                or args.test_path_module_replacement or args.export_release_folder or args.import_release_packages
                                or args.apply_import_rotation or args.record_import_visual_review or args.apply_seat_import
                                or args.record_glb_import or args.record_glb_restore_visual)
    try:
        report = asyncio.run(inspect(args))
    except (OSError, RuntimeError, ValueError) as error:
        print(json.dumps({"status": "ERROR", "reason": str(error)}))
        return 1
    print(json.dumps(report, indent=2))
    if args.save_glb_restore_baseline:
        return int(report["status"] != "BASELINE_SAVED")
    if args.test_seat_import:
        return int(report["status"] != "PASS")
    return int(report["status"] in ("INVALID", "BLOCKED", "MANUAL_SETTINGS_REQUIRED"))


if __name__ == "__main__":
    raise SystemExit(main())
