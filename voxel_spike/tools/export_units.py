# -*- coding: utf-8 -*-
"""在 Blender 里把 units/ 的体素兵种导出成 glb，并渲染预览。
    blender -b --factory-startup -noaudio -P tools/export_units.py -- <输出目录> [key1,key2] [--no-glb]
每个兵种：<key>.glb（每个部件一个节点，枢轴在关节，顶点色，不带描边）、<key>.json（方块数据）、
<key>_front.png / <key>_q45.png / <key>_back.png（带描边的透明底预览），另出游戏机位预览。
--game-glb 只导出 Godot 用的 GLB，附带描边网格和挂件关节。
--data-only 导出原始体素和挂点，不启动渲染。"""
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, ROOT)
sys.path.insert(0, os.path.join(ROOT, "units"))

import bpy  # noqa: E402
import numpy as np  # noqa: E402
from mathutils import Vector  # noqa: E402

import units  # noqa: E402
import voxkit as VK  # noqa: E402

OUTLINE_W = 0.0125
MANE_PIVOT = (0, -8, 18)
OUTLINE_COL = np.array(VK.hex_lin("#2E2238"))
EMIT = 0.16


def clear():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def node_mat(name, outline=False):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    attr = nt.nodes.new("ShaderNodeVertexColor")
    attr.layer_name = "col"
    if outline:
        em = nt.nodes.new("ShaderNodeEmission")
        nt.links.new(attr.outputs["Color"], em.inputs["Color"])
        nt.links.new(em.outputs["Emission"], out.inputs["Surface"])
        m.use_backface_culling = True
    else:
        p = nt.nodes.new("ShaderNodeBsdfPrincipled")
        nt.links.new(attr.outputs["Color"], p.inputs["Base Color"])
        p.inputs["Roughness"].default_value = 0.92
        try:
            p.inputs["Specular IOR Level"].default_value = 0.04
            nt.links.new(attr.outputs["Color"], p.inputs["Emission Color"])
            p.inputs["Emission Strength"].default_value = EMIT
        except KeyError:
            pass
        nt.links.new(p.outputs["BSDF"], out.inputs["Surface"])
    return m


def mesh_obj(name, V, F, C, mats, mat_idx=None):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in V], [], [tuple(f) for f in F])
    me.update()
    ca = me.color_attributes.new("col", 'FLOAT_COLOR', 'POINT')
    ca.data.foreach_set("color", np.asarray(C, dtype=np.float32).ravel())
    for m in mats:
        me.materials.append(m)
    if mat_idx is not None:
        me.polygons.foreach_set("material_index", np.asarray(mat_idx, dtype=np.int32))
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def game_parts(M):
    """给已经存在的挂件加关节，静止时保留原方块、贴片和颜色。"""
    parents = dict(units.PARENT)
    parents.update(getattr(M, "parents", {}))
    h = M.hz

    def move_slabs(parent, name, pivot, matches):
        source = M.parts[parent]
        selected = [slab for slab in source.slabs if matches(slab)]
        if selected:
            M.part(name, pivot, outline=False).slabs.extend(selected)
            source.slabs = [slab for slab in source.slabs if not matches(slab)]
            parents[name] = parent

    if M.key in units.MOUNTS:
        head = M.parts["head"]
        mane = M.part("mane", getattr(M, "mane_pivot", MANE_PIVOT))
        colors = {M.pal["mane"], M.pal["mane_hi"]}
        for cell, color in list(head.vox.items()):
            if color in colors:
                mane.vox[cell] = head.vox.pop(cell)
        for face, color in list(head.paint.items()):
            if face[:3] in mane.vox:
                mane.paint[face] = head.paint.pop(face)
        parents["mane"] = "head"
    if M.key in ("infantry", "wall_guard"):
        move_slabs("body", "belt_tie", (0.3, 2.125, 3), lambda s: s[2:6] == (2, 2.25, 1.6, 3))
    if M.key == "infantry":
        move_slabs("head", "head_tie", (0, 4, h + 5), lambda s: s[2:4] == (4, 4.25))
    if M.key == "wall_guard":
        move_slabs("head", "plume", (0, 1, h + 8), lambda s: s[4] == h + 8)
    if M.key == "hero":
        cx, cy, cz = M.parts["weapon"].pivot
        move_slabs("weapon", "tassel", (cx, cy + 1.35, cz - 0.1),
                   lambda s: s[2] >= cy + 1.2 and s[5] <= cz - 0.1)
    if M.key == "commander":
        head = M.parts["head"]
        plume = M.part("plume", (0, 1, h + 8))
        for cell in list(head.vox):
            if cell[2] >= h + 8:
                plume.vox[cell] = head.vox.pop(cell)
        parents["plume"] = "head"
        cx, cy, _ = M.parts["weapon"].pivot
        move_slabs("weapon", "tassel", (cx, cy + 0.25, h + 13.6), lambda s: s[6] == "#C9443A")
    return parents


