"""Compare an explicitly paired Blender mesh and Studio MeshPart."""

import math


POSITION_TOLERANCE = 0.02
SIZE_RELATIVE_TOLERANCE = 0.01
ANGLE_TOLERANCE = 2.0
AXIS_TOLERANCE = 1e-5
AXES = ("width", "height", "depth")
CHANNELS = {"color", "normal", "roughness", "metalness"}
BLENDER_UP = (0, 0, 1)
LOCAL_AXES = {
    sign + axis: tuple(direction if i == index else 0 for i in range(3))
    for index, axis in enumerate("XYZ")
    for sign, direction in (("+", 1), ("-", -1))
}


def finite_number(value):
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return None
    try:
        return float(value) if math.isfinite(value) else None
    except OverflowError:
        return None


def vector(value):
    if not isinstance(value, (list, tuple)) or len(value) != 3:
        return None
    values = tuple(finite_number(item) for item in value)
    return values if all(item is not None for item in values) else None


def direction(value):
    values = vector(value)
    if values is None:
        return None
    length = math.hypot(*values)
    if not math.isfinite(length) or not math.isclose(length, 1, abs_tol=1e-4):
        return None
    return tuple(item / length for item in values)


def dot(first, second):
    return sum(a * b for a, b in zip(first, second))


def signed_axes(front, up):
    if front is None or up is None or abs(dot(front, up)) > AXIS_TOLERANCE:
        return None
    right = (
        front[1] * up[2] - front[2] * up[1],
        front[2] * up[0] - front[0] * up[2],
        front[0] * up[1] - front[1] * up[0],
    )
    return right, up, front


def exact_blender_axes(front, up):
    if up is None or math.dist(up, BLENDER_UP) > AXIS_TOLERANCE or front is None:
        return None
    for label in ("+X", "-X", "+Y", "-Y"):
        cardinal = LOCAL_AXES[label]
        if math.dist(front, cardinal) <= AXIS_TOLERANCE:
            return signed_axes(cardinal, BLENDER_UP)
    return None


def studio_coordinates(blender):
    x, y, z = blender
    return x, z, -y


def local_axis(label):
    return LOCAL_AXES.get(label) if isinstance(label, str) else None


def comparison_record(expected, measured, tolerance):
    difference = measured - expected
    return {
        "expected": round(expected, 6),
        "measured": round(measured, 6),
        "difference": round(difference, 6),
        "tolerance": round(tolerance, 6),
        "status": "PASS" if abs(difference) <= tolerance else "ISSUE",
    }


def compare_orientation(source, target, findings):
    axes = source.get("worldAxes")
    up = direction(axes.get("Z")) if isinstance(axes, dict) else None
    outcome = {}
    for label, expected_axis in (("front", direction(source.get("frontWorld"))), ("up", up)):
        actual = direction(target.get(label + "World"))
        code = label.upper()
        if expected_axis is None or actual is None:
            outcome[label] = {"status": "REVIEW"}
            findings.append({
                "severity": "review", "code": f"{code}_UNVERIFIED",
                "message": f"Declare or verify the {label} axis in Blender and Studio.",
            })
            continue
        expected = studio_coordinates(expected_axis)
        angle = math.degrees(math.acos(max(-1.0, min(1.0, dot(expected, actual)))))
        record = comparison_record(0, angle, ANGLE_TOLERANCE)
        outcome[label] = {
            "expectedWorld": expected, "measuredWorld": actual, "angleDegrees": record["measured"],
            "toleranceDegrees": ANGLE_TOLERANCE, "status": record["status"],
        }
        if record["status"] == "ISSUE":
            findings.append({
                "severity": "issue", "code": f"{code}_MISMATCH",
                "message": f"The imported {label} direction differs from Blender.",
                "angleDegrees": record["measured"], "toleranceDegrees": ANGLE_TOLERANCE,
            })
    return outcome


