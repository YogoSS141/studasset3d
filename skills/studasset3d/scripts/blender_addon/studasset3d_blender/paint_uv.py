"""Compare uniquely painted UV faces in the source image's pixel space."""

from dataclasses import dataclass
from itertools import pairwise
import math


PADDING_PIXELS = 2
TRIANGLE_LIMIT = 12_000
PAIR_LIMIT = 100_000
FINDING_LIMIT = 20
EPSILON = 1e-6


@dataclass(frozen=True)
class Triangle:
    face: int
    points: tuple
    left: float
    right: float
    bottom: float
    top: float


def edges(points):
    return pairwise((*points, points[0]))


def overlap(first, second):
    """Separate triangles that only touch along an edge or at a vertex."""
    for triangle in (first, second):
        for start, end in edges(triangle):
            length = math.dist(start, end)
            x, y = (start[1] - end[1]) / length, (end[0] - start[0]) / length
            a = [x * u + y * v for u, v in first]
            b = [x * u + y * v for u, v in second]
            if min(max(a), max(b)) - max(min(a), min(b)) <= EPSILON:
                return False
    return True


def point_edge_distance(point, start, end):
    x, y = end[0] - start[0], end[1] - start[1]
    fraction = ((point[0] - start[0]) * x + (point[1] - start[1]) * y) / (x*x + y*y)
    fraction = max(0, min(1, fraction))
    return math.dist(point, (start[0] + fraction * x, start[1] + fraction * y))


def separation(first, second):
    return min(point_edge_distance(point, start, end)
               for points, boundary in ((first, second), (second, first))
               for point in points for start, end in edges(boundary))


def compare_faces(mesh, layer, sources):
    """Return a bounded set of findings for faces sampling each eligible image."""
    face_images = {}
    face_parents = {}
    shared_edges = {}
    corners = {}
    findings = []

    def group(face):
        while face_parents[face] != face:
            face_parents[face] = face_parents[face_parents[face]]
            face = face_parents[face]
        return face

    def add(code, image, faces, distance=None):
        finding = {"code": code, "image": image.name, "faces": list(faces)}
        if distance is not None:
            finding["distancePixels"] = round(distance, 4)
        findings.append(finding)

    for polygon in mesh.polygons:
        source = sources.get(polygon.material_index)
        if source is None:
            continue
        image, (width, height) = source
        face = polygon.index
        mapped = {corner: tuple(layer.uv[corner].vector) for corner in polygon.loop_indices}
        if not all(math.isfinite(v) and -EPSILON <= v <= 1 + EPSILON for uv in mapped.values() for v in uv):
            add("PAINT_UV_TILE", image, (face,))
            if len(findings) >= FINDING_LIMIT:
                return findings, False
            continue
        face_images[face] = image
        face_parents[face] = face
        corners.update((corner, (u * width, v * height)) for corner, (u, v) in mapped.items())
        for first, second in edges(tuple(mapped)):
            entry = tuple(sorted((mesh.loops[corner].vertex_index, mapped[corner]) for corner in (first, second)))
            prior = shared_edges.setdefault((image, entry), face)
            face_parents[group(face)] = group(prior)

    by_image = {}
    degenerate = set()
    for triangle in mesh.loop_triangles:
        face = triangle.polygon_index
        image = face_images.get(face)
        if image is None:
            continue
        points = tuple(corners[corner] for corner in triangle.loops)
        (ax, ay), (bx, by), (cx, cy) = points
        if abs((bx - ax) * (cy - ay) - (by - ay) * (cx - ax)) <= EPSILON:
            if face not in degenerate:
                add("PAINT_UV_DEGENERATE", image, (face,))
                degenerate.add(face)
                if len(findings) >= FINDING_LIMIT:
                    return findings, False
            continue
        x, y = zip(*points)
        by_image.setdefault(image, []).append(Triangle(face, points, min(x), max(x), min(y), max(y)))

    comparisons = 0
    for image, triangles in by_image.items():
        face_pairs = {}
        active = []
        for current in sorted(triangles, key=lambda triangle: triangle.left):
            active = [other for other in active if other.right >= current.left - PADDING_PIXELS]
            for other in active:
                comparisons += 1
                if comparisons > PAIR_LIMIT:
                    complete = False
                    break
                if current.top + PADDING_PIXELS < other.bottom or other.top + PADDING_PIXELS < current.bottom:
                    continue
                pair = tuple(sorted({current.face, other.face}))
                if pair in face_pairs and face_pairs[pair] is None:
                    continue
                if overlap(current.points, other.points):
                    face_pairs[pair] = None
                elif group(current.face) != group(other.face):
                    distance = separation(current.points, other.points)
                    if distance < PADDING_PIXELS - EPSILON:
                        face_pairs[pair] = min(distance, face_pairs.get(pair, math.inf))
                if len(face_pairs) >= FINDING_LIMIT:
                    complete = False
                    break
            else:
                active.append(current)
                continue
            break
        else:
            complete = True
        for pair, distance in sorted(face_pairs.items(), key=lambda item: (item[1] is not None, item[0])):
            add("PAINT_UV_OVERLAP" if distance is None else "PAINT_UV_PADDING", image, pair, distance)
        if not complete or len(findings) >= FINDING_LIMIT:
            return findings[:FINDING_LIMIT], False
    return findings, True
