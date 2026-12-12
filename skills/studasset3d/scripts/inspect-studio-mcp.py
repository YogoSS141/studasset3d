"""Inspect, repair, package, or test the selected model through Roblox Studio MCP."""

import argparse
import asyncio
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
from uuid import UUID, uuid4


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


def select_studio(studios, target):
    if not studios:
        raise RuntimeError("No Studio is connected. Open the intended place and enable Studio as MCP server.")
    if target:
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
        f"local kind = {kind_literal}\n"
        f"local previewRepair = {str(args.preview_stud_repair).lower()}\n"
        f"local approvedPreview = {preview_literal}\n"
        f"local function inspectStructure()\n{structure}\nend\n"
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

        # Publish a complete file without replacing an existing file, even if another export wins the race.
        if os.name == "nt":
            temporary.rename(destination)
        else:
            os.link(temporary, destination)
        report.update(status="EXPORTED", output=str(destination))
    finally:
        if temporary is not None:
            temporary.unlink(missing_ok=True)


def path_code(height):
    module = (Path(__file__).resolve().parent / "preview-path-grid.luau").read_text(encoding="utf-8")
    return (
        f"local function loadPathGrid()\n{module}\nend\n"
        "local selected = game:GetService('Selection'):Get()\n"
        "local model = if #selected == 1 then selected[1] else nil\n"
        f"local report = loadPathGrid()(model, 'inspectPlaced', {height})\n"
        "return game:GetService('HttpService'):JSONEncode(report)"
    )


def motion_code(stage, options):
    scripts = Path(__file__).resolve().parent
    source = (scripts / "check-selected-animal-motion.luau").read_text(encoding="utf-8")
    payload = json.dumps(options, ensure_ascii=False, allow_nan=False)
    equals = "="
    while f"]{equals}]" in payload:
        equals += "="
    loaders = ""
    if stage == "play":
        motion = (scripts / "control-animal-motion.luau").read_text(encoding="utf-8")
        checker = (scripts / "check-animal-motion.luau").read_text(encoding="utf-8")
        loaders = f"local function loadMotion()\n{motion}\nend\nlocal function loadMotionCheck()\n{checker}\nend\n"
    return (
        f'local motionStage = "{stage}"\n'
        f'local options = game:GetService("HttpService"):JSONDecode([{equals}[{payload}]{equals}])\n'
        + loaders + source
    )


async def check_motion(args, studio, call_tool, run_studio):
    prepared = await run_studio(motion_code("prepare", {"clipName": args.clip}))
    if prepared["status"] != "READY":
        return prepared
    studio_id = studio["id"]
    job = str(uuid4())
    paths = {name: prepared[name] for name in ("modelPath", "clipPath")}

    async def wait_for_mode(datamodel):
        for _ in range(80):
            connected = (await call_tool("list_roblox_studios", {}))["studios"]
            for entry in connected:
                if entry["id"] != studio_id:
                    continue
                if datamodel == "Edit" and entry.get("mode") == "Edit":
                    return
                if datamodel == "Server" and entry.get("mode") != "Edit" and "Server" in entry.get("state", ""):
                    return
            await asyncio.sleep(0.25)
        raise RuntimeError(f"{studio['name']} did not reach {datamodel} Mode.")

    started = False
    try:
        await call_tool("start_stop_play", {"studio_id": studio_id, "is_start": True}, decode_json=False)
        started = True
        await wait_for_mode("Server")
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
            await wait_for_mode("Edit")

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


