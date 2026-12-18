"""Local message files shared by Blender and the StudAsset3D client."""

import json
import os
from pathlib import Path
import stat
from tempfile import NamedTemporaryFile


ROOT = Path.home() / ".studasset3d" / "blender-sessions"
VERSION = 1
SESSION_TTL = 10
GLB_LIMIT_MAX = 2**31 - 1
PAINT_UV_NAME_MAX = 128
GLB_LIMITS = {
    "max_triangles_per_mesh": "Maximum evaluated triangles per selected mesh",
    "max_materials_per_mesh": "Maximum distinct face-assigned materials per selected mesh",
    "max_texture_dimension": "Maximum width or height in pixels per source texture",
}


def validate_glb_budget(limits):
    if (not isinstance(limits, dict) or set(limits) - GLB_LIMITS.keys()
            or any(type(value) is not int or not 1 <= value <= GLB_LIMIT_MAX for value in limits.values())):
        raise ValueError("GLB limits must use the supported names and positive whole numbers.")


def validate_paint_uv(name):
    if not isinstance(name, str) or not name.strip() or len(name) > PAINT_UV_NAME_MAX:
        raise ValueError("Provide the exact name of the paint UV map.")


def safe_stat(path):
    info = path.lstat()
    if stat.S_ISLNK(info.st_mode) or (
        getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT
    ):
        raise OSError("The Blender connection uses an indirect filesystem entry.")
    return info


def safe_directory(path):
    try:
        return stat.S_ISDIR(safe_stat(path).st_mode)
    except OSError:
        return False


def safe_file(path):
    try:
        return stat.S_ISREG(safe_stat(path).st_mode)
    except OSError:
        return False


def read_json(path, *, limit):
    if not safe_directory(path.parent) or not safe_file(path):
        raise OSError("The Blender connection message is unavailable.")
    with path.open("rb") as stream:
        data = stream.read(limit + 1)
    if len(data) > limit:
        raise ValueError("The Blender connection message is too large.")
    try:
        document = json.loads(data)
    except RecursionError as error:
        raise ValueError("The Blender connection message has too many nested objects.") from error
    if not isinstance(document, dict):
        raise ValueError("The Blender connection message must be an object.")
    return document


def write_json(path, document):
    if not safe_directory(path.parent):
        raise OSError("The Blender connection folder is unavailable.")
    try:
        current = safe_stat(path)
    except FileNotFoundError:
        pass
    else:
        if not stat.S_ISREG(current.st_mode):
            raise OSError("The Blender connection message is not a regular file.")
    temporary = None
    try:
        with NamedTemporaryFile(mode="w", encoding="utf-8", dir=path.parent,
                                prefix=".message-", delete=False) as stream:
            temporary = Path(stream.name)
            json.dump(document, stream, ensure_ascii=True, allow_nan=False, separators=(",", ":"))
        os.replace(temporary, path)
    finally:
        if temporary is not None:
            temporary.unlink(missing_ok=True)
