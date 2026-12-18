"""Read-only measurements for mesh objects selected in Blender Object Mode."""

import ctypes
import math
import os
from pathlib import Path
import re
import stat

import bpy
from mathutils import Vector

from .paint_uv import PADDING_PIXELS, TRIANGLE_LIMIT, compare_faces


MAX_OBJECTS = 16
MAX_MATERIALS = 32
MAX_REPORT_MATERIALS = 64
MAX_IMAGE_DETAILS = 6
MAX_NODES = 256
MAX_FINDINGS = 100
VERTEX_BUDGET = 250_000
FACE_BUDGET = 250_000
FRONT_AXIS_PROPERTY = "StudAsset3DFrontAxis"


def values(vector):
    """JSON-safe coordinates in Blender units."""
    return [round(float(value), 6) if math.isfinite(value) else None for value in vector]


def image_name(image):
    return image.name.replace("\\", "/").rsplit("/", 1)[-1]


def square_atlas(image):
    """Recognize the shipped atlas by name, including suffixed Blender duplicates."""
    candidates = [image_name(image), image.filepath.replace("\\", "/").rsplit("/", 1)[-1]]
    return any(re.fullmatch(r"stud-normal-atlas(?:\.png)?(?:\.\d{3,})?", name.casefold())
               for name in candidates)


def file_exists(filepath, owner_library=None):
    # Blender-relative paths may come from a linked library rather than this scene.
    if not filepath:
        return False
    path = Path(bpy.path.abspath(filepath, library=owner_library))
    if not path.is_absolute() or str(path).startswith(("\\\\", "//")):
        return None
    if os.name == "nt" and ctypes.windll.kernel32.GetDriveTypeW(path.anchor) == 4:
        return None
    try:
        return stat.S_ISREG(path.stat().st_mode)
    except (FileNotFoundError, NotADirectoryError):
        return False
    except (OSError, ValueError):
        return None


def image_state(image):
    count = len(image.packed_files)
    if image.source == "TILED":
        return "PACKED" if count and count == len(image.tiles) else "EXTERNAL_OR_PARTIAL"
    if image.source in {"SEQUENCE", "MOVIE", "VIEWER"}:
        return "EXTERNAL_OR_PARTIAL"
    if count or image.packed_file:
        return "PACKED"
    if image.source == "GENERATED":
        return "GENERATED"
    exists = file_exists(image.filepath, image.library)
    if exists is False:
        return "MISSING"
    return "UNPACKED" if exists else "EXTERNAL_OR_PARTIAL"


def image_dimensions(image, state):
    if (image.source in {"FILE", "GENERATED"}
            and state in {"PACKED", "PACKED_IN_LIBRARY", "UNPACKED", "GENERATED"}):
        width, height = image.size
        if width > 0 and height > 0:
            return [width, height]
    return None


def linked_library_state(library, checked_libraries):
    """Every linked .blend needed by this datablock must travel with the asset."""
    if library is None:
        return None
    if library in checked_libraries:
        return checked_libraries[library]
    original = library
    status = "PACKED"
    seen = set()
    while library is not None and library not in seen:
        seen.add(library)
        if not library.packed_file:
            exists = file_exists(library.filepath, library.parent)
            if library.is_missing or exists is False:
                status = "MISSING"
                break
            if exists:
                status = "EXTERNAL"
            elif status == "PACKED":
                status = "UNKNOWN"
        library = library.parent
    if library in seen and status == "PACKED":
        status = "UNKNOWN"
    checked_libraries[original] = status
    return status


def report_library(status, item_type, report, material=None, image=None):
    if status == "MISSING":
        report("issue", f"{item_type}_LIBRARY_MISSING",
               "The linked .blend library is missing.", material, image)
    elif status == "EXTERNAL":
        report("issue", f"{item_type}_LIBRARY_EXTERNAL",
               "The linked .blend library needs to travel with this file.", material, image)
    elif status == "UNKNOWN":
        report("review", f"{item_type}_LIBRARY_REVIEW",
               "Verify that the linked .blend library travels with this file.", material, image)


def input_links(socket):
    if socket is None:
        return []
    return [link for link in socket.links if link.is_valid and not link.is_muted]


def direct_output(socket):
    """Resolve reroutes while leaving any other processing open for review."""
    seen = set()
    while True:
        links = input_links(socket)
        if len(links) != 1:
            return None
        link = links[0]
        node = link.from_node
        if node in seen or node.mute:
            return None
        if node.type != "REROUTE":
            return link.from_socket
        seen.add(node)
        socket = node.inputs[0]


