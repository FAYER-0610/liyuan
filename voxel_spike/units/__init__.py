# -*- coding: utf-8 -*-
"""《砾垣》体素兵种：一个兵种一个文件，只用 voxkit 和 gear 里的积木。build() -> voxkit.Model。"""
import importlib
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

KEYS = ["hero", "infantry", "wall_guard", "commander", "shield_spear", "crossbow", "light_cav", "fire_archer"]
MOUNTS = ["horse", "steppe_pony"]            # 坐骑：部件父子关系写在 Model.parents，骑乘挂点 Model.seat / Model.rein

# 导出时每个部件挂在谁下面（其余挂在根节点）
PARENT = {"hairback": "head", "tailL": "head", "tailR": "head", "face_open": "head", "face_tight": "head",
          "face_happy": "head", "armA": "body", "armB": "body", "tail": "body", "weapon": "armB", "shield": "armA"}

# 部件的静止姿态旋转（绕枢轴，度，XYZ 欧拉，Blender Z 向上坐标）
REST_ROT = {"shield": (0.0, 0.0, -45.0)}


def build(key):
    return importlib.import_module(key).build()
