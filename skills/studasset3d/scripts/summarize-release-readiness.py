"""Summarize Studio checks, Blender imports, GLB restorations, and avatar traversal evidence."""

from collections import Counter
from pathlib import Path
import runpy


STATUS_ORDER = ("NEEDS_FIX", "NEEDS_REVIEW", "NEEDS_VISUAL_REVIEW", "READY")
VISUAL_STUDIO_FINDINGS = {
    "GEOMETRY_UNVERIFIED", "NATIVE_STUDS", "STUD_SHAPE_UNVERIFIED", "TEXTURE_UNVERIFIED",
}
VISUAL_IMPORT_FINDINGS = {"MATERIAL_CHANNELS_UNVERIFIED", "MATERIAL_MAP_UNVERIFIED", "MATERIAL_MAP_EXTRA"}


def visual_checks(asset):
    if asset.get("route") in {"path", "graded_path"}:
        return ["Inspect the assembled seams and visible walkway finish in the Studio viewport."]
    kind = asset.get("kind")
    if kind == "animal":
        checks = ["Inspect visible studs on the intended exposed upper faces in Studio."]
    elif kind in {"inanimate", "plant"}:
        checks = ["Inspect the visible stud pattern on all six sides in Studio, including the underside."]
    else:
        checks = ["Confirm the intended stud coverage and inspect those surfaces in Studio."]
    if asset.get("route") == "wall_kit":
        checks.append("Inspect visible colors and the stud alignment across the wall seams in Studio.")
    if "importCheck" in asset or "restoreCheck" in asset:
        checks.append("Inspect visible materials, colors, and UV placement on the imported mesh in Studio.")
    return checks


def summarize(scan, *, visual_reviewed=()):
    if "assets" not in scan:
        return scan

    paths = Counter(asset["path"] for asset in scan["assets"])
    confirmed = set(visual_reviewed)
    unresolved = sorted(path for path in confirmed if paths[path] != 1)
    if unresolved:
        return {
            "status": "INVALID", "reason": "Visual reviews must name unique models in the selected folder.",
            "unresolvedPaths": unresolved,
        }

    comparisons = runpy.run_path(str(Path(__file__).with_name("compare-import-measurements.py")))
    compare, compare_restore = comparisons["compare"], comparisons["compare_glb_restore"]
    totals = dict.fromkeys(STATUS_ORDER, 0)
    for asset in scan["assets"]:
        pair = asset.pop("importPair", None)
        import_status = None
        import_needs_review = False
        if pair:
            if "reason" in pair:
                comparison = {"status": "INVALID", "reason": pair["reason"]}
            else:
                target = {**pair["target"], "studio": scan["studio"], "studioId": scan["studioId"]}
                comparison = compare(pair["source"], target, studs_per_unit=pair["studsPerUnit"])
                comparison["sourceMeasuredAt"] = pair["capturedAt"]
                comparison["pivotScope"] = pair["pivotScope"]
            asset["importCheck"] = comparison
            import_status = comparison["status"]
            import_needs_review = import_status in {"INVALID", "ERROR"} or (
                import_status == "REVIEW" and any(
                    finding["code"] not in VISUAL_IMPORT_FINDINGS for finding in comparison["findings"]
                )
            )

        review_codes = set(asset.pop("reviewCodes", {}))
        coverage_complete = asset.pop("reviewCoverageComplete", False)
        blocking_review_codes = sorted(review_codes - VISUAL_STUDIO_FINDINGS)
        studio_needs_review = asset["status"] in {"INVALID", "ERROR"} or (
            asset["status"] == "REVIEW" and (
                not coverage_complete or not review_codes or bool(blocking_review_codes)
            )
        )
        if studio_needs_review and blocking_review_codes:
            asset["blockingReviewCodes"] = blocking_review_codes
        traversal_status = None
        route = asset.get("route")
        if route in {"graded_path", "wall_kit"}:
            target = "wall kit" if route == "wall_kit" else "walkway"
            traversal = asset.setdefault("traversalCheck", {
                "status": "NOT_RUN", "reason": f"Run an avatar traversal test for this {target}.",
            })
            traversal_status = traversal["status"]

        restore = asset.get("restoreCheck")
        restore_status = None
        wall_restore_status = asset.get("wallRestoreCheck", {}).get("status")
        visual_statuses = []
        if wall_visual := asset.get("wallVisualReview"):
            if any(key in wall_visual for key in ("recordedAt", "stale", "unverified")):
                visual_statuses.append(wall_visual["status"])
        if import_visual := asset.get("importVisualReview"):
            visual_statuses.append(import_visual["status"])
        if restore:
            comparison = compare_restore(restore, expected_front=restore.get("expectedFront"))
            if "visualReview" in restore:
                comparison["visualReview"] = restore["visualReview"]
            asset["restoreCheck"] = comparison
            restore_status = comparison["status"]
            visual_statuses.append(restore.get("visualReview", {}).get("status", "PENDING"))

        asset["visualChecks"] = visual_checks(asset)
        asset["visualReviewed"] = (
            all(status == "PASS" for status in visual_statuses) if visual_statuses else asset["path"] in confirmed
        )
        if "ISSUE" in (asset["status"], import_status, traversal_status, restore_status) or "FAIL" in visual_statuses:
            readiness = "NEEDS_FIX"
        elif (studio_needs_review or import_needs_review or traversal_status not in {None, "PASS"}
              or restore_status not in {None, "PASS"} or wall_restore_status not in {None, "VERIFIED"}):
            readiness = "NEEDS_REVIEW"
        elif not asset["visualReviewed"]:
            readiness = "NEEDS_VISUAL_REVIEW"
        else:
            readiness = "READY"
        asset["readiness"] = readiness
        totals[readiness] += 1

    scan["studioTotals"] = scan["totals"]
    scan["totals"] = totals
    scan["status"] = next(status for status, count in totals.items() if count)
    return scan
