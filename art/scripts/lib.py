import bpy, bmesh, math, random
from mathutils import Vector

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)

def mat(name, color, rough=0.8, metal=0.0, emit=None):
    m = bpy.data.materials.get(name)
    if m: return m
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if emit:
        b.inputs["Emission Color"].default_value = (*emit, 1)
        b.inputs["Emission Strength"].default_value = 2.0
    return m

def finish(obj, m, bevel=0.0, smooth=False):
    obj.data.materials.clear(); obj.data.materials.append(m)
    if bevel:
        bv = obj.modifiers.new("b", "BEVEL"); bv.width = bevel; bv.segments = 2
    if smooth:
        for p in obj.data.polygons: p.use_smooth = True
    return obj

def box(name, size, loc, m, rot=(0,0,0), bevel=0.02):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
    o = bpy.context.object; o.name = name; o.scale = size
    bpy.ops.object.transform_apply(scale=True)
    return finish(o, m, bevel)

def cyl(name, r, h, loc, m, rot=(0,0,0), verts=16, bevel=0.0):
    bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=h, location=loc, rotation=rot, vertices=verts)
    o = bpy.context.object; o.name = name
    return finish(o, m, bevel, smooth=True)

def sphere(name, r, loc, m, scale=(1,1,1), seg=16):
    bpy.ops.mesh.primitive_uv_sphere_add(radius=r, location=loc, segments=seg, ring_count=seg//2)
    o = bpy.context.object; o.name = name; o.scale = scale
    return finish(o, m, 0, smooth=True)

def hip_roof(name, w, d, h, over, loc, m, ridge=0.35):
    """Toit en croupe (irimoya simplifié) avec débord et léger relevé."""
    x, y, z = loc
    W, D = w/2 + over, d/2 + over
    rw = max(W * ridge, 0.0)  # demi-longueur du faîtage
    verts = [(-W,-D,0),(W,-D,0),(W,D,0),(-W,D,0),(-rw*W/W*1.0,0,h),(rw*W/W*1.0,0,h)]
    verts = [(-W,-D,0),(W,-D,0),(W,D,0),(-W,D,0),(-W*ridge,0,h),(W*ridge,0,h)]
    faces = [(0,1,5,4),(1,2,5),(2,3,4,5),(3,0,4),(0,3,2,1)]
    me = bpy.data.meshes.new(name); me.from_pydata(verts, [], faces); me.update()
    o = bpy.data.objects.new(name, me); bpy.context.collection.objects.link(o)
    o.location = (x, y, z)
    bpy.context.view_layer.objects.active = o
    sol = o.modifiers.new("s", "SOLIDIFY"); sol.thickness = 0.12; sol.offset = 1
    return finish(o, m, 0, smooth=False)

def noise_tex(m, scale=8, strength=0.15):
    """Variation de couleur procédurale (usure) sur le Base Color."""
    nt = m.node_tree; b = nt.nodes["Principled BSDF"]
    base = tuple(b.inputs["Base Color"].default_value)[:3]
    n = nt.nodes.new("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = scale; n.inputs["Detail"].default_value = 6
    mix = nt.nodes.new("ShaderNodeMix"); mix.data_type = "RGBA"
    mix.inputs[0].default_value = strength
    mix.inputs[6].default_value = (*base,1)
    mix.inputs[7].default_value = (base[0]*0.45, base[1]*0.45, base[2]*0.45, 1)
    nt.links.new(n.outputs["Fac"], mix.inputs[0])
    nt.links.new(mix.outputs[2], b.inputs["Base Color"])

def setup_render(out, res=(900,700), cam_loc=(7,-8,5.5), target=(0,0,1.2), sun=(55,0,35)):
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_EEVEE"
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.filepath = out
    sc.view_settings.view_transform = "Standard"
    w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True
    bg = w.node_tree.nodes["Background"]; bg.inputs[0].default_value = (0.78,0.86,0.95,1); bg.inputs[1].default_value = 0.9
    bpy.ops.object.light_add(type="SUN", rotation=[math.radians(a) for a in sun])
    bpy.context.object.data.energy = 4.0; bpy.context.object.data.color = (1.0,0.92,0.78)
    bpy.ops.object.camera_add(location=cam_loc)
    cam = bpy.context.object; sc.camera = cam
    d = Vector(target) - cam.location
    cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    cam.data.lens = 40
    bpy.ops.render.render(write_still=True)
