"""Opt-in local bridge from the StudAsset3D MCP tool to Blender's main thread."""

from pathlib import Path
import re
import time
from uuid import uuid4

import bpy

from .inspect_asset import inspect_selection
from .mailbox import (
    ROOT, SESSION_TTL, VERSION, read_json, safe_directory, safe_file,
    validate_glb_budget, validate_paint_uv, write_json,
)


bl_info = {
    "name": "StudAsset3D Blender Inspector",
    "author": "StudAsset3D contributors",
    "version": (1, 3, 0),
    "blender": (4, 3, 0),
    "description": "Allow the local StudAsset3D MCP tool to inspect the current mesh selection",
    "category": "3D View",
}

POLL_INTERVAL = 0.25
HEARTBEAT_INTERVAL = 2.0
REQUEST_LIMIT = 1024
ARTIFACT_TTL = SESSION_TTL * 3
ARTIFACT_NAME = re.compile(r"(request|response)-([0-9a-f]{32})\.json")


class BlenderSession:
    def __init__(self, directory):
        self.directory = directory
        self.id = directory.name.removeprefix("session-")
        self.heartbeat = 0.0
        self.processed = {}

    def identity(self):
        windows = bpy.context.window_manager.windows if bpy.context.window_manager else ()
        if len(windows) == 1:
            scene = windows[0].scene
        elif bpy.app.background and not windows:
            scene = bpy.context.scene
        else:
            scene = None
        return {
            "sessionId": self.id,
            "fileName": Path(bpy.data.filepath).name or "Untitled",
            "scene": scene.name if scene else ("Multiple windows" if windows else "No active scene"),
        }

    def inspect(self, entry):
        keys = {"version", "action", "studded"}
        if (not keys <= entry.keys() <= keys | {"glb_budget", "paint_uv"}
                or type(entry["version"]) is not int or entry["version"] != VERSION
                or entry["action"] != "inspect_selection" or type(entry["studded"]) is not bool):
            return {"status": "INVALID", "reason": "Expected a StudAsset3D inspection request."}
        glb_budget = entry.get("glb_budget")
        paint_uv = entry.get("paint_uv")
        try:
            if "paint_uv" in entry:
                validate_paint_uv(paint_uv)
                if "glb_budget" not in entry:
                    glb_budget = {}
            if glb_budget is not None or "glb_budget" in entry:
                validate_glb_budget(glb_budget)
        except ValueError as error:
            return {"status": "INVALID", "reason": str(error)}

        manager = bpy.context.window_manager
        windows = list(manager.windows) if manager else []
        options = {"studded": entry["studded"], "glb_budget": glb_budget, "paint_uv": paint_uv}
        if len(windows) == 1:
            with bpy.context.temp_override(window=windows[0]):
                return inspect_selection(bpy.context, **options)
        if not windows and bpy.app.background:
            return inspect_selection(bpy.context, **options)
        if not windows:
            return {"status": "INVALID", "reason": "Open a Blender window and select the intended mesh."}
        return {
            "status": "INVALID",
            "reason": "This Blender instance has several windows. Leave only the intended asset window open before checking.",
        }

    def handle(self, request, response):
        try:
            entry = read_json(request, limit=REQUEST_LIMIT)
        except (OSError, ValueError, RecursionError):
            report = {"status": "INVALID", "reason": "Could not read a valid StudAsset3D inspection request."}
        else:
            try:
                report = self.inspect(entry)
            except Exception:
                report = {
                    "status": "ERROR",
                    "reason": "Blender could not inspect this selection. Return to Object Mode and retry.",
                }
        # The client removes a request on timeout. Do not publish a known late reply.
        if safe_file(request):
            write_json(response, {**report, **self.identity()})

    def poll(self):
        if not all(safe_directory(path) for path in (ROOT.parent, ROOT, self.directory)):
            return
        monotonic = time.monotonic()
        if monotonic - self.heartbeat >= HEARTBEAT_INTERVAL:
            write_json(self.directory / "session.json", {"version": VERSION, **self.identity()})
            self.heartbeat = monotonic

        now = time.time()
        self.processed = {
            nonce: when for nonce, when in self.processed.items() if monotonic - when < ARTIFACT_TTL
        }
        handled_request = False
        for artifact in self.directory.iterdir():
            match = ARTIFACT_NAME.fullmatch(artifact.name)
            if match is None or not safe_file(artifact):
                continue
            age = now - artifact.lstat().st_mtime
            if age > ARTIFACT_TTL:
                artifact.unlink(missing_ok=True)
                continue
            kind, nonce = match.groups()
            if handled_request or kind == "response" or not -1 <= age <= SESSION_TTL or nonce in self.processed:
                continue
            response = self.directory / f"response-{nonce}.json"
            if safe_file(response):
                continue
            # At most one inspection per tick keeps a queue from monopolizing Blender.
            self.processed[nonce] = monotonic
            self.handle(artifact, response)
            handled_request = True

    def close(self):
        if not all(safe_directory(path) for path in (ROOT.parent, ROOT, self.directory)):
            return
        for artifact in self.directory.iterdir():
            if (artifact.name == "session.json" or ARTIFACT_NAME.fullmatch(artifact.name)) and safe_file(artifact):
                artifact.unlink(missing_ok=True)
        self.directory.rmdir()


_session = None


def _poll_bridge():
    if _session is None:
        return None
    try:
        _session.poll()
    except (OSError, ValueError):
        # File contention is transient. A failed heartbeat naturally expires on the client.
        pass
    return POLL_INTERVAL


def register():
    """Start the local inspection bridge when the user enables the add-on."""
    global _session
    if _session is not None:
        return
    for directory in (ROOT.parent, ROOT):
        directory.mkdir(mode=0o700, exist_ok=True)
        if not safe_directory(directory):
            raise RuntimeError("StudAsset3D needs a regular local mailbox directory.")
    directory = ROOT / f"session-{uuid4().hex}"
    directory.mkdir(mode=0o700)
    _session = BlenderSession(directory)
    bpy.app.timers.register(_poll_bridge, first_interval=0.0, persistent=True)


def unregister():
    """Stop inspection and remove this add-on instance's regular mailbox files."""
    global _session
    if bpy.app.timers.is_registered(_poll_bridge):
        bpy.app.timers.unregister(_poll_bridge)
    if _session is not None:
        try:
            _session.close()
        except OSError:
            # An unrecognized entry or another process can hold the directory open.
            pass
        finally:
            _session = None