def compare_components(expected, measured, findings, *, kind):
    records = {}
    for axis, source_value, target_value in zip(AXES, expected, measured):
        tolerance = POSITION_TOLERANCE
        if kind == "size":
            tolerance = max(tolerance, source_value * SIZE_RELATIVE_TOLERANCE)
        record = comparison_record(source_value, target_value, tolerance)
        records[axis] = record
        if record["status"] == "ISSUE":
            findings.append({
                "severity": "issue", "code": f"{kind.upper()}_MISMATCH", "axis": axis,
                "message": f"The imported {kind} differs along {axis}.",
                **{key: value for key, value in record.items() if key != "status"},
            })
    return {"status": "ISSUE" if any(record["status"] == "ISSUE" for record in records.values()) else "PASS",
            "units": "studs", "axes": records}


def restore_dimensions(obj):
    axes = signed_axes(local_axis(obj.get("frontAxis")), local_axis(obj.get("upAxis")))
    size, pivot = vector(obj.get("size")), vector(obj.get("pivotLocal"))
    if axes is None or size is None or pivot is None:
        return None
    return {
        "size": [abs(dot(size, axis)) for axis in axes],
        "pivot": [dot(pivot, axis) for axis in axes],
    }


def compare_glb_restore(report, *, expected_front):
    if report["status"] != "MEASURED":
        return report
    source, restored = report["source"], report["restored"]
    source_dimensions = restore_dimensions(source)
    restored_dimensions = restore_dimensions(restored)
    findings = []
    if source_dimensions is None or restored_dimensions is None:
        geometry = {"size": {"status": "REVIEW"}, "pivot": {"status": "REVIEW"}}
        findings.append({
            "severity": "review", "code": "GEOMETRY_AXES_UNVERIFIED",
            "message": "Verify the local front of both meshes to compare their size and pivot on matching axes.",
        })
    else:
        geometry = {
            kind: compare_components(source_dimensions[kind], restored_dimensions[kind], findings, kind=kind)
            for kind in ("size", "pivot")
        }

    expected = local_axis(expected_front)
    actual = direction(restored.get("frontWorld"))
    if expected is None or actual is None:
        front = {"status": "REVIEW", "expectedAxis": expected_front}
        findings.append({
            "severity": "review", "code": "FRONT_UNVERIFIED",
            "message": "Confirm the intended world front from the restore preview and the restored mesh's local front.",
        })
    else:
        angle = math.degrees(math.acos(max(-1.0, min(1.0, dot(expected, actual)))))
        record = comparison_record(0, angle, ANGLE_TOLERANCE)
        front = {
            "status": record["status"], "expectedAxis": expected_front, "measuredWorld": actual,
            "angleDegrees": record["measured"], "toleranceDegrees": ANGLE_TOLERANCE,
        }
        if record["status"] == "ISSUE":
            findings.append({
                "severity": "issue", "code": "FRONT_MISMATCH",
                "message": "The restored mesh faces a different direction from the restore preview.",
                "angleDegrees": record["measured"], "toleranceDegrees": ANGLE_TOLERANCE,
            })

    status = "ISSUE" if any(item["severity"] == "issue" for item in findings) else "REVIEW" if findings else "PASS"
    return {
        "status": status, "source": source, "restored": restored, **geometry, "front": front, "findings": findings,
        "visualReview": {"status": "REVIEW", "message": "Check the paint and visible studs in the Studio viewport."},
    }


