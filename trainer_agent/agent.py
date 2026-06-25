from __future__ import annotations

import asyncio
import json
import os
from pathlib import Path
from typing import Any, Literal

from agents import Agent, Runner, function_tool
from pydantic import BaseModel, Field


REPO_ROOT = Path(__file__).resolve().parents[1]
CATALOG_PATH = REPO_ROOT / "Recon" / "Resources" / "exercises.normalized.json"
KNOWLEDGE_PATH = REPO_ROOT / "data" / "knowledge" / "recon_knowledge.jsonl"


class UserProfile(BaseModel):
    goal: Literal["cut", "bulk"]
    age: int
    sex: Literal["male", "female"]
    heightInches: float
    weightPounds: float
    targetWeightPounds: float | None = None
    desiredTimelineWeeks: int | None = None
    activityLevel: Literal["sedentary", "light", "moderate", "active", "veryActive"]
    experience: Literal["beginner", "intermediate", "advanced"]
    equipment: list[str]
    trainingDays: list[str]
    wantsCardio: bool = True
    constraints: list[str] = Field(default_factory=list)
    recentSignals: dict[str, Any] = Field(default_factory=dict)


class ExercisePick(BaseModel):
    id: str
    name: str
    category: str
    equipment: str
    primaryMuscles: list[str]
    image: str | None = None


class WorkoutBlock(BaseModel):
    day: str
    focus: str
    exercises: list[ExercisePick]
    prescription: list[str]
    cardioOrSteps: str | None = None
    coachNote: str


class TrainerPlan(BaseModel):
    goal: Literal["cut", "bulk"]
    summary: str
    weeklyStructure: list[WorkoutBlock]
    progressionRule: str
    adjustmentLogic: str
    safetyFlags: list[str]
    sourceIds: list[str] = Field(default_factory=list)


class KnowledgeRecord(BaseModel):
    id: str
    claim: str
    goal: str
    experienceLevel: str
    equipment: str
    routinePattern: str
    evidenceType: str
    sourceUrl: str
    sourceId: str
    license: str
    confidence: float
    reviewStatus: str


def load_catalog() -> list[dict[str, Any]]:
    return json.loads(CATALOG_PATH.read_text())


def load_knowledge() -> list[KnowledgeRecord]:
    if not KNOWLEDGE_PATH.exists():
        return []
    records: list[KnowledgeRecord] = []
    for line in KNOWLEDGE_PATH.read_text().splitlines():
        if line.strip():
            records.append(KnowledgeRecord.model_validate_json(line))
    return records


def activity_multiplier(level: str) -> float:
    return {
        "sedentary": 1.2,
        "light": 1.375,
        "moderate": 1.55,
        "active": 1.725,
        "veryActive": 1.9,
    }[level]


def normalize_equipment(equipment: str) -> str:
    if equipment in {"fullGym", "full gym", "barbell", "machine", "cable"}:
        return "fullGym"
    if equipment in {"dumbbells", "dumbbell", "kettlebell"}:
        return "dumbbells"
    return "bodyweight"


@function_tool
def calculate_targets(profile_json: str) -> dict[str, int]:
    """Calculate deterministic calorie and macro targets for the profile."""
    profile = UserProfile.model_validate_json(profile_json)
    weight_kg = profile.weightPounds * 0.45359237
    height_cm = profile.heightInches * 2.54
    sex_adjustment = 5 if profile.sex == "male" else -161
    bmr = 10 * weight_kg + 6.25 * height_cm - 5 * profile.age + sex_adjustment
    maintenance = round(bmr * activity_multiplier(profile.activityLevel))
    target_weight = profile.targetWeightPounds or (profile.weightPounds * (0.9 if profile.goal == "cut" else 1.08))
    total_change = target_weight - profile.weightPounds
    default_rate = -min(max(profile.weightPounds * 0.007, 0.5), 1.75) if profile.goal == "cut" else min(max(profile.weightPounds * 0.003, 0.25), 0.9)
    recommended_weeks = max(1, round(abs(total_change / default_rate))) if abs(default_rate) > 0 else 1
    requested_weeks = profile.desiredTimelineWeeks or recommended_weeks
    requested_rate = total_change / max(requested_weeks, 1)
    safe_max = -min(max(profile.weightPounds * 0.0125, 1.0), 2.25) if profile.goal == "cut" else min(max(profile.weightPounds * 0.0045, 0.4), 1.25)
    unsafe = abs(requested_rate) > abs(safe_max)
    active_rate = safe_max if unsafe else requested_rate
    calories = round(maintenance + active_rate * 3500 / 7)
    if profile.goal == "cut":
        calories = max(calories, max(1300 if profile.sex == "female" else 1600, round(maintenance * 0.7)))
    else:
        calories = min(calories, maintenance + 650)
    protein = round(profile.weightPounds * (1.0 if profile.goal == "cut" else 0.9))
    fat = max(40, round((calories * 0.25) / 9))
    carbs = max(0, round((calories - protein * 4 - fat * 9) / 4))
    return {
        "maintenanceCalories": maintenance,
        "calories": calories,
        "protein": protein,
        "carbs": carbs,
        "fat": fat,
        "recommendedWeeks": recommended_weeks,
        "effectiveWeeks": max(1, round(abs(total_change / active_rate))) if abs(active_rate) > 0 else 1,
        "unsafeTimeline": int(unsafe),
    }


