"""
Generador procedural 3D en Blender para los 5 escenarios/biomas de "Carreras de Trineos".

Uso headless:
    blender --background --python D:\\Proyectos\\carreras-trineos\\blender\\generate_scenery.py

Salidas:
- blender/escenarios_trineos.blend               (escena maestra con los 5 props lado a lado)
- mobile/assets/models/escenarios_props.glb      (colección combinada glTF 2.0)
- mobile/assets/models/prop_alpine_pine.obj      (Circuito Alpino)
- mobile/assets/models/prop_glacier_crystal.obj  (Curvas del Glaciar)
- mobile/assets/models/prop_aurora_pillar.obj    (Cresta Aurora)
- mobile/assets/models/prop_canyon_rock.obj      (Cañón de Pinos)
- mobile/assets/models/prop_volcano_spire.obj    (Cumbre Polar)
"""

import math
import os
import bpy
import bmesh

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT_DIR = os.path.dirname(SCRIPT_DIR)
OUT_MODELS_DIR = os.path.join(ROOT_DIR, "mobile", "assets", "models")
os.makedirs(OUT_MODELS_DIR, exist_ok=True)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_material(name: str, rgba, metallic: float = 0.05, roughness: float = 0.55):
    mat = bpy.data.materials.get(name)
    if mat is None:
        mat = bpy.data.materials.new(name=name)
    if mat.node_tree is None:
        mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = rgba
        bsdf.inputs["Metallic"].default_value = metallic
        bsdf.inputs["Roughness"].default_value = roughness
    return mat


def add_cone(name, location, r1, r2, depth, vertices=6, rotation=(0.0, 0.0, 0.0), material=None):
    bpy.ops.mesh.primitive_cone_add(
        vertices=vertices,
        radius1=r1,
        radius2=r2,
        depth=depth,
        location=location,
        rotation=rotation,
    )
    obj = bpy.context.active_object
    obj.name = name
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    if material:
        obj.data.materials.append(material)
    return obj


def add_cylinder(name, location, radius, depth, vertices=6, rotation=(0.0, 0.0, 0.0), material=None):
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=vertices,
        radius=radius,
        depth=depth,
        location=location,
        rotation=rotation,
    )
    obj = bpy.context.active_object
    obj.name = name
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    if material:
        obj.data.materials.append(material)
    return obj


def add_box(name, location, scale, rotation=(0.0, 0.0, 0.0), material=None):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=location, rotation=rotation)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = scale
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    if material:
        obj.data.materials.append(material)
    return obj


def join_and_triangulate(parts, name: str):
    bpy.ops.object.select_all(action="DESELECT")
    for p in parts:
        p.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    obj = bpy.context.active_object
    obj.name = name

    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    bm.to_mesh(obj.data)
    bm.free()

    bpy.context.scene.cursor.location = (0.0, 0.0, 0.0)
    bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return obj


def export_obj(obj, filepath: str):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.wm.obj_export(
        filepath=filepath,
        export_selected_objects=True,
        export_triangulated_mesh=True,
        export_materials=True,
        export_normals=False,
        export_uv=False,
        forward_axis="Z",
        up_axis="Y",
    )


def build_alpine_pine():
    """Pino alpino nevado de 2 niveles con tronco."""
    m_trunk = make_material("trunk", (0.36, 0.22, 0.12, 1.0), roughness=0.85)
    m_foliage = make_material("foliage", (0.11, 0.36, 0.20, 1.0), roughness=0.7)
    m_snow = make_material("snow", (0.94, 0.97, 1.0, 1.0), roughness=0.4)

    parts = [
        add_cylinder("pine_trunk", (0.0, 0.0, 0.8), 0.34, 1.6, vertices=6, material=m_trunk),
        add_cone("pine_tier1", (0.0, 0.0, 2.7), 2.15, 0.55, 3.0, vertices=6, material=m_foliage),
        add_cone("pine_tier2", (0.0, 0.0, 4.9), 1.55, 0.05, 2.8, vertices=6, material=m_foliage),
        add_cone("pine_snow_cap", (0.0, 0.0, 5.75), 0.95, 0.04, 1.25, vertices=6, material=m_snow),
    ]
    return join_and_triangulate(parts, "PropAlpinePine")


def build_glacier_crystal():
    """Racimo de 3 cristales glaciares facetados."""
    m_ice_main = make_material("ice_main", (0.14, 0.68, 0.95, 1.0), metallic=0.25, roughness=0.18)
    m_ice_hi = make_material("ice_highlight", (0.72, 0.94, 1.0, 1.0), metallic=0.15, roughness=0.12)

    parts = [
        add_cone("cry_main", (0.0, 0.0, 2.9), 1.05, 0.06, 5.8, vertices=5, material=m_ice_main),
        add_cone("cry_left", (-1.05, 0.15, 1.75), 0.72, 0.06, 3.7, vertices=5,
                 rotation=(0.1, math.radians(-22), 0.0), material=m_ice_hi),
        add_cone("cry_right", (0.95, -0.15, 1.45), 0.62, 0.05, 3.1, vertices=5,
                 rotation=(-0.12, math.radians(24), 0.0), material=m_ice_hi),
    ]
    return join_and_triangulate(parts, "PropGlacierCrystal")


