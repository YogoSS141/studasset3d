"""Exercise the offline half of the Slate wall restore and release checks."""

import asyncio
from copy import deepcopy
from hashlib import file_digest
import json
from pathlib import Path
import runpy
import tempfile
import unittest
from unittest.mock import patch


SKILL = Path(__file__).resolve().parents[1] / "skills" / "studasset3d"
INSPECTOR = runpy.run_path(str(SKILL / "scripts" / "inspect-studio-mcp.py"))
IMPORT_HISTORY = INSPECTOR["glb_import_history"]
PAINTED_CRATE = SKILL / "assets" / "voxel-painted-crate.glb"
ALTERED_CRATE = SKILL / "assets" / "voxel-painted-crate-flipped-uv.glb"
HISTORY_ID = "85d36f58-3f3a-4348-9aac-c032a05a07b7"
CONTENT_REVISION = "a" * 64
RECORDED_AT = 1
STRAIGHT, CORNER, DOORWAY = "Slate Straight", "Slate Corner", "Slate Doorway"
RESTORED_PATH = "Workspace.Recovery.Slate Wall Kit"
STUDIO = {"name": "Test fixture", "id": "test-fixture", "placeId": 1, "persistedToCloud": True}


def fingerprint(file):
    with file.open("rb") as stream:
        return file_digest(stream, "sha256").hexdigest()


def module(center, size):
    return {"center": center, "size": size, "front": [0, 0, -1], "up": [0, 1, 0]}


def seam(left, right):
    return {"left": left, "right": right, "gapStuds": 0, "status": "PASS"}


def original_layout():
    return {
        "model": "Workspace.Original.Slate Wall Kit",
        "modules": {
            STRAIGHT: module([-3, 0, -6], [8, 8, 2]),
            CORNER: module([4, 0, -4], [6, 8, 6]),
            DOORWAY: module([6, 0, 3], [2, 8, 8]),
        },
        "wallCheck": {
            "status": "PASS",
            "toleranceStuds": 0.05,
            "seams": [seam(STRAIGHT, CORNER), seam(CORNER, DOORWAY)],
        },
    }


async def unexpected_studio_call(*args, **kwargs):
    raise AssertionError("Offline release fixtures must not call Studio.")


