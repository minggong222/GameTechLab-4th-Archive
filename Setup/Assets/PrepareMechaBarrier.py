"""Run with Blender --background --factory-startup --python this_file.

Derive unit-radius OBJ assets from the supplied FBX, without changing its source.
The engine's OBJ loader is available in both the editor and packaged game.
"""
from pathlib import Path
import bpy
import bmesh
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "DefaultProject/Content/FBX/spherical-hex-force-field/source/Hex.fbx"
OUTPUT = ROOT / "DefaultProject/Content/Meshes/MechaBarrier"

bpy.ops.import_scene.fbx(filepath=str(SOURCE))
objects = [o for o in bpy.context.selected_objects if o.type == "MESH"]
assert objects, "FBX has no mesh"
points = [o.matrix_world @ v.co for o in objects for v in o.data.vertices]
center = (Vector(tuple(min(p[i] for p in points) for i in range(3)))
          + Vector(tuple(max(p[i] for p in points) for i in range(3)))) * 0.5
radius = max((p - center).length for p in points)
assert radius > 0
OUTPUT.mkdir(parents=True, exist_ok=True)

for hemisphere in (False, True):
    bm = bmesh.new()
    for obj in objects:
        mesh = obj.data.copy()
        mesh.transform(obj.matrix_world)
        for v in mesh.vertices:
            v.co = (v.co - center) / radius
        bm.from_mesh(mesh)
        bpy.data.meshes.remove(mesh)
    # The FBX assigns every triangle to material 0. Recover the original hexagonal
    # panel borders by dissolving only the nearly coplanar triangulation edges.
    outlines = bm.copy()
    bmesh.ops.dissolve_limit(outlines, angle_limit=0.02,
                            verts=list(outlines.verts), edges=list(outlines.edges))
    outlines.normal_update()
    for face in outlines.faces:
        center_face = face.calc_center_median()
        for loop in face.loops:
            a, b = loop.vert.co, loop.link_loop_next.vert.co
            offset = face.normal * 0.0004
            coordinates = (a + offset, b + offset,
                           b.lerp(center_face, 0.055) + offset,
                           a.lerp(center_face, 0.055) + offset)
            ring = bm.faces.new([bm.verts.new(p) for p in coordinates])
            ring.material_index = 1
    outlines.free()
    if hemisphere:
        bmesh.ops.bisect_plane(bm, geom=list(bm.verts) + list(bm.edges) + list(bm.faces),
                              dist=1e-6, plane_co=(0, 0, 0), plane_no=(0, 0, 1),
                              clear_inner=True, clear_outer=False)
    bmesh.ops.triangulate(bm, faces=list(bm.faces))
    bm.normal_update()
    bm.verts.ensure_lookup_table()
    bm.verts.index_update()
    bm.faces.index_update()
    path = OUTPUT / ("HexDome.obj" if hemisphere else "HexSphere.obj")
    # Two original material sections distinguish the hex seams from the panels.
    lines = ["# Derived from spherical-hex-force-field/source/Hex.fbx; unit radius, OBJ Y up",
             "mtllib HexShield.mtl"]
    # Inverse of FObjImporter::ToEngine: (-obj.z, obj.x, obj.y).
    def obj_axis(v): return (v.y, v.z, -v.x)
    lines += ["v %.8f %.8f %.8f" % obj_axis(v.co) for v in bm.verts]
    for face in bm.faces:
        lines.append("vn %.8f %.8f %.8f" % obj_axis(face.normal))
        lines.append("vn %.8f %.8f %.8f" % obj_axis(-face.normal))
    bm.faces.ensure_lookup_table()
    for material in sorted({f.material_index for f in bm.faces}):
        lines.append("usemtl Hex%d" % material)
        for face in bm.faces:
            if face.material_index != material:
                continue
            indices = [v.index + 1 for v in face.verts]
            front, back = face.index * 2 + 1, face.index * 2 + 2
            lines.append("f " + " ".join(f"{v}//{front}" for v in indices))
            lines.append("f " + " ".join(f"{v}//{back}" for v in reversed(indices)))
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("HEX_ASSET", path.name, "vertices", len(bm.verts), "triangles", len(bm.faces) * 2)
    bm.free()

(OUTPUT / "HexShield.mtl").write_text(
    "newmtl Hex0\nKd 0.05 0.35 0.8\nd 0.12\n\nnewmtl Hex1\nKd 0.1 0.8 1.0\nd 0.45\n", encoding="utf-8")
