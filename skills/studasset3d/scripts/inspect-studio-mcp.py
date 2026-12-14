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


def package_code(args, transfer_id):
    scripts = Path(__file__).resolve().parent
    module = (scripts / "package-studio-asset.luau").read_text(encoding="utf-8")
    action = (scripts / "package-selected-studio-model.luau").read_text(encoding="utf-8")
    preview_literal = json.dumps(str(args.export_package)) if args.export_package else "nil"
    return (
        f"local allowHosted = {str(args.allow_hosted).lower()}\n"
        f"local approvedPreview = {preview_literal}\n"
        f"local transferId = {json.dumps(transfer_id)}\n"
        f"local function loadAssetPackage()\n{module}\nend\n"
        + action
    )


def suggested_filename(model_name):
    safe = re.sub(r'[<>:"/\\|?*\x00-\x1f]', "_", model_name).strip(" .")[:64].rstrip(" .")
    return f"StudAsset3D-{safe or 'Asset'}.rbxm"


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
        raise ValueError(f"Choose a local {suffix} output directory instead of a network share.")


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


def graded_traversal_prepare_code(*, gate_scenarios=False):
    checker = Path(__file__).with_name("preview-graded-path.luau").read_text(encoding="utf-8")
    loaders = f"local function loadGraded()\n{checker}\nend\n" + graded_traversal_loader()
    if gate_scenarios:
        loaders += gate_scenarios_loader()
        run = "gateScenarios.prepare(gradedTraversal, loadGraded())"
    else:
        run = "gradedTraversal('prepare', nil, loadGraded())"
    return loaders + f"return game:GetService('HttpService'):JSONEncode({run})"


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