def surface_nodes(output):
    """Visit upstream material nodes for the active Surface output."""
    pending = [link.from_node for link in input_links(output.inputs.get("Surface"))] if output else []
    visited = set()
    while pending:
        node = pending.pop()
        if node in visited:
            continue
        visited.add(node)
        for socket in node.inputs:
            pending.extend(link.from_node for link in input_links(socket))
    return visited


def inspect_map_channels(output, material_report):
    surface = direct_output(output.inputs.get("Surface")) if output else None
    if surface is None or surface.node.type != "BSDF_PRINCIPLED":
        return

    channels = []
    complete = True
    for name, input_name in (("color", "Base Color"), ("normal", "Normal"),
                             ("roughness", "Roughness"), ("metalness", "Metallic")):
        material_input = surface.node.inputs.get(input_name)
        if not input_links(material_input):
            continue
        source = direct_output(material_input)
        if name == "normal" and source is not None and source.node.type == "NORMAL_MAP":
            strength = source.node.inputs.get("Strength")
            if source.node.space != "TANGENT" or input_links(strength):
                complete = False
                continue
            if strength.default_value <= 0:
                continue
            source = direct_output(source.node.inputs.get("Color"))
        elif name == "normal":
            source = None
        if source is not None and source.node.type == "TEX_IMAGE" and source.node.image is not None:
            channels.append(name)
        else:
            complete = False
    material_report["mapChannels"] = channels
    material_report["mapChannelsComplete"] = complete


