#!/usr/bin/env python3
"""Check that resources/liturgy/liturgy.xml decodes (the way source/Liturgy.mc does)
back to exactly what tools/liturgy.py computes, for every day."""
import datetime as dt
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import liturgy as L  # noqa: E402

xml = open(os.path.join(L.ROOT, "resources", "liturgy", "liturgy.xml")).read()
strs = dict(re.findall(r'<string id="(\w+)">([^<]*)</string>', xml))
names = strs["LitNames"].replace("&amp;", "&")
opt_names = strs["LitOptNames"].replace("&amp;", "&")


def b64(c):  # mirrors Liturgy.b64
    if 65 <= c <= 90:
        return c - 65
    if 97 <= c <= 122:
        return c - 71
    if 48 <= c <= 57:
        return c + 4
    return 62 if c == 43 else 63


def name_at(i, names=names):  # mirrors Liturgy.nameAt
    rest = names
    for _ in range(i):
        rest = rest[rest.find("|") + 1:]
    end = rest.find("|")
    return rest if end < 0 else rest[:end]


CUMULATIVE = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334]
bad = 0
days = L.calendar()
for d in days:
    date = dt.date.fromisoformat(d["date"])
    leap = date.year % 4 == 0 and (date.year % 100 != 0 or date.year % 400 == 0)
    doy = CUMULATIVE[date.month - 1] + date.day - 1 + (1 if date.month > 2 and leap else 0)
    v = 0
    code = strs[f"Lit{date.year}"][doy * 10:doy * 10 + 10]
    for ch in code[:5]:
        v = (v << 6) | b64(ord(ch))
    o = (b64(ord(code[5])) << 6) | b64(ord(code[6]))
    w = (b64(ord(code[7])) << 12) | (b64(ord(code[8])) << 6) | b64(ord(code[9]))
    got = (name_at(v & 255) if v & 255 else "", (v >> 8) & 7, (v >> 11) & 63, (v >> 17) & 7,
           (v >> 20) & 7, "ABC"[(v >> 23) & 3], ((v >> 25) & 1) + 1, name_at(o, opt_names) if o else "",
           name_at(w & 255) if w & 255 else "", (w >> 8) & 63, ((w >> 14) & 3) + 1)
    want = (L.display_name(d["key"]), d["season"], d["week"], d["color"], d["flags"],
            d["sunday_cycle"], d["weekday_cycle"], L.opt_name(d["opt"]),
            L.display_name(d["next"]), d["next_days"], d["psalter"])
    if got != want:
        bad += 1
        print(d["date"], "decoded", got, "expected", want)
print(f"{len(days) - bad}/{len(days)} days decode correctly.")
sys.exit(1 if bad else 0)