def compare_geometry(source, target, scale, findings):
    axes = source.get("worldAxes")
    source_up = direction(axes.get("Z")) if isinstance(axes, dict) else None
    source_axes = exact_blender_axes(direction(source.get("frontWorld")), source_up)
    target_axes = signed_axes(local_axis(target.get("frontAxis")), local_axis(target.get("upAxis")))
    minimum = vector(source.get("worldMinimum"))
    maximum = vector(source.get("worldMaximum"))
    size = vector(target.get("size"))
    exact_bounds = (
        source.get("boundsKind") == "VERTICES" and minimum is not None and maximum is not None
        and all(lo <= hi for lo, hi in zip(minimum, maximum))
    )
    dimensions = {"status": "REVIEW"}
    pivot = {"status": "REVIEW"}
    if not exact_bounds or source_axes is None or target_axes is None:
        findings.append({
            "severity": "review", "code": "GEOMETRY_FRAME_UNVERIFIED",
            "message": "Exact size and pivot comparison needs Blender vertex bounds, upright axis-aligned "
                       "Blender front and up, and declared perpendicular Studio front and up axes.",
        })
        return dimensions, pivot

    source_size = tuple((hi - lo) * scale for lo, hi in zip(minimum, maximum))
    if all(math.isfinite(value) for value in source_size):
        dimensions = compare_components(
            [dot(tuple(abs(component) for component in axis), source_size) for axis in source_axes],
            [dot(tuple(abs(component) for component in axis), size) for axis in target_axes],
            findings, kind="size",
        )
    else:
        findings.append({"severity": "review", "code": "SIZE_UNVERIFIED",
                         "message": "The scaled Blender bounds cannot be represented as finite measurements."})

    source_origin = vector(source.get("origin"))
    target_offset = vector(target.get("pivotLocal"))
    if source_origin is not None and target_offset is not None:
        source_offset = tuple((origin - (lo / 2 + hi / 2)) * scale
                              for origin, lo, hi in zip(source_origin, minimum, maximum))
        expected = tuple(dot(axis, source_offset) for axis in source_axes)
        measured = tuple(dot(axis, target_offset) for axis in target_axes)
        if all(math.isfinite(a - b) for a, b in zip(expected, measured)):
            pivot = compare_components(expected, measured, findings, kind="pivot")
    if pivot["status"] == "REVIEW":
        findings.append({"severity": "review", "code": "PIVOT_UNVERIFIED",
                         "message": "The pivot offset from the mesh bounds could not be measured in both apps."})
    return dimensions, pivot


def comparable_channels(value):
    if not isinstance(value, list) or any(not isinstance(item, str) or item not in CHANNELS for item in value):
        return None
    return set(value)


def compare_material(source, target, findings):
    materials = source.get("materials")
    if not isinstance(materials, list):
        materials = [None]
    mapped = [comparable_channels(item.get("mapChannels")) if isinstance(item, dict) else None
              for item in materials]
    expected = set().union(*(channels for channels in mapped if channels is not None))
    material = target.get("material")
    actual = unknown = None
    if isinstance(material, dict):
        studio_maps = material.get("maps")
        unknown_maps = material.get("unknownChannels", [])
        actual = comparable_channels([] if studio_maps == {} else studio_maps)
        unknown = comparable_channels([] if unknown_maps == {} else unknown_maps)
    complete = (actual is not None and unknown == set() and len(materials) <= 1
                and all(channels is not None and item.get("mapChannelsComplete", True) is True
                        for item, channels in zip(materials, mapped)))
    report = {"status": "PASS" if complete else "REVIEW", "expectedChannels": sorted(expected)}
    if not complete:
        findings.append({
            "severity": "review", "code": "MATERIAL_CHANNELS_UNVERIFIED",
            "message": "Compare visible materials where the texture channels could not be paired reliably.",
        })
    if actual is None:
        return report
    report.update(measuredChannels=sorted(actual), studioSource=material.get("source"))
    absent = expected - actual
    # A merged material and an inaccessible Studio slot cannot prove a texture was lost.
    missing = absent - unknown if len(materials) == 1 and unknown is not None else set()
    if missing:
        report["status"] = "ISSUE"
        findings.append({
            "severity": "issue", "code": "MATERIAL_MAP_MISSING", "channels": sorted(missing),
            "message": (
                "Studio has no assigned normal map. Relief from the Blender normal map is missing."
                if missing == {"normal"}
                else "Studio has no assigned map for these verified Blender texture channels."
            ),
        })
    if absent - missing:
        findings.append({
            "severity": "review", "code": "MATERIAL_MAP_UNVERIFIED", "channels": sorted(absent - missing),
            "message": "Check whether these Blender texture channels were combined or hidden in Studio.",
        })
    extra = actual - expected
    if complete and extra:
        if report["status"] == "PASS":
            report["status"] = "REVIEW"
        findings.append({
            "severity": "review", "code": "MATERIAL_MAP_EXTRA", "channels": sorted(extra),
            "message": "Studio has additional assigned maps. Verify whether these were intended.",
        })
    return report


