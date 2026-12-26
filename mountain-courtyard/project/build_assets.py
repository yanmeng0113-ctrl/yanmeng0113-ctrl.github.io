# Blender -> Godot pipeline validation: build SM_House + SM_Pine, export GLB.
# Blender coords: X = width, Y = depth (FRONT = -Y), Z = up.
# glTF export (Y-up) maps Blender -Y -> Godot +Z, matching the GDScript scene
# where the house front face sits at cz + 2.20.
import bpy
import bmesh
import math
import random
import os

random.seed(20261226)
OUT = os.path.expanduser(
    "~/workspace/proactivity/astra3d-trial-20261226-blender/assets")

# ---------------------------------------------------------------- scene reset
bpy.ops.object.select_all(action='SELECT')
bpy.ops.object.delete(use_global=False)
for block in (bpy.data.meshes, bpy.data.curves, bpy.data.cameras,
              bpy.data.lights):
    pass  # keep materials cache clean below instead


def mat(name, hex_color, roughness=0.9):
    m = bpy.data.materials.get(name)
    if m is None:
        m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    r = int(hex_color[0:2], 16) / 255.0
    g = int(hex_color[2:4], 16) / 255.0
    b = int(hex_color[4:6], 16) / 255.0
    # hex given in sRGB; Principled base color expects linear-ish values.
    def srgb(c):
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    bsdf.inputs["Base Color"].default_value = (srgb(r), srgb(g), srgb(b), 1.0)
    bsdf.inputs["Roughness"].default_value = roughness
    return m


MAT_WALL = mat("MAT_WallPlaster", "aa6945", 0.95)
MAT_WOOD = mat("MAT_Wood", "80432b", 0.85)
MAT_WOOD_DARK = mat("MAT_WoodDark", "45281f", 0.85)
MAT_ROOF = mat("MAT_RoofTile", "354652", 0.8)
MAT_ROOF_EDGE = mat("MAT_RoofEdge", "263640", 0.8)
MAT_RIDGE = mat("MAT_RoofRidge", "475b64", 0.8)
MAT_TRUNK = mat("MAT_Bark", "59402c", 0.95)
MAT_PINE1 = mat("MAT_PineLow", "1d493b", 0.95)
MAT_PINE2 = mat("MAT_PineMid", "244e3c", 0.95)
MAT_PINE3 = mat("MAT_PineTop", "28513e", 0.95)


def set_mat(obj, material):
    obj.data.materials.clear()
    obj.data.materials.append(material)


def box(name, dims, loc, material, bevel=0.0):
    bpy.ops.mesh.primitive_cube_add(location=loc)
    obj = bpy.context.active_object
    obj.name = name
    obj.dimensions = dims
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if bevel > 0.0:
        mod = obj.modifiers.new("soft_edge", 'BEVEL')
        mod.width = bevel
        mod.segments = 2
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.modifier_apply(modifier=mod.name)
    set_mat(obj, material)
    return obj


def prism_x(name, profile_yz, x0, x1, material):
    """Extrude a (y,z) polygon profile along X from x0 to x1."""
    n = len(profile_yz)
    verts = [(x0, y, z) for (y, z) in profile_yz] + \
            [(x1, y, z) for (y, z) in profile_yz]
    faces = []
    faces.append(tuple(reversed(range(n))))            # x0 cap
    faces.append(tuple(range(n, 2 * n)))                # x1 cap
    for i in range(n):
        j = (i + 1) % n
        faces.append((i, j, n + j, n + i))
    mesh = bpy.data.meshes.new(name + "Mesh")
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    set_mat(obj, material)
    return obj


