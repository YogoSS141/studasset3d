"""Build a paste-ready Studio check from the open Blender asset."""

import argparse
import json
import math
from pathlib import Path
import sys

import bpy


def parse_args():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", required=True, help="Unique Model name in Roblox Workspace")
    parser.add_argument("--armature", help="Blender armature name if the scene contains several")
    parser.add_argument("--clip", action="append", default=[], metavar="STUDIO=BLENDER")
    parser.add_argument("--studs-per-unit", type=float, default=1.0)
    parser.add_argument(
        "--forward", choices=("-Z", "+Z", "-X", "+X"), default="-Z",
        help="Expected world-facing direction of the Studio model pivot",
    )
    parser.add_argument("--output", required=True, type=Path)
    if "--" not in sys.argv:
        parser.error("pass script arguments after Blender's -- separator")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    if not args.model.strip() or not math.isfinite(args.studs_per_unit) or args.studs_per_unit <= 0:
        parser.error("provide a nonempty model name and a positive finite scale")
    if args.output.suffix.lower() != ".luau":
        parser.error("--output must name a .luau file")
    return args


def srgb_byte(linear):
    linear = min(1.0, max(0.0, linear))
    srgb = 12.92 * linear if linear <= 0.0031308 else 1.055 * linear ** (1 / 2.4) - 0.055
    return round(srgb * 255)


def flat_color(material):
    if material is None or not material.node_tree:
        raise ValueError("Every used material must have an unlinked Principled Base Color")
    shaders = [node for node in material.node_tree.nodes if node.type == "BSDF_PRINCIPLED"]
    if len(shaders) != 1 or shaders[0].inputs["Base Color"].is_linked:
        raise ValueError(f"{material.name}: expected one Principled shader with a flat Base Color")
    return "".join(f"{srgb_byte(v):02x}" for v in shaders[0].inputs["Base Color"].default_value[:3])


def mesh_baselines(scene, armature, scale):
    armature.data.pose_position = "REST"
    bpy.context.view_layer.update()
    depsgraph = bpy.context.evaluated_depsgraph_get()
    pivot = armature.matrix_world.translation
    records = []

    for obj in sorted(armature.children_recursive, key=lambda item: item.name):
        if obj.type != "MESH" or scene.objects.get(obj.name) is not obj:
            continue
        evaluated = obj.evaluated_get(depsgraph)
        mesh = evaluated.data
        if not mesh.vertices or not mesh.polygons:
            raise ValueError(f"{obj.name}: mesh contains no faces")
        low = [math.inf, math.inf, math.inf]
        high = [-math.inf, -math.inf, -math.inf]
        for vertex in mesh.vertices:
            x, y, z = evaluated.matrix_world @ vertex.co - pivot
            for axis, value in enumerate((x * scale, z * scale, y * scale)):
                low[axis] = min(low[axis], value)
                high[axis] = max(high[axis], value)
        used_slots = {polygon.material_index for polygon in mesh.polygons}
        materials = [mesh.materials[i] if i < len(mesh.materials) else None for i in used_slots]
        records.append({
            "name": obj.name,
            "min": [round(value, 6) for value in low],
            "max": [round(value, 6) for value in high],
            "colors": sorted({flat_color(material) for material in materials}),
        })

    if not records:
        raise ValueError(f"{armature.name}: no child meshes found")
    return records


def pose_at(scene, armature, frame):
    integer = math.floor(frame)
    scene.frame_set(integer, subframe=frame - integer)
    return [bone.matrix.copy() for bone in armature.pose.bones]


def max_delta(first, second):
    return max(
        abs(a[row][column] - b[row][column])
        for a, b in zip(first, second, strict=True)
        for row in range(4)
        for column in range(4)
    )


def clip_baselines(scene, armature, mappings):
    if not mappings:
        return []

    armature.data.pose_position = "POSE"
    data = armature.animation_data_create()
    original_slot = data.action_slot.identifier if data.action_slot else None
    data.use_nla = False
    clips = []
    used_names = set()
    fps = scene.render.fps / scene.render.fps_base

    for mapping in mappings:
        name, separator, action_name = mapping.partition("=")
        if not separator or not name.strip() or name in used_names:
            raise ValueError(f"Expected a unique STUDIO=BLENDER clip mapping, got {mapping!r}")
        action = bpy.data.actions.get(action_name)
        if action is None or not action.use_cyclic:
            raise ValueError(f"{action_name}: expected an existing cyclic Action")
        slots = [slot for slot in action.slots if slot.target_id_type == "OBJECT"]
        matching = [slot for slot in slots if slot.identifier == original_slot]
        if len(slots) != 1 and len(matching) != 1:
            raise ValueError(f"{action_name}: no unambiguous slot for {armature.name}")
        data.action = action
        data.action_slot = matching[0] if matching else slots[0]
        start, end = action.frame_range
        if end <= start:
            raise ValueError(f"{action_name}: clip has no duration")
        first = pose_at(scene, armature, start)
        if max_delta(first, pose_at(scene, armature, end)) > 0.001:
            raise ValueError(f"{action_name}: first and last evaluated poses differ")
        samples = (start + (end - start) * index / 16 for index in range(1, 16))
        if not any(max_delta(first, pose_at(scene, armature, frame)) > 0.0001 for frame in samples):
            raise ValueError(f"{action_name}: no bone motion found at the sampled frames")
        clips.append({"name": name, "seconds": round((end - start) / fps, 6)})
        used_names.add(name)
    return clips


def main():
    args = parse_args()
    scene = bpy.context.scene
    candidates = [
        obj for obj in scene.objects
        if obj.type == "ARMATURE" and (args.armature is None or obj.name == args.armature)
    ]
    if len(candidates) != 1:
        raise ValueError("Choose exactly one source rig with --armature")
    [armature] = candidates
    baseline = {
        "model": args.model,
        "forward": args.forward,
        "meshes": mesh_baselines(scene, armature, args.studs_per_unit),
        "bones": [
            {"name": bone.name, "parent": bone.parent.name if bone.parent else ""}
            for bone in armature.data.bones
        ],
        "clips": clip_baselines(scene, armature, args.clip),
    }
    runner = Path(__file__).with_name("check-studio-import.luau").read_text(encoding="utf-8")
    payload = json.dumps(baseline, ensure_ascii=False, separators=(",", ":"))
    delimiter = "="
    while f"]{delimiter}]" in payload:
        delimiter += "="
    script = f"local baselineJson = [{delimiter}[{payload}]{delimiter}]\n\n{runner}"
    args.output.write_text(script, encoding="utf-8")
    print(f"Wrote {args.output} for {args.model} ({len(baseline['meshes'])} meshes, {len(baseline['clips'])} clips)")


if __name__ == "__main__":
    main()