@function_tool
def search_exercises(
    query: str = "",
    category: str = "",
    equipment: str = "",
    muscle: str = "",
    limit: int = 12,
) -> list[dict[str, Any]]:
    """Search the local licensed exercise catalog by name, category, equipment, or muscle."""
    catalog = load_catalog()
    query_lower = query.lower().strip()
    category_lower = category.lower().strip()
    equipment_normalized = normalize_equipment(equipment) if equipment else ""
    muscle_lower = muscle.lower().strip()

    matches: list[dict[str, Any]] = []
    for exercise in catalog:
        muscles = [m.lower() for m in exercise.get("primaryMuscles", []) + exercise.get("secondaryMuscles", [])]
        if query_lower and query_lower not in exercise["name"].lower():
            continue
        if category_lower and category_lower != exercise["category"].lower():
            continue
        if equipment_normalized and equipment_normalized != exercise["equipment"]:
            continue
        if muscle_lower and not any(muscle_lower in m for m in muscles):
            continue

        matches.append(
            {
                "id": exercise["id"],
                "name": exercise["name"],
                "category": exercise["category"],
                "equipment": exercise["equipment"],
                "primaryMuscles": exercise.get("primaryMuscles", []),
                "image": (exercise.get("localImageNames") or exercise.get("imageURLs") or [None])[0],
            }
        )

    return matches[: max(1, min(limit, 30))]


@function_tool
def catalog_summary() -> dict[str, Any]:
    """Return aggregate counts for the licensed exercise catalog."""
    catalog = load_catalog()
    categories: dict[str, int] = {}
    equipment: dict[str, int] = {}
    for exercise in catalog:
        categories[exercise["category"]] = categories.get(exercise["category"], 0) + 1
        equipment[exercise["equipment"]] = equipment.get(exercise["equipment"], 0) + 1
    return {"count": len(catalog), "categories": categories, "equipment": equipment}


@function_tool
def search_training_knowledge(query: str = "", goal: str = "any", experience: str = "any", limit: int = 6) -> list[dict[str, Any]]:
    """Search reviewed Recon coaching knowledge records with provenance and licenses."""
    terms = [term for term in query.lower().split() if term]
    goal = goal.strip() or "any"
    experience = experience.strip() or "any"

    scored: list[tuple[float, KnowledgeRecord]] = []
    for record in load_knowledge():
        if record.reviewStatus != "reviewed":
            continue
        if record.goal not in {"any", goal}:
            continue
        if experience != "any" and record.experienceLevel not in {"any", experience, "intermediate_advanced"}:
            continue
        haystack = f"{record.claim} {record.routinePattern} {record.evidenceType}".lower()
        score = record.confidence + sum(0.25 for term in terms if term in haystack)
        scored.append((score, record))

    scored.sort(key=lambda item: item[0], reverse=True)
    return [
        {
            "id": record.id,
            "claim": record.claim,
            "sourceId": record.sourceId,
            "sourceUrl": record.sourceUrl,
            "license": record.license,
            "confidence": record.confidence,
        }
        for _, record in scored[: max(1, min(limit, 12))]
    ]


def build_agent() -> Agent:
    instructions = (Path(__file__).parent / "docs" / "prompt.md").read_text()
    return Agent(
        name="Recon Trainer",
        model=os.environ.get("OPENAI_MODEL", "gpt-4.1-mini"),
        instructions=instructions,
        tools=[calculate_targets, search_exercises, catalog_summary, search_training_knowledge],
        output_type=TrainerPlan,
    )


async def create_plan(profile: dict[str, Any]) -> TrainerPlan:
    parsed = UserProfile.model_validate(profile)
    agent = build_agent()
    prompt = (
        "Create a week of training for this Recon user. "
        "Use catalog_summary first, calculate_targets with the USER_PROFILE_JSON string second, "
        "search_training_knowledge third, then search_exercises for movements. "
        "Return a plan that fits their days, equipment, target timeline, goal, experience, and recent signals.\n\n"
        f"USER_PROFILE_JSON:\n{parsed.model_dump_json(indent=2)}"
    )
    result = await Runner.run(agent, prompt)
    return result.final_output


def create_plan_sync(profile: dict[str, Any]) -> TrainerPlan:
    return asyncio.run(create_plan(profile))
