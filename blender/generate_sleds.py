"""
Generador procedural 3D en Blender para "Carreras de Trineos" (Taller #4).

Uso headless:
    blender --background --python D:\\Proyectos\\carreras-trineos\\blender\\generate_sleds.py

Salidas:
- blender/trineo_base.blend
- mobile/assets/models/trineo_base.obj   (malla triangulada con usemtl por parte)
- mobile/assets/models/trineo_base.glb
- mobile/assets/models/sled_01_frosty.glb ... sled_06_solar.glb (6 competidores)

Convención de ejes en el archivo OBJ exportado (export_forward='Y', up='Z' ->
convertido a sistema Y-up para el motor Flutter):
- Eje X: izquierda (-) / derecha (+)
- Eje Y: arriba (+)
- Eje Z: frente (+) / cola (-)
"""

import math
import os
import bpy
import bmesh
from mathutils import Matrix, Vector

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT_DIR = os.path.dirname(SCRIPT_DIR)
OUT_MODELS_DIR = os.path.join(ROOT_DIR, "mobile", "assets", "models")
os.makedirs(OUT_MODELS_DIR, exist_ok=True)


def make_material(name: str, rgba, metallic: float = 0.2, roughness: float = 0.45):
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


def add_box(name: str, location, scale, rotation=(0.0, 0.0, 0.0), material=None):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=location, rotation=rotation)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = scale
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    if material:
        obj.data.materials.append(material)
    return obj


def add_cylinder(name: str, location, radius: float, depth: float, vertices: int = 8,
                 rotation=(0.0, 0.0, 0.0), material=None):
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