def compare(blender_report, studio_report, *, studs_per_unit):
    """Compare current measurements without treating world placement as a pivot error."""
    def unavailable(status, reason):
        return {"status": status, "reason": reason, "findings": []}

    scale = finite_number(studs_per_unit)
    if scale is None or scale <= 0:
        return unavailable("INVALID", "Use a finite positive number of studs per Blender unit.")
    if not isinstance(blender_report, dict) or not isinstance(studio_report, dict):
        return unavailable("ERROR", "An application returned an unreadable measurement.")
    for app, report, accepted in (
        ("Blender", blender_report, ("PASS", "ISSUE", "REVIEW")),
        ("Studio", studio_report, ("MEASURED",)),
    ):
        status = report.get("status")
        if status not in accepted:
            failure = "INVALID" if status in ("INVALID", "BLOCKED") else "ERROR"
            return unavailable(failure, f"{app}: {report.get('reason') or 'measurement was unavailable.'}")

    objects = blender_report.get("objects")
    if (not isinstance(objects, list) or len(objects) != 1 or not isinstance(objects[0], dict)
            or blender_report.get("ignoredNonMeshes", 0) != 0):
        return unavailable("INVALID", "Select exactly one mesh and no other objects in Blender.")
    source = objects[0]
    triangles = source.get("triangles")
    if triangles is not None and (type(triangles) is not int or triangles < 1):
        return unavailable("INVALID", "The selected Blender mesh needs evaluated faces.")
    target = studio_report.get("object")
    size = vector(target.get("size")) if isinstance(target, dict) else None
    if size is None or any(length <= 0 for length in size):
        return unavailable("ERROR", "Studio did not return valid MeshPart dimensions.")

    findings = []
    if triangles is None:
        findings.append({"severity": "review", "code": "SOURCE_FACES_UNVERIFIED",
                         "message": "Blender did not return an exact triangle count."})
    source_status = blender_report["status"]
    if source_status != "PASS":
        findings.append({
            "severity": source_status.lower(), "code": "SOURCE_BLENDER_CHECK",
            "message": "The separate Blender source inspection reported findings.",
            "issueCount": blender_report.get("issueCount"), "reviewCount": blender_report.get("reviewCount"),
            "details": [{"code": item.get("code"), "severity": item.get("severity"), "message": item.get("message")}
                        for item in (blender_report.get("findings") or [])[:12] if isinstance(item, dict)]
            if isinstance(blender_report.get("findings"), list) else [],
        })

    dimensions, pivot = compare_geometry(source, target, scale, findings)
    orientation = compare_orientation(source, target, findings)
    material = compare_material(source, target, findings)
    severities = {item["severity"] for item in findings}
    return {
        "status": "ISSUE" if "issue" in severities else "REVIEW" if findings else "PASS",
        "studsPerBlenderUnit": scale,
        "source": {"name": source.get("name"), "fileName": blender_report.get("fileName"),
                   "frontAxis": source.get("frontAxis")},
        "target": {"name": target.get("name"), "path": target.get("path"), "pivotTarget": target.get("pivotTarget"),
                   "studio": studio_report.get("studio"), "studioId": studio_report.get("studioId"),
                   "frontAxis": target.get("frontAxis"), "upAxis": target.get("upAxis")},
        "checks": {"dimensions": dimensions, "orientation": orientation, "pivot": pivot, "material": material},
        "findings": findings,
        "manualChecks": ["Verify visible colors, UV placement, texture appearance, and stud coverage in Studio."],
    }