def weapon_shell(part, exclude_flat_tangents=False):
    """反向的贴片外壳，长杆、刀锋等细件也有连续轮廓。"""
    vertices, faces, colors = [], [], []
    for *bounds, color in part.slabs:
        low = np.array(bounds[::2]) * VK.U - np.array(part.pivot) * VK.U
        high = np.array(bounds[1::2]) * VK.U - np.array(part.pivot) * VK.U
        # 刀背和刃口的薄色带叠在刀身上，沿用主刀身的轮廓。
        if exclude_flat_tangents and high[1] - low[1] < 0.011 and high[0] - low[0] < 0.035:
            continue
        for quad in VK._QUAD:
            base = len(vertices)
            vertices.extend(np.where(corner, high + OUTLINE_W, low - OUTLINE_W) for corner in quad)
            faces.append((base + 3, base + 2, base + 1, base))
            colors.extend([VK.hex_lin(color)] * 4)
    return vertices, faces, colors


def build_rig(key, with_outline, game=False):
    M = units.build(key)
    parents = game_parts(M) if game else dict(units.PARENT, **getattr(M, "parents", {}))
    mv, mo = node_mat("M_vox"), node_mat("M_outline", outline=True)
    root = bpy.data.objects.new(key, None)
    bpy.context.scene.collection.objects.link(root)
    obs = {}
    for nm, part in M.parts.items():
        d = part.mesh(outline_w=OUTLINE_W if (with_outline or game) and part.outline else 0.0)
        V, F, C = list(d["V"]), list(d["F"]), list(d["C"])
        idx = [0] * len(F)
        if with_outline and "OV" in d:
            base = len(V)
            oc = d["OC"] * 0.2 + OUTLINE_COL * 0.8
            oc[:, 3] = 1.0
            V += list(d["OV"])
            C += list(oc)
            F += [tuple(i + base for i in f) for f in d["OF"]]
            idx += [1] * len(d["OF"])
        obs[nm] = mesh_obj(nm, V, F, C, [mv, mo] if with_outline else [mv], idx if with_outline else None)
        if game and ("OV" in d or nm == "weapon"):
            ov, of, oc = list(d.get("OV", [])), list(d.get("OF", [])), list(d.get("OC", []))
            if nm == "weapon":
                v, f, c = weapon_shell(part, exclude_flat_tangents=key != "commander")
                of.extend(tuple(i + len(ov) for i in face) for face in f)
                ov.extend(v)
                oc.extend(c)
            shell = mesh_obj("outline_" + nm, ov, of, oc, [mo])
            shell.parent = obs[nm]
    for nm, ob in obs.items():
        piv = np.array(M.parts[nm].pivot) * VK.U
        ref = parents.get(nm)
        if ref not in obs:
            ref = None
        ob.parent = obs[ref] if ref else root
        ob.location = tuple(piv - (np.array(M.parts[ref].pivot) * VK.U if ref else 0))
        rest = dict(units.REST_ROT, **getattr(M, "rest_rot", {}))      # 兵种可以覆盖挂件的静止朝向
        if nm in rest:
            ob.rotation_euler = tuple(math.radians(a) for a in rest[nm])
        if nm in ("face_tight", "face_happy"):
            ob.hide_render = True
            ob.hide_viewport = True
    root.scale = (M.scale,) * 3
    return M, root, obs


def scene_setup(res=1024):
    sc = bpy.context.scene
    sc.render.engine = 'BLENDER_EEVEE'
    sc.render.film_transparent = True
    sc.render.resolution_x = res
    sc.render.resolution_y = res
    sc.render.image_settings.file_format = 'PNG'
    sc.render.image_settings.color_mode = 'RGBA'
    sc.view_settings.view_transform = 'Standard'
    sc.eevee.taa_render_samples = 32
    w = bpy.data.worlds.new("w")
    sc.world = w
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (0.85, 0.88, 0.95, 1)
    w.node_tree.nodes["Background"].inputs[1].default_value = 0.75
    ld = bpy.data.lights.new("sun", 'SUN')
    ld.energy = 4.2
    ld.color = (1.0, 0.95, 0.88)
    ld.angle = math.radians(5)
    sun = bpy.data.objects.new("sun", ld)
    sc.collection.objects.link(sun)
    az, el = math.radians(235), math.radians(48)
    d = Vector((math.cos(el) * math.sin(az), -math.cos(el) * math.cos(az), math.sin(el)))
    sun.rotation_euler = (-d).to_track_quat('-Z', 'Y').to_euler()
    return sc