def inspect_material(material, mesh, render_target, studded, report, inspected_images, checked_libraries,
                     *, texture_scan=None):
    material_report = {"name": material.name, "images": [], "studNormal": "NOT_IDENTIFIED",
                       "omittedImages": 0, "mapChannels": None}
    material_library = linked_library_state(material.library, checked_libraries)
    report_library(material_library, "MATERIAL", report, material)
    if material.node_tree is None:
        return material_report
    tree = material.node_tree
    if len(tree.nodes) > MAX_NODES or len(tree.links) > MAX_NODES * 4:
        if texture_scan is not None:
            texture_scan["complete"] = False
        report("review", "MATERIAL_GRAPH_REVIEW", "Material graph exceeds the inspection limit.", material)
        return material_report

    output = tree.get_output_node(render_target) or tree.get_output_node("ALL")
    inspect_map_channels(output, material_report)
    reachable = surface_nodes(output)
    requires_review = any(node.type in {"GROUP", "MIX_SHADER"} or node.mute for node in reachable)
    image_nodes = [node for node in reachable if node.type == "TEX_IMAGE"]
    referenced_images = {node.image for node in image_nodes if node.image}
    if texture_scan is not None and (requires_review or any(node.image is None for node in image_nodes)):
        texture_scan["complete"] = False
    if any(node.image is None for node in image_nodes):
        report("issue", "TEXTURE_NODE_EMPTY", "An image node connected to the surface has no image.", material)

    normal_inputs = [node.inputs.get("Normal") for node in reachable if node.type == "BSDF_PRINCIPLED"]
    normal_outputs = {direct_output(socket) for socket in normal_inputs if input_links(socket)}
    normal_maps = {socket.node for socket in normal_outputs if socket is not None and socket.node.type == "NORMAL_MAP"}
    requires_review |= len(normal_maps) != len(normal_outputs)
    normal_sources = []
    for normal in normal_maps:
        color_input = normal.inputs.get("Color")
        texture = direct_output(color_input)
        if texture is None and input_links(color_input):
            requires_review = True
        elif texture is not None:
            if texture.node.type != "TEX_IMAGE":
                requires_review = True
            elif texture.name == "Color" and texture.node.image:
                normal_sources.append((normal, texture.node))

    atlas_images = {node.image for node in tree.nodes if node.type == "TEX_IMAGE"
                    and node.image is not None and square_atlas(node.image)}
    images = sorted(referenced_images | (atlas_images if studded else set()),
                    key=lambda item: (not square_atlas(item), image_name(item)))
    material_report["omittedImages"] = max(0, len(images) - MAX_IMAGE_DETAILS)
    for index, image in enumerate(images):
        if image not in inspected_images:
            inspected_images[image] = image_state(image)
        state = inspected_images[image]
        image_library = linked_library_state(image.library, checked_libraries)
        report_library(image_library, "TEXTURE", report, material, image)
        if state == "PACKED" and image_library not in {None, "PACKED"}:
            state = "PACKED_IN_LIBRARY"
        dimensions = None
        if texture_scan is not None and image in referenced_images:
            dimensions = image_dimensions(image, state)
            if dimensions is None:
                texture_scan["complete"] = False
            elif texture_scan["largest"] is None or max(dimensions) > max(texture_scan["largest"]["pixels"]):
                texture_scan["largest"] = {"name": image_name(image), "pixels": dimensions}
        if index < MAX_IMAGE_DETAILS:
            image_detail = {
                "name": image_name(image), "storage": state, "squareStudAtlas": square_atlas(image),
            }
            if image_library:
                image_detail["libraryStorage"] = image_library
            if dimensions is not None:
                image_detail["pixels"] = dimensions
            material_report["images"].append(image_detail)
        if state == "MISSING":
            report("issue", "TEXTURE_MISSING", "The image is unpacked and its local file is missing.", material, image)
        elif state == "UNPACKED":
            report("issue", "TEXTURE_UNPACKED", "The image needs its external file when the .blend moves.", material, image)
        elif state in {"GENERATED", "EXTERNAL_OR_PARTIAL"}:
            report("review", "TEXTURE_SOURCE_REVIEW",
                   "Verify that this image source travels with the .blend.", material, image)

    if requires_review:
        report("review", "MATERIAL_GRAPH_REVIEW",
               "Inspect grouped, muted, or indirect shader links in Material Preview.", material)
    if not studded:
        return material_report

    active_atlases = {texture.image for _, texture in normal_sources if square_atlas(texture.image)}
    for image in sorted(atlas_images - active_atlases, key=lambda item: item.name):
        report("review" if requires_review else "issue", "STUD_NORMAL_DISCONNECTED",
               "The square stud atlas has no verified link through a Normal Map to the active surface.",
               material, image)
    if active_atlases:
        material_report["studNormal"] = "SQUARE_ATLAS"
    elif normal_sources:
        material_report["studNormal"] = "CUSTOM_IMAGE"

    for normal, texture in sorted(normal_sources, key=lambda pair: pair[0].name):
        image = texture.image
        if not square_atlas(image):
            continue
        if normal.space != "TANGENT":
            report("issue", "STUD_NORMAL_SPACE", "Set the square atlas normal map to Tangent Space.", material, image)
        if not image.colorspace_settings.is_data:
            report("issue", "STUD_COLOR_SPACE", "Use a Non-Color image setting for the stud normal atlas.", material, image)
        strength = normal.inputs.get("Strength")
        if strength is not None and not input_links(strength) and strength.default_value <= 0:
            report("issue", "STUD_NORMAL_DISABLED", "The normal map strength is zero.", material, image)

        vector_input = texture.inputs.get("Vector")
        vector_output = direct_output(vector_input)
        if normal.uv_map and mesh.uv_layers.get(normal.uv_map) is None:
            report("issue", "STUD_UV_MISSING", "The Normal Map names a UV map absent from the mesh.", material, image)
        if vector_output is not None and vector_output.node.type == "UVMAP":
            vector_node = vector_output.node
            has_uv = mesh.uv_layers.get(vector_node.uv_map) if vector_node.uv_map else mesh.uv_layers.active
            if not has_uv:
                report("issue", "STUD_UV_MISSING", "The texture's UV Map input is missing from the mesh.", material, image)
        elif vector_output is not None and vector_output.node.type == "TEX_COORD" and vector_output.name == "UV":
            if mesh.uv_layers.active is None:
                report("issue", "STUD_UV_MISSING", "The texture's UV input is missing from the mesh.", material, image)
        elif input_links(vector_input):
            report("review", "STUD_UV_REVIEW", "Verify the texture's linked coordinates and all studded faces.",
                   material, image)
        elif mesh.uv_layers.active is None:
            report("issue", "STUD_UV_MISSING", "The square stud atlas needs UV coordinates on this mesh.", material, image)
    return material_report


