"""Keep local GLB fingerprints and optional import settings for Studio models."""

import hashlib
import json
import os
from pathlib import Path
import re
import runpy
import tempfile
from uuid import UUID


studio_history = runpy.run_path(str(Path(__file__).with_name("studio-traversal-history.py")))


def history_root():
    return studio_history["history_root"]().with_name("glb-import-history")


def place_key(studio):
    file = studio.get("file")
    if file:
        try:
            path = Path(file)
            if not path.is_absolute() or path.suffix.lower() not in {".rbxl", ".rbxlx"}:
                return None
            path = path.resolve(strict=True)
            if not path.is_file():
                return None
            return ["file", os.path.normcase(str(path))]
        except (OSError, RuntimeError, TypeError, ValueError):
            return None
    return studio_history["place_key"](studio)


def valid_settings(settings):
    if not isinstance(settings, dict) or settings.keys() != {"studsPerUnit", "pivot", "front"}:
        return False
    scale = settings["studsPerUnit"]
    return (type(scale) in (int, float) and 0 < scale <= 1e6
            and settings["pivot"] in ("scene_origin", "importer_default")
            and settings["front"] in ("+X", "-X", "+Z", "-Z"))


def valid_entry(entry):
    if not isinstance(entry, dict):
        return False
    try:
        history_id = entry["id"]
        if not isinstance(history_id, str) or str(UUID(history_id, version=4)) != history_id:
            return False
        return (type(entry["recordedAt"]) is int and entry["recordedAt"] > 0
                and all(isinstance(entry[key], str) and re.fullmatch(r"[0-9a-f]{64}", entry[key])
                        for key in ("sha256", "revision")))
    except (KeyError, ValueError):
        return False


def destination(place, history_id):
    key = json.dumps([place, history_id], ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    return history_root() / (hashlib.sha256(key).hexdigest() + ".json")


def store(place, entry):
    if place is None or not valid_entry(entry):
        return False
    if "settings" in entry and not valid_settings(entry["settings"]):
        return False
    target = destination(place, entry["id"])
    temporary = None
    try:
        target.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.NamedTemporaryFile(dir=target.parent, encoding="utf-8", mode="w", delete=False) as output:
            temporary = Path(output.name)
            json.dump({"schema": 1, "place": place, "entry": entry}, output, ensure_ascii=False, allow_nan=False)
            output.write("\n")
        temporary.replace(target)
        return True
    except (OSError, ValueError):
        return False
    finally:
        if temporary is not None:
            try:
                temporary.unlink(missing_ok=True)
            except OSError:
                pass


def load(studio, history_id):
    place = place_key(studio)
    if place is None or not isinstance(history_id, str):
        return None
    try:
        path = destination(place, history_id)
        with path.open(encoding="utf-8") as source:
            data = json.loads(source.read(8192))
        if not isinstance(data, dict) or data.get("schema") != 1 or data.get("place") != place:
            return None
        entry = data.get("entry")
        if not valid_entry(entry) or entry["id"] != history_id:
            return None
        if "settings" in entry and not valid_settings(entry["settings"]):
            del entry["settings"]
        return entry
    except (OSError, ValueError, RecursionError):
        return None