def build_aurora_pillar():
    """Monolito ártico con cristal luminoso superior."""
    m_stone = make_material("stone", (0.20, 0.27, 0.42, 1.0), metallic=0.1, roughness=0.75)
    m_glow = make_material("glow", (0.18, 0.92, 0.78, 1.0), metallic=0.2, roughness=0.15)

    parts = [
        add_box("pil_base", (0.0, 0.0, 0.45), (2.2, 2.2, 0.9), material=m_stone),
        add_cone("pil_body", (0.0, 0.0, 2.65), 0.95, 0.62, 3.7, vertices=4,
                 rotation=(0.0, 0.0, math.radians(45)), material=m_stone),
        add_cone("pil_gem_top", (0.0, 0.0, 5.6), 0.62, 0.04, 1.45, vertices=4,
                 rotation=(0.0, 0.0, math.radians(45)), material=m_glow),
        add_cone("pil_gem_bot", (0.0, 0.0, 4.65), 0.62, 0.08, 0.6, vertices=4,
                 rotation=(math.radians(180), 0.0, math.radians(45)), material=m_glow),
    ]
    return join_and_triangulate(parts, "PropAuroraPillar")


def build_canyon_rock():
    """Roca escalonada nevada con un pequeño pino lateral."""
    m_rock = make_material("rock", (0.42, 0.36, 0.32, 1.0), roughness=0.88)
    m_snow = make_material("snow", (0.90, 0.96, 0.94, 1.0), roughness=0.45)
    m_foliage = make_material("foliage", (0.13, 0.40, 0.24, 1.0), roughness=0.72)

    parts = [
        add_cone("rock_base", (0.0, 0.0, 1.4), 2.3, 1.45, 2.8, vertices=6, material=m_rock),
        add_cone("rock_top", (-0.25, 0.15, 3.0), 1.4, 0.72, 1.7, vertices=5, material=m_rock),
        add_box("rock_snow", (-0.25, 0.15, 3.92), (1.35, 1.25, 0.28), material=m_snow),
        add_cone("side_bush", (1.25, 0.0, 2.6), 0.75, 0.05, 1.9, vertices=5, material=m_foliage),
    ]
    return join_and_triangulate(parts, "PropCanyonRock")


def build_volcano_spire():
    """Aguja volcánica polar de basalto con veta de magma."""
    m_basalt = make_material("basalt", (0.18, 0.14, 0.22, 1.0), roughness=0.82)
    m_lava = make_material("lava", (1.0, 0.38, 0.10, 1.0), roughness=0.22)

    parts = [
        add_cone("vol_main", (0.0, 0.0, 2.7), 2.0, 0.25, 5.4, vertices=6, material=m_basalt),
        add_cone("vol_side", (1.15, 0.2, 1.35), 1.0, 0.2, 2.8, vertices=5,
                 rotation=(0.08, math.radians(16), 0.0), material=m_basalt),
        add_cone("vol_lava_core", (0.0, 0.0, 5.25), 0.52, 0.12, 1.15, vertices=5, material=m_lava),
        add_box("vol_lava_vein", (0.0, -0.95, 2.25), (0.36, 0.36, 2.8),
                rotation=(math.radians(-18), 0.0, 0.0), material=m_lava),
    ]
    return join_and_triangulate(parts, "PropVolcanoSpire")


def main():
    builders = [
        ("prop_alpine_pine.obj", build_alpine_pine),
        ("prop_glacier_crystal.obj", build_glacier_crystal),
        ("prop_aurora_pillar.obj", build_aurora_pillar),
        ("prop_canyon_rock.obj", build_canyon_rock),
        ("prop_volcano_spire.obj", build_volcano_spire),
    ]

    # 1. Exportar cada prop individual centrado en el origen (0, 0, 0)
    for filename, fn in builders:
        clear_scene()
        obj = fn()
        out_path = os.path.join(OUT_MODELS_DIR, filename)
        export_obj(obj, out_path)
        print(f"Exportado {filename}: {len(obj.data.vertices)} verts, {len(obj.data.polygons)} tris")

    # 2. Guardar escena maestra .blend y .glb con los 5 props ordenados lado a lado
    clear_scene()
    spacing = 7.0
    start_x = -spacing * (len(builders) - 1) * 0.5
    for idx, (_, fn) in enumerate(builders):
        obj = fn()
        obj.location.x = start_x + idx * spacing

    blend_path = os.path.join(SCRIPT_DIR, "escenarios_trineos.blend")
    glb_path = os.path.join(OUT_MODELS_DIR, "escenarios_props.glb")
    bpy.ops.wm.save_as_mainfile(filepath=blend_path)
    bpy.ops.export_scene.gltf(
        filepath=glb_path,
        export_format="GLB",
        export_apply=True,
        export_materials="EXPORT",
    )
    print(f"Guardado {blend_path} y {glb_path}")


if __name__ == "__main__":
    main()
