"""Store the latest local traversal result per place, asset path, and test mode."""

import hashlib
import json
import math
import os
from pathlib import Path
import subprocess
import sys
import tempfile


SCHEMA = 1
MODES = ("graded_walkway", "gate_scenarios")
ROLES = ("primary", "alternate")


def history_root():
    if sys.platform == "win32" and os.environ.get("LOCALAPPDATA"):
        return Path(os.environ["LOCALAPPDATA"]) / "StudAsset3D" / "traversal-history"
    if sys.platform == "darwin":
        return Path.home() / "Library" / "Application Support" / "StudAsset3D" / "traversal-history"
    return Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local" / "state") / "studasset3d" / "traversal-history"


def with_local_file(studio):
    file = studio.get("file")
    if sys.platform != "win32" or not isinstance(file, str) or not file or Path(file).is_absolute():
        return studio
    # Some Studio MCP versions return only the filename. Match the full path shown in the Studio window.
    command = (
        "[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)\n"
        "Get-Process -Name RobloxStudioBeta -ErrorAction SilentlyContinue | "
        "Where-Object MainWindowTitle | ForEach-Object MainWindowTitle"
    )
    try:
        result = subprocess.run(
            ["powershell.exe", "-NoProfile", "-NonInteractive", "-Command", command],
            capture_output=True, encoding="utf-8", timeout=5, check=True, creationflags=subprocess.CREATE_NO_WINDOW,
        )
    except (OSError, UnicodeError, subprocess.SubprocessError):
        return studio
    candidates = []
    for title in result.stdout.splitlines():
        path = Path(title.removesuffix(" - Roblox Studio"))
        if path.name.casefold() == Path(file).name.casefold():
            candidates.append(path)
    if len(candidates) == 1 and candidates[0].is_absolute() and candidates[0].is_file():
        return {**studio, "file": str(candidates[0])}
    return studio


def place_key(studio):
    file = studio.get("file")
    if isinstance(file, str) and file:
        path = Path(file)
        if path.is_absolute() and path.suffix.lower() in {".rbxl", ".rbxlx"}:
            return ["file", os.path.normcase(os.path.normpath(file))]
    place_id = studio.get("placeId")
    if studio.get("persistedToCloud") is True and type(place_id) is int and place_id > 0:
        return ["roblox", place_id]
    return None


def destination(place, path, mode):
    key = json.dumps([place, path, mode], ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    return history_root() / (hashlib.sha256(key).hexdigest() + ".json")


def valid_path(path):
    return isinstance(path, list) and bool(path) and all(isinstance(name, str) for name in path)


def valid_vector(value, length):
    return isinstance(value, list) and len(value) == length and all(
        type(component) in (int, float) and math.isfinite(component) for component in value
    )


def valid_entry(entry, path, mode):
    if not isinstance(entry, dict) or not valid_path(path):
        return False
    revision, evidence = entry.get("revision"), entry.get("evidence")
    if not isinstance(revision, dict) or not isinstance(evidence, dict):
        return False
    if (revision.get("path") != path or not isinstance(revision.get("modelRevision"), str)
            or evidence.get("mode") != mode):
        return False
    if mode == "wall_visual":
        digest = revision["modelRevision"]
        return (len(digest) == 64 and all(char in "0123456789abcdef" for char in digest)
                and evidence.get("status") in ("PASS", "FAIL", "PENDING")
                and type(evidence.get("recordedAt")) is int and evidence["recordedAt"] > 0
                and isinstance(evidence.get("reason"), str) and 0 < len(evidence["reason"]) <= 200)
    if (evidence.get("status") not in ("PASS", "ISSUE", "INCOMPLETE")
            or not isinstance(evidence.get("testedAt"), str) or not evidence["testedAt"]):
        return False
    if mode in {"graded_walkway", "wall_kit"}:
        return "gateSnapshots" not in revision
    if mode != "gate_scenarios":
        return False
    snapshots, gates = revision.get("gateSnapshots"), revision.get("gates")
    if not isinstance(snapshots, dict) or not isinstance(gates, dict):
        return False
    for role in ROLES:
        snapshot, gate = snapshots.get(role), gates.get(role)
        if (not isinstance(snapshot, dict) or not valid_path(snapshot.get("path"))
                or not valid_vector(snapshot.get("open"), 12) or not valid_vector(snapshot.get("closed"), 12)
                or not valid_vector(snapshot.get("size"), 3) or not isinstance(snapshot.get("collisionGroup"), str)
                or not isinstance(gate, dict) or not isinstance(gate.get("fingerprint"), str)):
            return False
    return True


def store(studio, entry):
    place = place_key(studio)
    if place is None:
        return {"storage": "session", "storageReason": "Studio did not identify this place by an absolute local file path or Roblox place ID."}
    path, mode = entry["revision"]["path"], entry["evidence"]["mode"]
    if not valid_entry(entry, path, mode):
        return {"storage": "session", "storageReason": "The result could not be saved in the local history format."}
    target = destination(place, path, mode)
    temporary = None
    try:
        target.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.NamedTemporaryFile(dir=target.parent, encoding="utf-8", mode="w", delete=False) as output:
            temporary = Path(output.name)
            json.dump({"schema": SCHEMA, "place": place, "entry": entry}, output, ensure_ascii=False, allow_nan=False)
            output.write("\n")
        temporary.replace(target)
    except (OSError, ValueError):
        return {"storage": "session", "storageReason": "Could not write the local history file."}
    finally:
        if temporary is not None:
            try:
                temporary.unlink(missing_ok=True)
            except OSError:
                pass
    return {"storage": "local"}


def reject_nonfinite(value):
    raise ValueError(f"Unexpected non-finite number in traversal history: {value}")


def load(studio, path, *, modes=MODES):
    place = place_key(studio)
    if place is None:
        return {}
    entries = {}
    for mode in modes:
        try:
            payload = json.loads(destination(place, path, mode).read_text(encoding="utf-8"),
                                 parse_constant=reject_nonfinite)
            if isinstance(payload, dict) and payload.get("schema") == SCHEMA and payload.get("place") == place:
                entry = payload.get("entry")
                if valid_entry(entry, path, mode):
                    entries[mode] = entry
        except (OSError, ValueError, OverflowError):
            continue
    return entries
