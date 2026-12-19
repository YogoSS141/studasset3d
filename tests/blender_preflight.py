"""Run GLB preflight integration tests with Blender in background mode."""

from pathlib import Path
import sys
import unittest

import bpy


SKILL = Path(__file__).resolve().parents[1] / "skills" / "studasset3d"
sys.dont_write_bytecode = True
sys.path.insert(0, str(SKILL / "scripts" / "blender_addon"))

from studasset3d_blender.inspect_asset import inspect_selection


def select_fixture(filename, object_name):
    bpy.ops.wm.open_mainfile(filepath=str(SKILL / "assets" / filename), load_ui=False)
    view_layer = bpy.context.view_layer
    target = view_layer.objects[object_name]
    for obj in view_layer.objects:
        obj.select_set(obj == target)
    view_layer.objects.active = target
    return target


class BlenderPreflightTests(unittest.TestCase):
    def preflight(self, target, triangle_limit):
        report = inspect_selection(
            bpy.context, glb_budget={"max_triangles_per_mesh": triangle_limit}
        )
        self.assertEqual([obj["name"] for obj in report["objects"]], [target.name], report)
        return report, report["objects"][0]

    def test_painted_crate_passes(self):
        crate = select_fixture("voxel-painted-crate.blend", "Painted Crate")

        report, obj = self.preflight(crate, triangle_limit=5000)

        self.assertEqual(report["glbPreflight"]["status"], "PASS", report["findings"])
        self.assertEqual(report["glbPreflight"]["paintUVStatus"], "PASS")
        self.assertTrue(obj["paintUV"]["complete"])
        self.assertEqual(obj["paintUV"]["findings"], [])

    def test_painted_crate_reports_both_overlapping_faces(self):
        crate = select_fixture("voxel-painted-crate.blend", "Painted Crate")
        mesh = crate.data
        paint = mesh.uv_layers["PaintUV"].uv
        source, destination = mesh.polygons[0], mesh.polygons[1]
        for source_loop, dest_loop in zip(source.loop_indices, destination.loop_indices, strict=True):
            paint[dest_loop].vector = paint[source_loop].vector
        mesh.update()

        report, obj = self.preflight(crate, triangle_limit=5000)

        self.assertEqual(report["glbPreflight"]["status"], "ISSUE")
        self.assertEqual(report["glbPreflight"]["paintUVStatus"], "ISSUE")
        findings = obj["paintUV"]["findings"]
        overlaps = [set(finding["faces"]) for finding in findings if finding["code"] == "PAINT_UV_OVERLAP"]
        self.assertIn({source.index, destination.index}, overlaps, findings)

    def test_watering_can_triangle_limit(self):
        watering_can = select_fixture("voxel-watering-can.blend", "SM_WateringCan")
        evaluated_mesh = watering_can.evaluated_get(bpy.context.evaluated_depsgraph_get()).data
        evaluated_mesh.calc_loop_triangles()
        triangle_count = len(evaluated_mesh.loop_triangles)
        self.assertGreater(triangle_count, 1)

        for limit, status in ((triangle_count, "PASS"), (triangle_count - 1, "ISSUE")):
            with self.subTest(limit=limit):
                report, obj = self.preflight(watering_can, triangle_limit=limit)
                self.assertEqual(report["glbPreflight"]["status"], status, report["findings"])
                self.assertEqual(
                    obj["glbBudget"]["triangles"],
                    {"measured": triangle_count, "complete": True, "limit": limit, "status": status},
                )
                codes = {finding["code"] for finding in report["findings"]}
                self.assertEqual("GLB_TRIANGLES_PER_MESH_OVER_LIMIT" in codes, status == "ISSUE")


if __name__ == "__main__":
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(BlenderPreflightTests)
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    if not result.wasSuccessful():
        raise RuntimeError("Blender GLB preflight tests failed.")
