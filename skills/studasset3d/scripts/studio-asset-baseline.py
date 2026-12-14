"""Validate the portable JSON used by the Studio asset version check."""

import json


MAX_BYTES = 256 * 1024


def number_array(value, length):
    return isinstance(value, list) and len(value) == length and all(
        type(item) in (int, float) and -3.4e38 <= item <= 3.4e38 for item in value
    )


def transform(value):
    return number_array(value, 12) and all(abs(item) <= 1.0001 for item in value[3:])


def path_parts(value):
    return isinstance(value, list) and all(isinstance(name, str) for name in value)


def validate(baseline):
    if (not isinstance(baseline, dict) or baseline.get("format") != "StudAsset3D.AssetBaseline"
            or type(baseline.get("version")) is not int or baseline["version"] != 1):
        raise ValueError("Choose a version 1 StudAsset3D asset baseline.")
    dimensions = baseline.get("dimensions")
    if (not isinstance(baseline.get("model"), str) or not path_parts(baseline.get("referencePart"))
            or not number_array(dimensions, 3) or min(dimensions) <= 0 or not transform(baseline.get("pivot"))):
        raise ValueError("The baseline has invalid dimensions, pivot, or reference part.")

    paths = set()
    attachments = baseline.get("attachments")
    if not isinstance(attachments, list):
        raise ValueError("The baseline must list its attachments.")
    for attachment in attachments:
        if (not isinstance(attachment, dict) or not path_parts(attachment.get("path")) or not attachment["path"]
                or not transform(attachment.get("frame"))):
            raise ValueError("The baseline contains an invalid attachment path or transform.")
        path = tuple(attachment["path"])
        if path in paths:
            raise ValueError("The baseline contains duplicate attachment paths.")
        paths.add(path)
    return baseline


def read(path):
    if not path.is_file() or path.suffix.lower() != ".json":
        raise ValueError("Choose an existing StudAsset3D baseline .json file.")
    with path.open("rb") as file:
        data = file.read(MAX_BYTES + 1)
    if len(data) > MAX_BYTES:
        raise ValueError("The baseline JSON exceeds 256 KiB.")
    return validate(json.loads(data))


def encode(baseline):
    data = (json.dumps(validate(baseline), ensure_ascii=False, allow_nan=False, separators=(",", ":")) + "\n").encode("utf-8")
    if len(data) > MAX_BYTES:
        raise ValueError("This asset's baseline JSON exceeds 256 KiB. Compare a smaller module.")
    return data
