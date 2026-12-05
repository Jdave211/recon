#!/usr/bin/env python3
"""Add deterministic planning metadata to Recon's normalized exercise catalog."""

from __future__ import annotations

import json
import re
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CATALOG = ROOT / "Recon" / "Resources" / "exercises.normalized.json"

EXCLUDED_TERMS = {
    "behind the neck",
    "neck bridge",
    "olympic",
    "snatch",
    "clean and jerk",
    "muscle up",
    "one-arm overhead kettlebell squat",
    "plyometric",
    "jump squat",
    "box jump",
    "calf raise on a dumbbell",
    "scapular pull up",
}


def normalized(value: str) -> str:
    return re.sub(r"[^a-z0-9]+", " ", value.lower()).strip()


def movement_pattern(exercise: dict) -> str | None:
    name = normalized(exercise["name"])
    muscles = set(exercise.get("primaryMuscles", []))

    if exercise["id"] in {"Side_Lateral_Raise", "Seated_Side_Lateral_Raise"}:
        return "shoulderAbduction"
    if exercise["id"] in {"Seated_Bent-Over_Rear_Delt_Raise", "Reverse_Flyes", "Cable_Rear_Delt_Fly", "Face_Pull"}:
        return "rearDelt"
    if exercise["id"] in {"Calf-Machine_Shoulder_Shrug", "Smith_Machine_Reverse_Calf_Raises"}:
        return None
    if "calf" in name or "toe raise" in name:
        return "calfRaise"
    if muscles & {"abdominals"} or any(term in name for term in ("plank", "crunch", "sit up", "rollout", "pallof")):
        return "core"
    if muscles & {"biceps", "triceps", "forearms"} and not muscles & {"chest", "back", "lats", "shoulders"}:
        return "armAccessory"
    if any(term in name for term in ("leg curl", "hamstring curl", "glute ham raise")):
        return "kneeFlexion"
    if any(term in name for term in ("split squat", "lunge", "step up", "pistol squat")):
        return "singleLeg"
    if any(term in name for term in ("deadlift", "romanian", "stiff leg", "good morning", "hip thrust", "glute bridge", "pull through")):
        return "hinge"
    if any(term in name for term in ("squat", "leg press", "hack squat")):
        return "squat"
    if any(term in name for term in ("pulldown", "pull up", "pullup", "chin up", "chinup")):
        return "verticalPull"
    if any(term in name for term in ("overhead press", "military press", "shoulder press", "arnold press")):
        return "verticalPush"
    if "row" in name and muscles & {"middle back", "lats", "traps"}:
        return "horizontalPull"
    if muscles & {"chest"} and any(term in name for term in ("press", "push up", "pushup", "dip", "fly")):
        return "horizontalPush"
    return None


def family(exercise: dict, pattern: str | None) -> str | None:
    if pattern is None:
        return None
    name = normalized(exercise["name"])
    anchors = {
        "horizontalPush": ("bench press", "push up", "dip", "fly", "chest press"),
        "horizontalPull": ("cable row", "dumbbell row", "barbell row", "inverted row", "machine row", "row"),
        "verticalPush": ("shoulder press", "military press", "overhead press", "arnold press"),
        "verticalPull": ("pulldown", "pull up", "chin up"),
        "squat": ("back squat", "front squat", "goblet squat", "leg press", "hack squat", "squat"),
        "hinge": ("romanian deadlift", "trap bar deadlift", "deadlift", "good morning", "hip thrust", "glute bridge"),
        "singleLeg": ("split squat", "lunge", "step up", "pistol squat"),
        "kneeFlexion": ("leg curl", "glute ham raise"),
        "calfRaise": ("calf raise",),
        "core": ("plank", "cable crunch", "crunch", "sit up", "pallof", "rollout"),
        "shoulderAbduction": ("lateral raise",),
        "rearDelt": ("rear delt", "reverse fly", "face pull"),
        "armAccessory": ("curl", "triceps extension", "pushdown", "skull crusher"),
    }
    return next((anchor.replace(" ", "-") for anchor in anchors[pattern] if anchor in name), pattern)


def enrich(exercise: dict) -> dict:
    pattern = movement_pattern(exercise)
    name = normalized(exercise["name"])
    difficulty = (exercise.get("difficulty") or "").lower()
    is_strength = exercise.get("category") == "Strength"
    excluded = any(term in name for term in EXCLUDED_TERMS)
    eligible = bool(
        is_strength
        and pattern
        and not excluded
        and exercise.get("localImageNames")
        and difficulty in {"beginner", "intermediate", "expert"}
    )
    score = 0.35
    if pattern:
        score += 0.25
    if exercise.get("mechanic") == "compound":
        score += 0.15
    if difficulty in {"beginner", "intermediate"}:
        score += 0.1
    if len(exercise.get("instructions", "")) >= 120:
        score += 0.1
    if len(exercise.get("localImageNames", [])) >= 2:
        score += 0.05
    if excluded:
        score = min(score, 0.3)

    exercise["movementPattern"] = pattern
    exercise["exerciseFamily"] = family(exercise, pattern)
    exercise["planEligible"] = eligible
    exercise["qualityScore"] = round(min(score, 1.0), 2)
    exercise["reviewStatus"] = "reviewed" if eligible else ("rejected" if excluded else "unreviewed")
    return exercise


def main() -> None:
    records = json.loads(CATALOG.read_text())
    enriched = [enrich(record) for record in records]
    CATALOG.write_text(json.dumps(enriched, indent=2, sort_keys=True) + "\n")
    eligible = [record for record in enriched if record["planEligible"]]
    counts: dict[str, int] = {}
    for record in eligible:
        counts[record["movementPattern"]] = counts.get(record["movementPattern"], 0) + 1
    print(json.dumps({"total": len(enriched), "planEligible": len(eligible), "patterns": counts}, indent=2))


if __name__ == "__main__":
    main()