def check_glb_budget(limits, triangles, material_count, texture_scan, report):
    largest = texture_scan["largest"]
    texture_size = max(largest["pixels"]) if largest else 0 if texture_scan["complete"] else None
    metrics = (
        ("triangles", "max_triangles_per_mesh", triangles, triangles is not None, "Triangle count"),
        ("materials", "max_materials_per_mesh", material_count, material_count is not None, "Material count"),
        ("textureDimension", "max_texture_dimension", texture_size, texture_scan["complete"], "Texture dimension"),
    )
    checks = {}
    for name, key, measured, complete, label in metrics:
        limit = limits.get(key)
        if limit is not None and measured is not None and measured > limit:
            status = "ISSUE"
            subject = f'{label} of "{largest["name"]}"' if name == "textureDimension" else label
            report("issue", f"GLB_{key.removeprefix('max_').upper()}_OVER_LIMIT",
                   f"{subject} is {measured}, above the project limit of {limit}.")
        elif not complete:
            status = "REVIEW"
            report("review", f"GLB_{key.removeprefix('max_').upper()}_INCOMPLETE",
                   f"{label} could not be fully measured.")
        else:
            status = "NO_LIMIT" if limit is None else "PASS"
        checks[name] = {"measured": measured, "complete": complete, "limit": limit, "status": status}
    checks["largestTexture"] = largest
    return checks


def paint_source(material, mesh, layer, render_target, inspected_images):
    """Return the direct base-color image using this UV layer, or flag an uncertain shader."""
    tree = material.node_tree
    if tree is None:
        return None, True
    if len(tree.nodes) > MAX_NODES or len(tree.links) > MAX_NODES * 4:
        return None, False
    output = tree.get_output_node(render_target) or tree.get_output_node("ALL")
    surface = direct_output(output.inputs.get("Surface")) if output else None
    if surface is None or surface.node.type != "BSDF_PRINCIPLED":
        return None, output is None
    color = surface.node.inputs.get("Base Color")
    if not input_links(color):
        return None, True
    texture = direct_output(color)
    if (texture is None or texture.node.type != "TEX_IMAGE" or not texture.node.image
            or texture.node.projection != "FLAT"):
        return None, False
    vector = texture.node.inputs.get("Vector")
    uv = next((item for item in mesh.uv_layers if item.active_render), None)
    if input_links(vector):
        coordinate = direct_output(vector)
        if coordinate is None:
            return None, False
        if coordinate.node.type == "UVMAP" and not coordinate.node.from_instancer:
            if coordinate.node.uv_map:
                uv = mesh.uv_layers.get(coordinate.node.uv_map)
        elif coordinate.node.type != "TEX_COORD" or coordinate.name != "UV" or coordinate.node.from_instancer:
            return None, False
    if uv is None:
        return None, False
    if uv != layer:
        return None, True
    image = texture.node.image
    if image not in inspected_images:
        inspected_images[image] = image_state(image)
    pixels = image_dimensions(image, inspected_images[image])
    return ((image, pixels), True) if pixels else (None, False)


def inspect_paint_uv(mesh, slots, used_slots, render_target, triangles, requested, inspected_images, report):
    name = requested or "PaintUV"
    layer = mesh.uv_layers.get(name)
    result = {"layer": name, "paddingPixels": PADDING_PIXELS, "status": "NOT_APPLICABLE", "findings": []}

    def review(message):
        report("review", "PAINT_UV_REVIEW", message)
        result.update(status="REVIEW", complete=False)
        return result

    if layer is None:
        return review(f'The requested paint UV map "{name}" is missing.') if requested else result
    if triangles is None or triangles > TRIANGLE_LIMIT:
        return review("The mesh exceeds the automatic painted UV inspection limit.")
    if len(used_slots) > MAX_MATERIALS:
        return review("The mesh uses too many material slots for automatic painted UV inspection.")
    sources = {}
    sources_complete = True
    for index in sorted(used_slots):
        if index >= len(slots) or slots[index].material is None:
            continue
        source, known = paint_source(slots[index].material, mesh, layer, render_target, inspected_images)
        sources_complete &= known
        if source is not None:
            sources[index] = source
    if not sources:
        return review(f'Could not verify a direct base-color image on UV map "{name}".')
    findings, complete = compare_faces(mesh, layer, sources)
    labels = {
        "PAINT_UV_TILE": "A painted face leaves the main UV tile",
        "PAINT_UV_DEGENERATE": "A painted face has a collapsed UV triangle",
        "PAINT_UV_OVERLAP": "Painted faces overlap",
        "PAINT_UV_PADDING": f"Separate painted islands are closer than {PADDING_PIXELS} source pixels",
    }
    status = "PASS"
    if not (complete and sources_complete):
        review("The automatic check could not cover all paint sources or face pairs.")
        status = "REVIEW"
    for finding in findings:
        code = finding["code"]
        faces = ", ".join(str(face) for face in finding["faces"])
        severity = "review" if code == "PAINT_UV_PADDING" else "issue"
        report(severity, code, f'{labels[code]} on "{finding["image"]}" (evaluated face indices {faces}).')
        if severity == "issue":
            status = "ISSUE"
        elif status == "PASS":
            status = "REVIEW"
    result.update(status=status, complete=complete and sources_complete, findings=findings)
    return result