def selection_code(args):
    scripts = Path(__file__).resolve().parent
    router = (scripts / "check-studio-selection.luau").read_text(encoding="utf-8")
    folder = "local checkFolder = nil\n"
    if args.check_folder or args.check_release or args.focus_folder_finding:
        options = {"scanId": str(uuid4())}
        if args.focus_folder_finding:
            scan_id, asset_index, finding_index = args.focus_folder_finding
            asset_index, finding_index = int(asset_index), int(finding_index)
            if not 1 <= asset_index <= 40 or not 1 <= finding_index <= 6:
                raise ValueError("Choose asset and finding numbers from the folder results.")
            options = {"scanId": str(UUID(scan_id)), "assetIndex": asset_index, "findingIndex": finding_index}
        source = (scripts / "check-studio-folder.luau").read_text(encoding="utf-8")
        importer = importer_code() if args.check_release else ""
        paired_measurement = ", loadStudioImport().pairedMeasurement" if args.check_release else ""
        folder = (
            importer + f"local function loadFolderCheck()\n{source}\nend\n"
            f"local folderOptions = {luau_json(options)}\n"
            f"local function checkFolder(inspectModel) return loadFolderCheck()(inspectModel, folderOptions{paired_measurement}) end\n"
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


async def test_path_traversal(args, studio, call_tool, run_studio):
    token = str(uuid4())
    gate_scenarios = args.test_gate_scenarios
    graded = args.test_graded_walkway or gate_scenarios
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
            try:
                await call_tool("start_stop_play", {"studio_id": studio_id, "is_start": False}, decode_json=False)
            finally:
                await wait_for_studio_mode(studio, call_tool, "Edit")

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
    return report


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
    output = output_destination(args.output, ".rbxm") if args.export_package else None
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
        async def run_studio(code, datamodel="Edit"):
            return await call_tool("execute_luau", {
                "studio_id": studio["id"], "datamodel_type": datamodel, "code": code,
            }, timeout=30)

        if import_options is not None:
            report = await run_studio(
                importer_code() + f"local options = {luau_json(import_options)}\n"
                "return game:GetService('HttpService'):JSONEncode(loadStudioImport().inspectSelected(options))"
            )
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
        elif args.preview_package or args.export_package:
            transfer_id = str(uuid4())
            if args.preview_package:
                report = await run_studio(package_code(args, transfer_id))
                if "name" in report:
                    report["suggestedFilename"] = suggested_filename(report["name"])
            else:
                key = f"_G.StudAsset3DPackageMcp.transfers[{json.dumps(transfer_id)}]"
                try:
                    report = await run_studio(package_code(args, transfer_id))
                    if report["status"] == "PACKAGE_READY":
                        await save_package(output, report, run_studio, transfer_id)
                finally:
                    try:
                        await run_studio(
                            f"if _G.StudAsset3DPackageMcp then {key} = nil end; return 'true'"
                        )
                    except (OSError, RuntimeError, ValueError):
                        pass  # Studio also expires incomplete transfers.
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
            summarize = runpy.run_path(str(Path(__file__).with_name("summarize-release-readiness.py")))["summarize"]
            report = summarize(report, visual_reviewed=args.visual_reviewed)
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
    action.add_argument("--save-asset-baseline", type=Path, metavar="OUTPUT_JSON",
                        help="save the selected asset's dimensions, pivot, and attachments to a new JSON file")
    action.add_argument("--compare-asset-version", type=Path, metavar="BASELINE_JSON",
                        help="compare the selected asset with a saved version baseline")
    action.add_argument("--focus-folder-finding", nargs=3, metavar=("SCAN_ID", "ASSET_NUMBER", "FINDING_NUMBER"),
                        help="recheck and show one finding from the latest folder check; use --studio with its studioId")
    action.add_argument("--preview-stud-repair", action="store_true", help="show an authored stud repair in Studio")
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
    action.add_argument("--preview-package", action="store_true", help="show the selected model's package contents")
    action.add_argument("--export-package", metavar="PREVIEW_ID", type=UUID, help="save the previewed model as .rbxm")
    action.add_argument("--check-path", action="store_true", help="check an assembled flat or graded walkway")
    action.add_argument("--check-motion", action="store_true", help="play the selected editable clip and measure planted paws")
    parser.add_argument("--clearance-height", type=float, help="required headroom in studs for path checks and replacement previews (default 6)")
    parser.add_argument("--clip", help="exact editable clip name under the selected model for --check-motion")
    parser.add_argument("--max-slide", type=float, help="allowed planted paw slide in studs for --check-motion (default 0.10)")
    parser.add_argument("--output", type=Path, help="new .rbxm path for --export-package")
    parser.add_argument("--allow-hosted", action="store_true", help="include reviewed hosted Roblox asset references")
    parser.add_argument("--visual-reviewed", action="append", default=[], metavar="MODEL_PATH",
                        help="exact path of a model with completed visual review; repeat for --check-release")
    parser.add_argument("--focus-attachment", action="append", default=[], metavar="NAME",
                        help="one segment of a changed attachment's relative path; repeat from parent to attachment")
    return parser


def main():
    parser = build_parser()
    args = parser.parse_args()
    if args.kind and (args.preview_stud_repair or args.apply_stud_repair or args.preview_package
                      or args.export_package or args.check_selection or args.check_path or args.check_motion
                      or args.check_folder or args.check_release or args.focus_folder_finding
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
    if args.visual_reviewed and not args.check_release:
        parser.error("--visual-reviewed requires --check-release.")
    if args.focus_attachment and not args.compare_asset_version:
        parser.error("--focus-attachment requires --compare-asset-version.")
    if bool(args.output) != bool(args.export_package):
        parser.error("--export-package and --output must be used together.")
    if args.focus_folder_finding and not args.studio:
        parser.error("--focus-folder-finding requires --studio with the returned studioId.")
    if args.apply_path_module_replacement and not args.studio:
        parser.error("--apply-path-module-replacement requires --studio with the returned studioId.")
    if args.test_path_module_replacement and not args.studio:
        parser.error("--test-path-module-replacement requires --studio with the returned studioId.")
    args.exact_studio_id = bool(args.focus_folder_finding or args.apply_path_module_replacement
                                or args.test_path_module_replacement)
    try:
        report = asyncio.run(inspect(args))
    except (OSError, RuntimeError, ValueError) as error:
        print(json.dumps({"status": "ERROR", "reason": str(error)}))
        return 1
    print(json.dumps(report, indent=2))
    return int(report["status"] in ("INVALID", "BLOCKED"))


if __name__ == "__main__":
    raise SystemExit(main())