def add_ico(name: str, location, radius: float, subdivisions: int = 1,
            scale=(1.0, 1.0, 1.0), material=None):
    bpy.ops.mesh.primitive_ico_sphere_add(
        subdivisions=subdivisions,
        radius=radius,
        location=location,
    )
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = scale
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    if material:
        obj.data.materials.append(material)
    return obj


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def build_sled(palette: dict):
    """Construye un trineo de carreras low-poly limpio y lo une en un solo objeto."""
    clear_scene()

    mat_chassis = make_material("chassis", palette["chassis"], metallic=0.35, roughness=0.32)
    mat_runners = make_material("runners", palette["runners"], metallic=0.85, roughness=0.25)
    mat_suit = make_material("suit", palette["suit"], metallic=0.05, roughness=0.6)
    mat_helmet = make_material("helmet", palette["helmet"], metallic=0.45, roughness=0.22)
    mat_accent = make_material("accent", palette["accent"], metallic=0.6, roughness=0.3)

    parts = []

    # 1. Patines metálicos (izquierdo y derecho) con punta curva elevada
    for side in (-1.0, 1.0):
        x = side * 0.62
        # Barra inferior del patín
        parts.append(add_box(f"runner_base_{side}", (x, 0.0, 0.08), (0.14, 2.35, 0.09), material=mat_runners))
        # Punta frontal curvada hacia arriba
        parts.append(add_box(
            f"runner_tip_{side}",
            (x, 1.32, 0.30),
            (0.14, 0.56, 0.09),
            rotation=(math.radians(42.0), 0.0, 0.0),
            material=mat_runners,
        ))
        # Soportes verticales delantero y trasero
        parts.append(add_box(f"strut_front_{side}", (x, 0.72, 0.28), (0.10, 0.12, 0.36), material=mat_runners))
        parts.append(add_box(f"strut_rear_{side}", (x, -0.68, 0.28), (0.10, 0.12, 0.36), material=mat_runners))

    # 2. Chasis aerodinámico estilo Mario Kart
    parts.append(add_box("chassis_main", (0.0, -0.05, 0.46), (1.18, 2.15, 0.28), material=mat_chassis))
    parts.append(add_box(
        "chassis_nose",
        (0.0, 1.18, 0.44),
        (0.92, 0.62, 0.22),
        rotation=(math.radians(-14.0), 0.0, 0.0),
        material=mat_chassis,
    ))
    # Laterales / pontones
    parts.append(add_box("side_pod_l", (-0.66, -0.10, 0.48), (0.20, 1.35, 0.24), material=mat_chassis))
    parts.append(add_box("side_pod_r", (0.66, -0.10, 0.48), (0.20, 1.35, 0.24), material=mat_chassis))
    # Alerón / respaldo deportivo
    parts.append(add_box(
        "spoiler_wing",
        (0.0, -1.08, 0.88),
        (1.38, 0.28, 0.08),
        rotation=(math.radians(12.0), 0.0, 0.0),
        material=mat_accent,
    ))
    parts.append(add_box("spoiler_post_l", (-0.42, -1.02, 0.70), (0.08, 0.16, 0.32), material=mat_accent))
    parts.append(add_box("spoiler_post_r", (0.42, -1.02, 0.70), (0.08, 0.16, 0.32), material=mat_accent))

    # 3. Turbinas traseras (acento visual brillante)
    for side in (-0.30, 0.30):
        parts.append(add_cylinder(
            f"booster_{side}",
            (side, -1.16, 0.56),
            radius=0.14,
            depth=0.38,
            vertices=8,
            rotation=(math.radians(90.0), 0.0, 0.0),
            material=mat_accent,
        ))

    # 4. Volante / manillar frontal
    parts.append(add_box("steer_stem", (0.0, 0.62, 0.72), (0.10, 0.10, 0.34), rotation=(math.radians(-22.0), 0.0, 0.0), material=mat_accent))
    parts.append(add_box("steer_bar", (0.0, 0.54, 0.88), (0.58, 0.09, 0.09), material=mat_accent))

    # 5. Piloto estilizado (torso + brazos + casco + visera)
    parts.append(add_box("driver_torso", (0.0, -0.22, 0.88), (0.52, 0.42, 0.54), material=mat_suit))
    parts.append(add_box(
        "driver_arm_l",
        (-0.30, 0.16, 0.92),
        (0.16, 0.54, 0.16),
        rotation=(math.radians(8.0), 0.0, math.radians(-18.0)),
        material=mat_suit,
    ))
    parts.append(add_box(
        "driver_arm_r",
        (0.30, 0.16, 0.92),
        (0.16, 0.54, 0.16),
        rotation=(math.radians(8.0), 0.0, math.radians(18.0)),
        material=mat_suit,
    ))
    # Casco
    parts.append(add_ico(
        "driver_helmet",
        (0.0, -0.18, 1.38),
        radius=0.30,
        subdivisions=1,
        scale=(1.0, 1.08, 0.96),
        material=mat_helmet,
    ))
    # Visera frontal
    parts.append(add_box("helmet_visor", (0.0, 0.09, 1.40), (0.36, 0.12, 0.14), material=mat_accent))

    # Unir todas las piezas en un solo objeto triangulado
    bpy.ops.object.select_all(action="DESELECT")
    for p in parts:
        p.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()

    sled = bpy.context.active_object
    sled.name = "TrineoCarreras"

    # Triangulación explícita para render rápido y predecible en Flutter y GLB
    bm = bmesh.new()
    bm.from_mesh(sled.data)
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    bm.to_mesh(sled.data)
    bm.free()

    # Fijar el origen en el centro mundial (0, 0, 0) SIN desplazar la geometría
    bpy.context.scene.cursor.location = (0.0, 0.0, 0.0)
    bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

    return sled


def export_glb(filepath: str):
    bpy.ops.export_scene.gltf(
        filepath=filepath,
        export_format="GLB",
        export_apply=True,
        export_materials="EXPORT",
    )


def export_obj(filepath: str):
    # Blender 4+/5+ usa bpy.ops.wm.obj_export (export_scene.obj fue removido)
    bpy.ops.wm.obj_export(
        filepath=filepath,
        export_triangulated_mesh=True,
        export_materials=True,
        export_normals=False,
        export_uv=False,
        forward_axis="Z",
        up_axis="Y",
    )