async def inspect(args):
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
            raise RuntimeError(message or f"Studio MCP could not run {name}.")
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
        studio = select_studio((await call_tool("list_roblox_studios", {}))["studios"], args.studio)
        async def run_studio(code, datamodel="Edit"):
            return await call_tool("execute_luau", {
                "studio_id": studio["id"], "datamodel_type": datamodel, "code": code,
            }, timeout=30)

        if args.preview_package or args.export_package:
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
                        await save_package(args.output, report, run_studio, transfer_id)
                finally:
                    try:
                        await run_studio(
                            f"if _G.StudAsset3DPackageMcp then {key} = nil end; return 'true'"
                        )
                    except (OSError, RuntimeError, ValueError):
                        pass  # Studio also expires incomplete transfers.
        elif args.check_path:
            report = await run_studio(path_code(args.clearance_height or 6))
        elif args.check_motion:
            report = await check_motion(args, studio, call_tool, run_studio)
        else:
            report = await run_studio(inspection_code(args))
        report["studio"] = studio["name"]
        return report
    finally:
        if process.returncode is None:
            try:
                process.terminate()
            except ProcessLookupError:
                pass
        await process.wait()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--studio", help="exact Studio title or ID, required with several connected places")
    parser.add_argument("--kind", choices=("inanimate", "plant", "animal"),
                        help="use this stud rule for the current check without saving it on the model")
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--preview-stud-repair", action="store_true", help="show an authored stud repair in Studio")
    action.add_argument("--apply-stud-repair", metavar="PREVIEW_ID", type=UUID,
                        help="apply this still-active preview to its selected model")
    action.add_argument("--preview-package", action="store_true", help="show the selected model's package contents")
    action.add_argument("--export-package", metavar="PREVIEW_ID", type=UUID, help="save the previewed model as .rbxm")
    action.add_argument("--check-path", action="store_true", help="check an assembled grid path for seam and headroom problems")
    action.add_argument("--check-motion", action="store_true", help="play the selected editable clip and measure planted paws")
    parser.add_argument("--clearance-height", type=float, help="required headroom in studs for --check-path (default 6)")
    parser.add_argument("--clip", help="exact editable clip name under the selected model for --check-motion")
    parser.add_argument("--max-slide", type=float, help="allowed planted paw slide in studs for --check-motion (default 0.10)")
    parser.add_argument("--output", type=Path, help="new .rbxm path for --export-package")
    parser.add_argument("--allow-hosted", action="store_true", help="include reviewed hosted Roblox asset references")
    args = parser.parse_args()
    if args.kind and (args.preview_stud_repair or args.apply_stud_repair or args.preview_package
                      or args.export_package or args.check_path or args.check_motion):
        parser.error("--kind is only available for inspection.")
    if args.clearance_height is not None and (not args.check_path or not 1 <= args.clearance_height <= 30):
        parser.error("--clearance-height must be 1 to 30 studs and requires --check-path.")
    if args.clip is not None and (not args.check_motion or not args.clip.strip()):
        parser.error("--clip requires --check-motion and a non-empty clip name.")
    if args.max_slide is not None and (not args.check_motion or not 0 < args.max_slide <= 10):
        parser.error("--max-slide must be greater than 0 and at most 10 studs and requires --check-motion.")
    if args.allow_hosted and not args.preview_package:
        parser.error("--allow-hosted is only available for --preview-package.")
    if bool(args.output) != bool(args.export_package):
        parser.error("--export-package and --output must be used together.")
    try:
        if args.output:
            output = args.output.expanduser()
            if output.suffix.lower() != ".rbxm":
                raise RuntimeError("The output must have the .rbxm extension.")
            directory = output.parent.resolve(strict=True)
            if not directory.is_dir():
                raise NotADirectoryError(f"The output directory is not a directory: {directory}")
            args.output = directory / output.name
            if os.path.lexists(args.output):
                raise FileExistsError(f"The output already exists: {args.output}")
        report = asyncio.run(inspect(args))
    except (OSError, RuntimeError, ValueError) as error:
        print(json.dumps({"status": "ERROR", "reason": str(error)}))
        return 1
    print(json.dumps(report, indent=2))
    return int(report["status"] in ("INVALID", "BLOCKED"))


if __name__ == "__main__":
    raise SystemExit(main())