def inspect_selection(context, *, studded=True, glb_budget=None, paint_uv=None):
    """Inspect selected evaluated meshes without editing anything in Blender."""
    def invalid(reason):
        return {"status": "INVALID", "reason": reason, "objects": [], "findings": []}

    if context.mode != "OBJECT":
        return invalid("Switch Blender to Object Mode and select the mesh to check.")
    selection = list(getattr(context, "selected_objects", ()))
    meshes = sorted((obj for obj in selection if obj.type == "MESH"), key=lambda obj: obj.name)
    if not meshes:
        return invalid("Select at least one mesh in the active Blender view layer.")
    if len(meshes) > MAX_OBJECTS:
        return invalid(f"Select up to {MAX_OBJECTS} meshes for one check.")

    issue_findings, review_findings, objects = [], [], []
    issue_count = review_count = 0
    scene = context.scene
    unit_settings = scene.unit_settings
    depsgraph = context.evaluated_depsgraph_get()
    engine = scene.render.engine
    render_target = "CYCLES" if engine == "CYCLES" else "EEVEE" if engine.startswith("BLENDER_EEVEE") else "ALL"
    vertex_budget = VERTEX_BUDGET
    face_budget = FACE_BUDGET
    material_budget = MAX_REPORT_MATERIALS
    inspected_images = {}
    checked_libraries = {}
    glb_statuses = set()
    paint_statuses = set()

    def add_finding(severity, code, message, material=None, image=None):
        nonlocal issue_count, review_count
        if severity == "issue":
            issue_count += 1
            entries = issue_findings
        else:
            review_count += 1
            entries = review_findings
        if len(entries) < MAX_FINDINGS:
            finding = {"severity": severity, "code": code, "object": obj.name, "message": message}
            if material:
                finding["material"] = material.name
            if image:
                finding["image"] = image_name(image)
            entries.append(finding)

    for obj in meshes:
        evaluated = obj.evaluated_get(depsgraph)
        mesh = evaluated.data
        matrix = evaluated.matrix_world
        for library in {obj.library, obj.data.library} - {None}:
            report_library(linked_library_state(library, checked_libraries), "MESH", add_finding)
        axes = {
            name: (matrix.to_3x3() @ Vector(vector)).normalized()
            for name, vector in (("X", (1, 0, 0)), ("Y", (0, 1, 0)), ("Z", (0, 0, 1)))
        }
        front = obj.get(FRONT_AXIS_PROPERTY)
        valid_front = isinstance(front, str) and front in {"+X", "-X", "+Y", "-Y", "+Z", "-Z"}
        if valid_front:
            front_vector = values(axes[front[1]] * (-1 if front[0] == "-" else 1))
        else:
            front_vector = None
            if front is not None:
                add_finding("review", "FRONT_AXIS_REVIEW",
                            "StudAsset3DFrontAxis should be +X, -X, +Y, -Y, +Z, or -Z.")

        bounds_kind = "VERTICES"
        if not mesh.vertices:
            minimum = maximum = dimensions = None
            add_finding("issue", "MESH_EMPTY", "This evaluated mesh has no vertices.")
        else:
            if len(mesh.vertices) <= vertex_budget:
                points = (matrix @ vertex.co for vertex in mesh.vertices)
                vertex_budget -= len(mesh.vertices)
            else:
                points = (matrix @ Vector(corner) for corner in evaluated.bound_box)
                bounds_kind = "TRANSFORMED_BOX"
                add_finding("review", "MESH_BOUNDS_REVIEW", "Large meshes use a transformed bounding box.")
            first = next(points)
            minimum, maximum = list(first), list(first)
            for point in points:
                for index, component in enumerate(point):
                    minimum[index] = min(minimum[index], component)
                    maximum[index] = max(maximum[index], component)
            dimensions = values(hi - lo for lo, hi in zip(minimum, maximum))

        materials = []
        slots = evaluated.material_slots
        if mesh.vertices and not mesh.polygons:
            add_finding("review", "MESH_NO_FACES", "This evaluated mesh has no faces to display or texture.")
        if len(mesh.polygons) > face_budget:
            triangles = None
            used_slots = range(len(slots))
            add_finding("review", "MESH_FACE_LIMIT",
                        "Face count exceeds the exact triangle and material-use scan limit.")
        else:
            triangles = 0
            used_slots = set()
            for polygon in mesh.polygons:
                triangles += max(0, polygon.loop_total - 2)
                used_slots.add(polygon.material_index)
            face_budget -= len(mesh.polygons)
        material_limit = min(MAX_MATERIALS, material_budget)
        if len(used_slots) > material_limit:
            add_finding("review", "MATERIAL_LIMIT", f"Checked up to {material_limit} material slots on this mesh.")
        texture_scan = None
        if glb_budget is not None:
            texture_scan = {"complete": triangles is not None and len(used_slots) <= material_limit,
                            "largest": None}
        used_materials = {
            slots[index].material for index in sorted(used_slots)[:material_limit]
            if index < len(slots) and slots[index].material is not None
        }
        material_budget -= len(used_materials)
        for material in sorted(used_materials, key=lambda item: item.name):
            materials.append(inspect_material(material, mesh, render_target, studded, add_finding,
                                              inspected_images, checked_libraries, texture_scan=texture_scan))
        if studded and not any(item["studNormal"] == "SQUARE_ATLAS" for item in materials):
            if any(item["studNormal"] == "CUSTOM_IMAGE" for item in materials):
                add_finding("review", "STUD_ATLAS_REVIEW", "Confirm the custom normal image produces square studs.")
            else:
                add_finding("review", "STUD_NORMAL_MISSING",
                            "No active square stud atlas was identified. Check for modeled studs or add the atlas.")

        objects.append({
            "name": obj.name, "dimensions": dimensions, "origin": values(matrix.translation),
            "worldAxes": {name: values(vector) for name, vector in axes.items()},
            "frontAxis": front if valid_front else None, "frontWorld": front_vector, "scale": values(obj.scale),
            "boundsKind": bounds_kind, "worldMinimum": values(minimum) if minimum is not None else None,
            "worldMaximum": values(maximum) if maximum is not None else None,
            "vertices": len(mesh.vertices), "triangles": triangles,
            "uvLayers": [layer.name for layer in mesh.uv_layers],
            "materials": materials,
        })
        if glb_budget is not None:
            material_count = None
            if triangles is not None:
                material_count = len({slots[index].material for index in used_slots
                                      if index < len(slots) and slots[index].material is not None})
            checks = check_glb_budget(glb_budget, triangles, material_count, texture_scan, add_finding)
            objects[-1]["glbBudget"] = checks
            glb_statuses.update(checks[key]["status"] for key in ("triangles", "materials", "textureDimension"))
            paint = inspect_paint_uv(mesh, slots, used_slots, render_target, triangles, paint_uv,
                                     inspected_images, add_finding)
            objects[-1]["paintUV"] = paint
            paint_statuses.add(paint["status"])
    findings = (issue_findings + review_findings)[:MAX_FINDINGS]
    manual_checks = ["Confirm the intended front when no front axis is declared."]
    if studded:
        manual_checks.append("Inspect visible stud coverage and spacing in Material Preview, including the underside where required.")
    result = {
        "status": "ISSUE" if issue_count else "REVIEW" if review_count else "PASS",
        "units": {"system": unit_settings.system, "scaleLength": unit_settings.scale_length},
        "objects": objects, "ignoredNonMeshes": len(selection) - len(meshes),
        "findings": findings, "issueCount": issue_count, "reviewCount": review_count,
        "omittedFindings": issue_count + review_count - len(findings), "manualChecks": manual_checks,
    }
    if glb_budget is not None:
        glb_statuses.update(paint_statuses & {"ISSUE", "REVIEW"})
        status = next(status for status in ("ISSUE", "REVIEW", "PASS", "NO_LIMIT") if status in glb_statuses)
        paint_status = next(status for status in ("ISSUE", "REVIEW", "PASS", "NOT_APPLICABLE")
                            if status in paint_statuses)
        result["glbPreflight"] = {"status": status, "limits": glb_budget, "paintUVStatus": paint_status}
    return result