RACERS = [
    {
        "file": "sled_01_frosty.glb",
        "name": "Max Frost",
        "chassis": (0.88, 0.16, 0.18, 1.0),
        "runners": (0.82, 0.87, 0.94, 1.0),
        "suit": (0.95, 0.95, 0.98, 1.0),
        "helmet": (0.96, 0.24, 0.18, 1.0),
        "accent": (0.99, 0.80, 0.15, 1.0),
    },
    {
        "file": "sled_02_blaze.glb",
        "name": "Luna Glaciar",
        "chassis": (0.12, 0.44, 0.94, 1.0),
        "runners": (0.80, 0.94, 1.0, 1.0),
        "suit": (0.12, 0.20, 0.42, 1.0),
        "helmet": (0.18, 0.84, 0.98, 1.0),
        "accent": (0.96, 0.98, 1.0, 1.0),
    },
    {
        "file": "sled_03_mint.glb",
        "name": "Tito Piñón",
        "chassis": (0.10, 0.72, 0.42, 1.0),
        "runners": (0.84, 0.86, 0.88, 1.0),
        "suit": (0.98, 0.86, 0.22, 1.0),
        "helmet": (0.08, 0.56, 0.30, 1.0),
        "accent": (0.98, 0.94, 0.35, 1.0),
    },
    {
        "file": "sled_04_aurora.glb",
        "name": "Kira Aurora",
        "chassis": (0.56, 0.18, 0.92, 1.0),
        "runners": (0.90, 0.86, 0.98, 1.0),
        "suit": (0.95, 0.28, 0.64, 1.0),
        "helmet": (0.98, 0.90, 0.99, 1.0),
        "accent": (0.20, 0.96, 0.84, 1.0),
    },
    {
        "file": "sled_05_cobalt.glb",
        "name": "Bruno Yeti",
        "chassis": (0.96, 0.44, 0.10, 1.0),
        "runners": (0.62, 0.66, 0.72, 1.0),
        "suit": (0.18, 0.20, 0.24, 1.0),
        "helmet": (0.98, 0.58, 0.14, 1.0),
        "accent": (0.16, 0.18, 0.22, 1.0),
    },
    {
        "file": "sled_06_solar.glb",
        "name": "Sofi Cometa",
        "chassis": (0.96, 0.76, 0.14, 1.0),
        "runners": (0.88, 0.82, 0.66, 1.0),
        "suit": (0.10, 0.18, 0.40, 1.0),
        "helmet": (0.98, 0.96, 0.86, 1.0),
        "accent": (0.18, 0.56, 0.98, 1.0),
    },
]


def main():
    print(f"Generando modelos en {OUT_MODELS_DIR}...")
    # 1. Modelo base + archivo .blend + .obj con grupos de material
    sled = build_sled(RACERS[0])
    blend_path = os.path.join(SCRIPT_DIR, "trineo_base.blend")
    obj_path = os.path.join(OUT_MODELS_DIR, "trineo_base.obj")
    base_glb = os.path.join(OUT_MODELS_DIR, "trineo_base.glb")

    tri_count = len(sled.data.polygons)
    print(f"Malla base generada: {len(sled.data.vertices)} vértices, {tri_count} triángulos.")

    bpy.ops.wm.save_as_mainfile(filepath=blend_path)
    export_obj(obj_path)
    export_glb(base_glb)

    # 2. Exportar las 6 variantes de competidores (misma geometría base, distintos colores/pilotos)
    for racer in RACERS:
        build_sled(racer)
        out_path = os.path.join(OUT_MODELS_DIR, racer["file"])
        export_glb(out_path)
        print(f"Exportado {racer['name']} -> {out_path}")

    print("Listo: todos los modelos 3D fueron generados correctamente.")


if __name__ == "__main__":
    main()
