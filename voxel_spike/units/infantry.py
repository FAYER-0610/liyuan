# -*- coding: utf-8 -*-
"""刀盾手（蓝方）：靛蓝短袍、铁帽配靛色抹额、绑腿黑靴，右手单刀、左臂圆盾。"""
from soldier import build_soldier

KEY = "infantry"
LABEL = "刀盾手"
PAL = dict(robe="#3F63A6", robe_d="#2B4679", robe_hi="#5C80C2", inner="#EDE6D6", belt="#3A2A22", buckle="#C8A050",
           bracer="#6B4A33", wrap="#D8CAA8", wrap_d="#B8A884", boot="#2B2522", hair="#2A2220",
           cap="#4C5A78", cap_hi="#6C7C9C", band="#2F4E86", eye="#2B2B3A", mouth="#B8605E",
           shield_paint="#2F4E86")


def build():
    return build_soldier(KEY, PAL, helmet="cap")