def tri_count(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


# ================================================================ HOUSE ====
house_parts = []

# Walls: 7.6 x 4.4 footprint, z 0.34..3.34 (matches GDScript wall box),
# with a small bevel so edges catch light instead of primitive-sharp.
house_parts.append(box("House_Walls", (7.6, 4.4, 3.0), (0, 0, 1.84),
                       MAT_WALL, bevel=0.04))

# Gables: triangular prism, base z=3.30, apex z=4.68, full wall depth.
gable_profile = [(-2.2, 3.30), (2.2, 3.30), (0.0, 4.68)]
house_parts.append(prism_x("House_Gable", gable_profile, -3.81, 3.81,
                           MAT_WOOD))
# Gable battens (horizontal ledgers on both end faces).
for sx in (-1, 1):
    # batten length must stay inside the gable triangle at that height:
    # half-width = 2.2 * (4.68 - z) / 1.38  ->  z=3.85: 2.65 wide, z=4.28: 1.28
    for (blen, bz) in ((2.5, 3.85), (1.15, 4.28)):
        house_parts.append(box("GableBatten", (0.09, blen, 0.15),
                               (sx * 3.86, 0, bz), MAT_WOOD_DARK))

# Roof: one solid cross-section prism (both slopes + thickness), extruded
# along X. Ridge z=4.86, eaves y=+/-3.34 at z=3.26, underside 0.16 lower.
roof_profile = [(-3.34, 3.26), (0.0, 4.86), (3.34, 3.26),
                (3.34, 3.10), (0.0, 4.64), (-3.34, 3.10)]
house_parts.append(prism_x("House_Roof", roof_profile, -4.66, 4.66,
                           MAT_ROOF))

# Tile ribs running down both slopes.
slope_len = math.hypot(3.34, 1.60)
ang = math.atan2(1.60, 3.34)  # ~25.6 deg
for side in (-1, 1):
    for i in range(15):
        px = -4.48 + i * 0.64
        rib = box("RoofRib", (0.09, slope_len + 0.06, 0.055),
                  (px, side * 1.695, 4.115), MAT_RIDGE)
        # front slope (side=-1, facing -Y): rotation pi+ang maps the rib's
        # +Y length axis to (y,z)=(-0.903,-0.433), i.e. down the front slope.
        # back slope: rotation -ang maps +Y to (0.903,-0.433), down the back.
        rib.rotation_euler = ((math.pi + ang) if side < 0 else -ang, 0, 0)
        house_parts.append(rib)

# Ridge cap + eave fascia.
house_parts.append(box("Roof_RidgeCap", (9.55, 0.34, 0.24), (0, 0, 4.82),
                       MAT_ROOF_EDGE))
for side in (-1, 1):
    house_parts.append(box("Roof_Fascia", (9.42, 0.20, 0.20),
                           (0, side * 3.36, 3.20), MAT_ROOF_EDGE))

# Ridge-end upturned tips (翘角), restoring the original GDScript detail:
# orig box (0.60 x, 0.16 up, 0.28 deep) centred at (+/-4.66, ridge+0.20),
# tilted so the outer end rises, Godot rotation.z = side * 0.32.
# Blender equivalent: dims (0.60, 0.28, 0.16), centre z = 4.90,
# rotation about Y = -side * 0.32 (lifts the outer X tip upward).
for side in (-1, 1):
    tip = box("Roof_RidgeEnd", (0.60, 0.28, 0.16),
              (side * 4.66, 0, 4.90), MAT_RIDGE)
    tip.rotation_euler = (0, -side * 0.32, 0)
    house_parts.append(tip)

print("HOUSE parts tris:", sum(tri_count(o) for o in house_parts))

bpy.ops.object.select_all(action='DESELECT')
for o in house_parts:
    o.select_set(True)
bpy.context.view_layer.objects.active = house_parts[0]
bpy.ops.object.join()
house = bpy.context.active_object
house.name = "SM_House"
print("SM_House tris:", tri_count(house))

SRC = os.path.expanduser(
    "~/workspace/proactivity/astra3d-trial-20261226-blender/blender_src")
os.makedirs(SRC, exist_ok=True)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(SRC, "SM_House.blend"))
print("SAVED SM_House.blend")

bpy.ops.object.select_all(action='DESELECT')
house.select_set(True)
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "SM_House.glb"),
                          export_format='GLB', use_selection=True,
                          export_apply=True)
print("EXPORTED SM_House.glb")

bpy.ops.object.delete(use_global=False)

# ================================================================= PINE ====
pine_parts = []

# Trunk: tapered cylinder with a gentle bend applied to upper vertices.
bpy.ops.mesh.primitive_cone_add(vertices=9, radius1=0.17, radius2=0.075,
                                depth=3.6, location=(0, 0, 1.8))
trunk = bpy.context.active_object
trunk.name = "Pine_Trunk"
for v in trunk.data.vertices:
    z = v.co.z + 1.8  # local z is -1.8..1.8 before we account location
    world_z = v.co.z + 1.8
    if world_z > 2.2:
        v.co.x += 0.16 * (world_z - 2.2) / 1.4
    elif world_z > 1.0:
        v.co.x += 0.06 * (world_z - 1.0) / 1.2
for p in trunk.data.polygons:
    p.use_smooth = False
set_mat(trunk, MAT_TRUNK)
pine_parts.append(trunk)

# Foliage tiers: cones with radial vertex jitter + flat shading, so the
# silhouette is irregular instead of a smooth primitive cone.
tiers = [(2.18, 1.38, 1.98, MAT_PINE1),
         (3.18, 1.11, 1.88, MAT_PINE2),
         (4.13, 0.78, 1.75, MAT_PINE3)]
for idx, (zc, radius, height, material) in enumerate(tiers):
    bpy.ops.mesh.primitive_cone_add(vertices=11, radius1=radius, radius2=0.0,
                                    depth=height, location=(0.10, 0, zc))
    cone = bpy.context.active_object
    cone.name = "Pine_Tier%d" % idx
    cone.rotation_euler = (0, 0, random.uniform(0, math.tau))
    for v in cone.data.vertices:
        f = 1.0 + random.uniform(-0.17, 0.17)
        v.co.x *= f
        v.co.y *= f
        v.co.z += random.uniform(-0.04, 0.04)
    for p in cone.data.polygons:
        p.use_smooth = False
    set_mat(cone, material)
    pine_parts.append(cone)

print("PINE parts tris:", sum(tri_count(o) for o in pine_parts))

bpy.ops.object.select_all(action='DESELECT')
for o in pine_parts:
    o.select_set(True)
bpy.context.view_layer.objects.active = pine_parts[0]
bpy.ops.object.join()
pine = bpy.context.active_object
pine.name = "SM_Pine"
print("SM_Pine tris:", tri_count(pine))

bpy.ops.wm.save_as_mainfile(filepath=os.path.join(SRC, "SM_Pine.blend"))
print("SAVED SM_Pine.blend")

bpy.ops.object.select_all(action='DESELECT')
pine.select_set(True)
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "SM_Pine.glb"),
                          export_format='GLB', use_selection=True,
                          export_apply=True)
print("EXPORTED SM_Pine.glb")
print("ALL DONE")
