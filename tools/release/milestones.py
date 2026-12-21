"""Synchronize #52 using the authenticated GitHub CLI. Dry run by default."""
import argparse
import json
import subprocess

REPO = "krisstoof/nations-at-play"
PLAN = [
    ("M2", "v0.1.0", "Polska", [15,16,17,18,19,20,21,53], "2026-12-17"),
    ("M2.1", "v0.1.1", "Skutki decyzji i tempo gry", list(range(77, 85)), None),
    ("M2.2", "v0.1.2", "Menu, zapisy i ustawienia", [117, 118, 119, 120, 85, 86, 87], None),
    ("M2.3", "v0.1.3", "Grywalność Polski", [107, 121, 108, 109, 110, 111, 112], None),
    ("M3", "v0.2.0", "Europa", [22,23,24,25,26,27,28,54,88,104,105,106], "2026-12-23"),
    ("M3.1", "v0.2.1", "Pierwsza kadencja", list(range(128, 140)), None),
    ("M4", "v0.3.0", "Gospodarka i przemysł", list(range(55,61)), "2027-01-08"),
    ("M5", "v0.4.0", "Ludność i miasta", [61], None),
    ("M6", "v0.5.0", "Polityka", [62], None),
    ("M7", "v0.6.0", "Handel i dyplomacja", [63], None),
    ("M8", "v0.7.0", "Konflikty i pokój", [64], None),
    ("M9", "v0.8.0", "AI", [65], None),
    ("M10", "v0.9.0", "Interfejs i historia", [66], None),
    ("M11", "v0.10.0-beta.1", "Glob", [67], None),
    ("M12", "v1.0.0", "RC i premiera", [68], None),
]


PREVIOUS_DATES = {"M2": "2026-12-23", "M3": "2027-02-26", "M4": None}


def api(path, method="GET", **fields):
    cmd = ["gh", "api", f"repos/{REPO}/{path}", "--method", method]
    if fields:
        cmd.extend(["--input", "-"])
    return json.loads(subprocess.check_output(
        cmd, text=True, input=json.dumps(fields) if fields else None))


def sync(apply=False):
    found = api("milestones?state=all&per_page=100")
    if len(found) == 100:
        raise RuntimeError("Review pagination before making changes")
    conflicts = []
    for phase, version, name, ids, date in PLAN:
        title = f"{phase} · {version} — {name}"
        matches = [m for m in found if m["title"].split(" ")[0] == phase
                   or version in m["title"].split()]
        if len(matches) == 1 and phase == "M2" and matches[0]["state"] == "closed":
            print("Preserving completed M2")
            continue
        if len(matches) > 1 or (matches and matches[0]["state"] != "open"):
            conflicts.append(title)
            continue
        target = matches[0] if matches else None
        if target and date and phase in PREVIOUS_DATES:
            current_date = (target.get("due_on") or "")[:10] or None
            if target["title"] == title and current_date == PREVIOUS_DATES[phase]:
                print(f"Review date {title}: {current_date} -> {date}")
                if apply:
                    result = api(f"milestones/{target['number']}", "PATCH",
                                 title=title, due_on=date + "T12:00:00Z")
                    if (result.get("due_on") or "")[:10] != date:
                        raise RuntimeError(f"Date update failed for {title}")
            elif current_date != date:
                print(f"Preserving custom date for {title}: {current_date}")
        if not target:
            print("Create", title)
            if apply:
                meta = {"description": f"Plan #52. {name}. Data oznacza przegląd gotowości."}
                if date:
                    meta["due_on"] = date + "T12:00:00Z"
                target = api("milestones", "POST", title=title, **meta)
        for number in ids:
            issue = api(f"issues/{number}")
            if "pull_request" in issue or not issue["title"].startswith(f"[{phase}]"):
                conflicts.append(number)
                continue
            current = issue["milestone"]
            if current:
                if not target or current["number"] != target["number"]:
                    conflicts.append(number)
                continue
            print(f"Assign #{number} -> {title}")
            if apply:
                saved = api(f"issues/{number}", "PATCH", milestone=target["number"])
                if saved["milestone"]["number"] != target["number"]:
                    raise RuntimeError(f"Assignment failed for {number}")
    if conflicts:
        raise SystemExit(f"Review manually, no reassignment performed for {conflicts}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--apply", action="store_true")
    sync(parser.parse_args().apply)