def bounds(objs):
    bpy.context.view_layer.update()
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    for ob in objs:
        if ob.type != 'MESH' or ob.hide_render:
            continue
        for v in ob.data.vertices:
            w = ob.matrix_world @ v.co
            lo = Vector((min(lo.x, w.x), min(lo.y, w.y), min(lo.z, w.z)))
            hi = Vector((max(hi.x, w.x), max(hi.y, w.y), max(hi.z, w.z)))
    return lo, hi


def shot(sc, objs, yaw_deg, pitch_deg, path, pad=1.12):
    lo, hi = bounds(objs)
    c = (lo + hi) / 2
    cd = bpy.data.cameras.new("cam")
    cd.type = 'ORTHO'
    cd.ortho_scale = (max(hi.z - lo.z, (hi - lo).length * 0.82) * pad) if pad > 0 else (hi - lo).length * -pad
    cam = bpy.data.objects.new("cam", cd)
    sc.collection.objects.link(cam)
    sc.camera = cam
    yaw, pitch = math.radians(yaw_deg), math.radians(pitch_deg)
    d = Vector((math.sin(yaw) * math.cos(pitch), -math.cos(yaw) * math.cos(pitch), math.sin(pitch)))
    cam.location = c + d * 12.0
    cam.rotation_euler = (-d).to_track_quat('-Z', 'Y').to_euler()
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(cam)


def export_glb(key, path, game=False):
    clear()
    _, _, obs = build_rig(key, with_outline=False, game=game)
    for nm in ("face_tight", "face_happy"):
        if nm in obs:
            obs[nm].hide_viewport = False
    kw = dict(filepath=path, export_format='GLB', export_yup=True, export_apply=False, use_visible=False)
    for extra in (dict(export_vertex_color='ACTIVE', export_all_vertex_colors=True), dict(export_vertex_color='ACTIVE'), {}):
        try:
            bpy.ops.export_scene.gltf(**kw, **extra)
            return
        except TypeError:
            continue
    raise RuntimeError("GLB export failed: " + path)


def main():
    a = sys.argv[sys.argv.index("--") + 1:]
    out = a[0]
    keys = units.KEYS
    flags = [x for x in a[1:] if x.startswith("--")]
    rest = [x for x in a[1:] if not x.startswith("--")]
    if rest:
        keys = rest[0].split(",")
    os.makedirs(out, exist_ok=True)
    if "--game-glb" in flags:
        if "--no-glb" in flags:
            raise ValueError("--game-glb and --no-glb cannot be combined")
        for key in keys:
            export_glb(key, os.path.join(out, key + ".glb"), game=True)
            print("EXPORTED", key, flush=True)
        return
    for key in keys:
        M = units.build(key)
        js = M.to_json()
        for att in ("seat", "rein"):                     # 坐骑的挂点（方块坐标）
            if hasattr(M, att):
                js[att] = list(getattr(M, att))
        if key in units.MOUNTS:
            js["mane_pivot"] = list(getattr(M, "mane_pivot", MANE_PIVOT))
        with open(os.path.join(out, key + ".json"), "w", encoding="utf-8") as handle:
            json.dump(js, handle, ensure_ascii=False, separators=(",", ":"))
        if "--data-only" in flags:
            print("EXPORTED", key, "voxel data", flush=True)
            continue
        clear()
        sc = scene_setup()
        _, root, obs = build_rig(key, with_outline=True)
        objs = list(obs.values())
        shot(sc, objs, 0.0, 12.0, os.path.join(out, key + "_front.png"))
        shot(sc, objs, 45.0, 12.0, os.path.join(out, key + "_q45.png"))
        shot(sc, objs, 180.0, 12.0, os.path.join(out, key + "_back.png"))
        if "--no-glb" not in flags:
            export_glb(key, os.path.join(out, key + ".glb"))
        print("EXPORTED", key, flush=True)
    if "--data-only" in flags:
        return
    # 游戏机位阵容：俯 50°，从斜后方看（玩家视角跟在队伍后面）
    clear()
    sc = scene_setup(res=1600)
    sc.render.resolution_y = 900
    sc.render.film_transparent = False
    allobs = []
    for i, key in enumerate(units.KEYS):
        _, root, obs = build_rig(key, with_outline=True)
        root.location = ((i - 1.5) * 1.1, 0, 0)
        allobs += list(obs.values())
    shot(sc, allobs, 25.0, 50.0, os.path.join(out, "lineup_game_front.png"), pad=-1.05)
    shot(sc, allobs, 160.0, 50.0, os.path.join(out, "lineup_game_back.png"), pad=-1.05)
    print("DONE", flush=True)


if __name__ == "__main__":
    main()
