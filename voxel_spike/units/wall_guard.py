# -*- coding: utf-8 -*-
"""城头守卒（红方）：朱红短袍、朱漆窄檐圆盔、金盔顶、白缨，右手单刀、左臂圆盾。"""
from soldier import build_soldier

KEY = "wall_guard"
LABEL = "守卒"
PAL = dict(robe="#BE4636", robe_d="#8E2F27", robe_hi="#DC6A58", inner="#EDE6D6", belt="#2E2420", buckle="#C8A050",
           bracer="#4A3A30", wrap="#D8CAA8", wrap_d="#B8A884", boot="#2B2522", hair="#2A2220",
           cap="#9A2E26", cap_hi="#BC4434", cap_d="#7A221C", brim="#3A2A26", plume="#F0E2C0", eye="#2B2B3A", mouth="#B8605E",
           shield_paint="#8E2F27")


def build():
    return build_soldier(KEY, PAL, helmet="brim")
