#!/usr/bin/env python3
"""Compare tools/liturgy.py against romcal's US calendar, day by day.

Usage: compare_romcal.py reference.json   (reference.json from tools/romcal/dump.mjs)
Exits non-zero on any difference not listed in KNOWN_ROMCAL_ERRORS.
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import liturgy as L  # noqa: E402

# Days where romcal is wrong and liturgy.py is right. Each entry: date -> reason.
KNOWN_ROMCAL_ERRORS = {
    "2028-06-24": "romcal lets the Immaculate Heart memorial override the Nativity of St. John the Baptist "
                  "(a solemnity); the memorial is impeded that year.",
    "2033-06-23": "Nativity of St. John the Baptist collides with the Sacred Heart on Jun 24; it is "
                  "anticipated to Jun 23 (as in 2022). romcal drops it.",
    "2030-06-29": "romcal lets the Immaculate Heart memorial override the solemnity of Sts. Peter and Paul.",
}

# US rules romcal does not implement (USCCB complementary norms on holy days):
# Jan 1, Aug 15 and Nov 1 are not days of obligation on a Saturday or Monday, and the
# obligation of the Immaculate Conception does not move with it to Monday Dec 9.
ABROGATED = {"mary_mother_of_god", "assumption_of_the_blessed_virgin_mary", "all_saints"}


def expected_obligation_difference(d, date):
    wd = L.sun0(L.dt.date.fromisoformat(date))
    if d["key"] in ABROGATED and wd in (1, 6):
        return True
    return d["key"] == "immaculate_conception_of_the_blessed_virgin_mary" and date.endswith("-12-09")

# romcal keys that are only names for ordinary days of a season (no celebration).
PLAIN_PREFIXES = ("advent_", "christmas_time_", "ordinary_time_", "lent_", "easter_time_",
                  "holy_monday", "holy_tuesday", "holy_wednesday", "sunday_of_the_word_of_god")
PLAIN_KEYS = {"monday_after_epiphany", "tuesday_after_epiphany", "wednesday_after_epiphany",
              "thursday_after_epiphany", "friday_after_epiphany", "saturday_after_epiphany",
              "thursday_after_ash_wednesday", "friday_after_ash_wednesday",
              "saturday_after_ash_wednesday"}
EASTER_OCTAVE = {"easter_monday", "easter_tuesday", "easter_wednesday", "easter_thursday",
                 "easter_friday", "easter_saturday"}
ROMCAL_ALIASES = {"advent_3_sunday": "gaudete_sunday", "lent_4_sunday": "laetare_sunday"}


def romcal_key(r):
    k = r["key"]
    if k in ROMCAL_ALIASES:
        return ROMCAL_ALIASES[k]
    if k in EASTER_OCTAVE:
        return "easter_octave"
    if k.startswith("christmas_octave_day_"):
        return "christmas_octave"
    if k in PLAIN_KEYS or k.startswith(PLAIN_PREFIXES):
        return None
    return k


def main():
    ref = json.load(open(sys.argv[1]))
    ref.pop("_fields", None)
    problems = []
    for d in L.calendar():
        date = d["date"]
        r = ref.get(date)
        if r is None:
            problems.append(f"{date}: missing from romcal reference")
            continue
        diffs = []
        mine_key = d["key"]
        theirs = romcal_key(r)
        if mine_key == "day_of_prayer_for_the_legal_protection_of_unborn_children":
            if not any(o.startswith(mine_key) for o in r["others"]):
                diffs.append("unborn day of prayer not in romcal's optional list")
        elif mine_key != theirs:
            diffs.append(f"celebration {mine_key} vs romcal {r['key']}")
        if d["opt"] and not any(o.split(":")[0] == d["opt"] for o in r["others"]):
            diffs.append(f"optional memorial {d['opt']} not in romcal's list {r['others']}")
        seasons = r["seasons"]
        if L.SEASON_NAMES[d["season"]] not in seasons:
            diffs.append(f"season {L.SEASON_NAMES[d['season']]} vs {seasons}")
        if d["season"] in (L.ADVENT, L.ORDINARY, L.LENT, L.EASTER) and d["week"] != r["week"]:
            diffs.append(f"week {d['week']} vs {r['week']}")
        colors = r["colors"] or []
        if colors and L.COLOR_NAMES[d["color"]] not in colors:
            diffs.append(f"color {L.COLOR_NAMES[d['color']]} vs {colors}")
        if r["sunday"] != "YEAR_" + d["sunday_cycle"] or r["weekday"] != f"YEAR_{d['weekday_cycle']}":
            diffs.append(f"cycle {d['sunday_cycle']}/{d['weekday_cycle']} vs {r['sunday']}/{r['weekday']}")
        if r.get("psalter") and r["psalter"] != f"WEEK_{d['psalter']}":
            diffs.append(f"psalter week {d['psalter']} vs {r['psalter']}")
        is_sunday = L.sun0(L.dt.date.fromisoformat(date)) == 0
        if not is_sunday and bool(d["flags"] & L.OBLIGATION) != bool(r["obligation"]) \
                and not expected_obligation_difference(d, date):
            diffs.append(f"obligation {bool(d['flags'] & L.OBLIGATION)} vs {r['obligation']}")
        if diffs and date not in KNOWN_ROMCAL_ERRORS:
            problems.append(f"{date} ({r['name']}): " + "; ".join(diffs))
    for p in problems:
        print(p)
    print(f"{len(problems)} unexplained differences; {len(KNOWN_ROMCAL_ERRORS)} known romcal errors skipped.")
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()