class WallRestoreTests(unittest.TestCase):
    def setUp(self):
        self.temp = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(
            patch.dict(IMPORT_HISTORY["store"].__globals__, history_root=lambda: self.temp / "history")
        )
        self.original = original_layout()
        self.current = deepcopy(self.original)
        self.current["model"] = RESTORED_PATH
        self.current["glbImport"] = {
            "status": "LOOKUP",
            "historyId": HISTORY_ID,
            "meshMatches": True,
            "revision": CONTENT_REVISION,
        }
        self.sha256 = fingerprint(PAINTED_CRATE)
        self.save_import_record(self.sha256)

    def save_import_record(self, sha256):
        entry = {"id": HISTORY_ID, "sha256": sha256, "revision": CONTENT_REVISION, "recordedAt": RECORDED_AT}
        self.assertTrue(IMPORT_HISTORY["store"](IMPORT_HISTORY["place_key"](STUDIO), entry))

    def release_asset(self, *, content_changes=None):
        changes = [] if content_changes is None else content_changes
        current_status = self.current["wallCheck"]["status"]
        scan = {
            "studio": STUDIO["name"],
            "studioId": STUDIO["id"],
            "totals": {current_status: 1},
            "assets": [
                {
                    "path": RESTORED_PATH,
                    "route": "wall_kit",
                    "status": current_status,
                    "kind": "inanimate",
                    "traversalCheck": {"status": "PASS"},
                    "wallRestoreSnapshot": {
                        "status": "MEASURED",
                        "original": self.original,
                        "current": self.current,
                        "sha256": self.sha256,
                        "sourceKind": "IMPORT_RECORD",
                        "recordedAt": RECORDED_AT,
                        "contentChanges": changes,
                    },
                }
            ],
        }
        result = asyncio.run(
            INSPECTOR["release_summary"](scan, STUDIO, unexpected_studio_call, visual_reviewed=[RESTORED_PATH])
        )
        return result["assets"][0]

    def test_matching_saved_evidence_is_verified(self):
        asset = self.release_asset()
        check = asset["wallRestoreCheck"]
        self.assertEqual(asset["readiness"], "READY")
        self.assertEqual(check["status"], "VERIFIED")
        self.assertEqual(check["recordedAt"], RECORDED_AT)
        self.assertEqual(check["modules"], [])
        self.assertEqual(check["affectedSeams"], [])

    def test_shifted_door_reports_the_module_and_seam(self):
        self.current["modules"][DOORWAY]["center"][2] += 0.25
        self.current["wallCheck"]["seams"][1].update(status="ISSUE", gapStuds=0.25)
        self.current["wallCheck"]["status"] = "ISSUE"

        asset = self.release_asset()
        check = asset["wallRestoreCheck"]
        self.assertEqual(asset["readiness"], "NEEDS_FIX")
        self.assertEqual(check["status"], "STALE")
        changed, = check["modules"]
        self.assertEqual(changed["module"], DOORWAY)
        self.assertEqual(changed["findings"], ["POSITION_CHANGED"])
        self.assertEqual(changed["relativeOffsetStuds"], [0, 0, 0.25])
        affected, = check["affectedSeams"]
        self.assertEqual((affected["left"], affected["right"], affected["gapStuds"]), (CORNER, DOORWAY, 0.25))

    def test_changed_texture_reports_only_the_affected_module(self):
        # Studio sends this finding when its module content fingerprint changes.
        changes = [{"module": DOORWAY, "code": "CONTENT_CHANGED"}]
        asset = self.release_asset(content_changes=changes)
        check = asset["wallRestoreCheck"]
        self.assertEqual(asset["readiness"], "NEEDS_REVIEW")
        self.assertEqual(check["status"], "STALE")
        self.assertEqual(check["contentChanges"], changes)
        self.assertEqual(check["modules"], [])
        self.assertEqual(check["affectedSeams"], [])

    def test_changed_recorded_glb_invalidates_saved_verification(self):
        altered_sha256 = fingerprint(ALTERED_CRATE)
        self.assertNotEqual(self.sha256, altered_sha256)
        self.save_import_record(altered_sha256)

        asset = self.release_asset()
        check = asset["wallRestoreCheck"]
        self.assertEqual(asset["readiness"], "NEEDS_REVIEW")
        self.assertEqual(check["status"], "STALE")
        self.assertIn("GLB import record changed", check["reason"])
        self.assertEqual(check["modules"], [])

    def test_changed_candidate_glb_is_rejected_before_connecting_to_studio(self):
        baseline = self.temp / "baseline.json"
        baseline.write_text(
            json.dumps(
                {"format": "StudAsset3D.WallRestore", "version": 1, "source": self.original, "sha256": self.sha256}
            ),
            encoding="utf-8",
        )
        args = INSPECTOR["build_parser"]().parse_args(
            ["--verify-wall-kit-restore", str(ALTERED_CRATE), "--wall-restore-baseline", str(baseline)]
        )
        with patch.dict(
            INSPECTOR["inspect"].__globals__,
            studio_mcp_executable=lambda: self.fail("GLB mismatch must be reported before connecting to Studio."),
        ):
            report = asyncio.run(INSPECTOR["inspect"](args))
        self.assertEqual(report["status"], "ISSUE")
        self.assertEqual(report["glb"]["status"], "MISMATCH")
        self.assertEqual(report["glb"]["expectedSha256"], self.sha256)
        self.assertEqual(report["glb"]["sha256"], fingerprint(ALTERED_CRATE))


if __name__ == "__main__":
    unittest.main()
