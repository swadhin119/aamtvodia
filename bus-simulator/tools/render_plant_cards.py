"""Renders flat-lit, transparent cards from scanned plants. blender -b --python card.py -- <gltf> <out.png> <size> cx cy cz half [distance] [slab] [hide-material] [top]"""
import bpy, sys, math
from mathutils import Vector
a=sys.argv[sys.argv.index("--")+1:]; bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.preferences.addon_enable(module="io_scene_gltf2"); bpy.ops.import_scene.gltf(filepath=a[0])
obs=[o for o in bpy.data.objects if o.type=="MESH"]; pts=[o.matrix_world@Vector(c) for o in obs for c in o.bound_box]; lo=Vector(map(min,zip(*pts))); hi=Vector(map(max,zip(*pts)))
print("BOX",[round(v,2) for v in (*lo,*hi)],"objs",len(obs),[(o.name,len(o.data.polygons),[m.name for m in o.data.materials]) for o in obs][:12])
if len(a)<4: sys.exit()
for m in bpy.data.materials:
    if not m.use_nodes: continue
    t=m.node_tree; b=next((n for n in t.nodes if n.type=="BSDF_PRINCIPLED"),None)
    if not b: continue
    e=t.nodes.new("ShaderNodeEmission"); l=b.inputs["Base Color"].links; out=next(n for n in t.nodes if n.type=="OUTPUT_MATERIAL")
    if l:
        ao=t.nodes.new("ShaderNodeAmbientOcclusion"); ao.inputs["Distance"].default_value=.25; t.links.new(l[0].from_socket,ao.inputs["Color"]); t.links.new(ao.outputs["Color"],e.inputs["Color"])
    al=b.inputs["Alpha"].links
    if al:
        mx=t.nodes.new("ShaderNodeMixShader"); tr=t.nodes.new("ShaderNodeBsdfTransparent"); t.links.new(al[0].from_socket,mx.inputs[0]); t.links.new(tr.outputs[0],mx.inputs[1]); t.links.new(e.outputs[0],mx.inputs[2]); t.links.new(mx.outputs[0],out.inputs["Surface"])
    else: t.links.new(e.outputs[0],out.inputs["Surface"])
if len(a)>9 and a[9]!="-":
    for o in obs:   # Drop the faces of one material, e.g. the trunk.
        k=[i for i,m in enumerate(o.data.materials) if m.name==a[9]]
        if k:
            import bmesh; b=bmesh.new(); b.from_mesh(o.data); bmesh.ops.delete(b,geom=[f for f in b.faces if f.material_index in k],context="FACES"); b.to_mesh(o.data); b.free()
sc=bpy.context.scene; sc.render.engine="CYCLES"; sc.cycles.samples=24; sc.cycles.use_denoising=False; sc.render.film_transparent=True; n=int(a[2]); sc.render.resolution_x=sc.render.resolution_y=n; sc.view_settings.view_transform="Standard"
c=Vector(map(float,a[3:6])); h=float(a[6]); d=float(a[7]) if len(a)>7 else 6
cam=bpy.data.cameras.new("c"); cam.type="ORTHO"; cam.ortho_scale=2*h; o=bpy.data.objects.new("c",cam); sc.collection.objects.link(o); o.location=c+Vector((0,-d,0)); o.rotation_euler=(math.pi/2,0,0); top=len(a)>10
if top: o.location=c+Vector((0,0,d)); o.rotation_euler=(0,0,0)
cam.clip_start=max(.01,d-(float(a[8]) if len(a)>8 else d)); cam.clip_end=d+(float(a[8]) if len(a)>8 else 50); sc.camera=o
sc.render.image_settings.file_format="PNG"; sc.render.image_settings.color_mode="RGBA"; sc.render.filepath=a[1]; bpy.ops.render.render(write_still=True)
