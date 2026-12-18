"""Check for self-contained geometry and maps in a user-identified local GLB."""

import base64
import hashlib
import json
import os
import struct
from pathlib import Path


def read_container(stream):
    size = stream.seek(0, 2)
    stream.seek(0)
    magic, version, length = struct.unpack("<4sII", stream.read(12))
    if magic != b"glTF" or version != 2 or length != size:
        raise ValueError("The file is not a complete GLB 2 container.")
    json_length, kind = struct.unpack("<I4s", stream.read(8))
    if kind != b"JSON" or json_length % 4 or json_length > size - 20:
        raise ValueError("The GLB JSON chunk is missing or invalid.")
    if json_length > 64 * 1024 * 1024:
        raise ValueError("The GLB metadata is too large for the local backup check.")
    document = json.loads(stream.read(json_length))
    binary = None
    while stream.tell() < length:
        chunk_length, kind = struct.unpack("<I4s", stream.read(8))
        if chunk_length % 4 or stream.tell() + chunk_length > length:
            raise ValueError("A GLB chunk extends past the file.")
        if kind == b"BIN\0":
            if binary is not None:
                raise ValueError("The GLB has multiple BIN chunks.")
            binary = chunk_length
        stream.seek(chunk_length, 1)
    if not isinstance(document, dict) or document.get("asset", {}).get("version") != "2.0":
        raise ValueError("The file does not contain a glTF 2.0 document.")
    if document.get("extensionsRequired"):
        raise ValueError("Required glTF extensions prevent verifying this backup.")
    return document, binary


def inline_size(uri):
    if not isinstance(uri, str) or not uri.startswith("data:"):
        raise ValueError("The GLB references geometry or images outside the file.")
    header, separator, data = uri.partition(",")
    if not separator or not header.endswith(";base64"):
        raise ValueError("The embedded buffer or image has an unsupported data URI.")
    return len(base64.b64decode(data, validate=True))


def indexed(items, index):
    if type(index) is not int or not 0 <= index < len(items):
        raise ValueError("The GLB has a missing or invalid data reference.")
    return items[index]


def embedded_components(document, binary):
    lengths = []
    for index, entry in enumerate(document.get("buffers", ())):
        length = entry["byteLength"]
        if "uri" in entry:
            available = inline_size(entry["uri"])
        elif index == 0 and binary is not None:
            available = binary
            if binary - length > 3:
                raise ValueError("The GLB BIN chunk does not match its buffer.")
        else:
            raise ValueError("The GLB buffer is missing embedded data.")
        if type(length) is not int or not 0 < length <= available:
            raise ValueError("The GLB buffer is truncated or empty.")
        lengths.append(length)

    views = document.get("bufferViews", ())
    for view in views:
        offset, length = view.get("byteOffset", 0), view["byteLength"]
        if type(offset) is not int or type(length) is not int or offset < 0 or length <= 0:
            raise ValueError("A GLB buffer view has an invalid range.")
        if offset + length > indexed(lengths, view["buffer"]):
            raise ValueError("A GLB buffer view exceeds its embedded buffer.")

    images = document.get("images", ())
    for image in images:
        if "uri" in image:
            if inline_size(image["uri"]) == 0:
                raise ValueError("A GLB image is empty.")
        else:
            indexed(views, image["bufferView"])
            if image.get("mimeType") not in {"image/png", "image/jpeg"}:
                raise ValueError("A GLB image is missing a supported image type.")

    materials, textures = document.get("materials", ()), document.get("textures", ())
    accessors = document.get("accessors", ())
    components = set()
    for mesh in document.get("meshes", ()):
        for primitive in mesh["primitives"]:
            accessor = indexed(accessors, primitive["attributes"]["POSITION"])
            view = indexed(views, accessor["bufferView"])
            count, offset, stride = accessor["count"], accessor.get("byteOffset", 0), view.get("byteStride", 12)
            if (accessor["type"], accessor["componentType"]) != ("VEC3", 5126) or count < 1 or offset < 0 or stride < 12:
                raise ValueError("The mesh positions are missing or use an unsupported format.")
            if offset + (count - 1) * stride + 12 > view["byteLength"]:
                raise ValueError("The mesh positions exceed their embedded buffer view.")
            components.add("geometry")
            if "material" not in primitive:
                continue
            material = indexed(materials, primitive["material"])
            pbr = material.get("pbrMetallicRoughness", {})
            for slots, key, roles in (
                (pbr, "baseColorTexture", {"color"}), (material, "normalTexture", {"normal"}),
                (pbr, "metallicRoughnessTexture", {"metallic", "roughness"}),
                (material, "emissiveTexture", {"emissive"}),
            ):
                if key in slots:
                    texture = indexed(textures, slots[key]["index"])
                    indexed(images, texture["source"])
                    components.update(roles)
    if "geometry" not in components:
        raise ValueError("The GLB has no embedded mesh geometry.")
    return components


def file_stamp(info):
    return info.st_dev, info.st_ino, info.st_size, info.st_mtime_ns, info.st_ctime_ns


def check(path, required):
    path = Path(path)
    result = {"file": str(path)}
    try:
        if not path.is_absolute() or path.drive.startswith("\\\\") or path.suffix.casefold() != ".glb":
            raise ValueError("Choose an existing local .glb file by absolute path.")
        path = path.resolve(strict=True)
        if path.drive.startswith("\\\\") or not path.is_file():
            raise ValueError("Choose an existing local .glb file by absolute path.")
        path_before = file_stamp(path.stat())
        with path.open("rb") as stream:
            original = file_stamp(os.fstat(stream.fileno()))
            components = embedded_components(*read_container(stream))
            stream.seek(0)
            digest = hashlib.file_digest(stream, "sha256").hexdigest()
            if (original[:4] != path_before[:4] or original != file_stamp(os.fstat(stream.fileno()))
                    or path_before != file_stamp(path.stat())):
                raise ValueError("The GLB changed during the check. Try again after it finishes saving.")
    except (OSError, ValueError, KeyError, TypeError, AttributeError, OverflowError, struct.error, RecursionError, RuntimeError) as error:
        return {**result, "status": "UNVERIFIED", "reason": str(error)}
    result.update(file=str(path), sha256=digest, embeddedComponents=sorted(components))
    missing = sorted(set(required) - components)
    if missing:
        return {**result, "status": "MISSING_COMPONENTS", "missing": missing}
    return {**result, "status": "LOCAL_GLB_CANDIDATE",
            "reason": "The GLB contains the required embedded geometry and material channels."}
