from __future__ import annotations

import asyncio
import json
import os
from pathlib import Path
from typing import Any, Literal

from agents import Agent, Runner, function_tool
from pydantic import BaseModel, Field, model_validator


REPO_ROOT = Path(__file__).resolve().parents[1]
CATALOG_PATH = REPO_ROOT / "Recon" / "Resources" / "exercises.normalized.json"
KNOWLEDGE_PATH = REPO_ROOT / "data" / "knowledge" / "recon_knowledge.jsonl"


class PlanContext(BaseModel):
    """Immutable targets calculated by Recon's versioned Swift planning policy."""

    policyVersion: int
    goal: Literal["cut", "bulk"]
    experience: Literal["beginner", "intermediate", "advanced"]
    equipment: list[str]
    currentPhase: str
    calorieTarget: int
    proteinTargetGrams: int
    weeklyCalorieBudget: int
    targetWeeklyWeightChangePounds: float
    strengthDays: int
    sessionMinutes: int
    dailyStepTarget: int
    weeklyConditioningMinutes: int
    prescribedExerciseIds: list[str]
    evidence: dict[str, Any] = Field(default_factory=dict)
    allowedAdjustments: list[str] = Field(default_factory=list)
    safetyFlags: list[str] = Field(default_factory=list)


class CoachRequest(BaseModel):
    question: str
    planContext: PlanContext


class ExerciseOption(BaseModel):
    id: str
    name: str
    equipment: str
    primaryMuscles: list[str]
    reason: str


class CoachResponse(BaseModel):
    answer: str
    sourceIds: list[str]
    substitutions: list[ExerciseOption] = Field(default_factory=list)
    requiresProfessionalSupport: bool = False

    @model_validator(mode="after")
    def require_grounding(self) -> "CoachResponse":
        if not self.sourceIds:
            raise ValueError("Coaching output must cite at least one reviewed source ID")
        return self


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
    return [
        KnowledgeRecord.model_validate_json(line)
        for line in KNOWLEDGE_PATH.read_text().splitlines()
        if line.strip()
    ]


def normalize_equipment(equipment: str) -> str:
    if equipment in {"fullGym", "full gym", "barbell", "machine", "cable"}:
        return "fullGym"
    if equipment in {"dumbbells", "dumbbell", "kettlebell"}:
        return "dumbbells"
    return "bodyweight"


@function_tool
def search_exercises(
    query: str = "",
    equipment: str = "",
    muscle: str = "",
    exclude_ids: list[str] | None = None,
    limit: int = 8,
) -> list[dict[str, Any]]:
    """Find licensed alternatives. The caller may explain choices but cannot rewrite the plan."""
    query_lower = query.lower().strip()
    equipment_normalized = normalize_equipment(equipment) if equipment else ""
    muscle_lower = muscle.lower().strip()
    excluded = set(exclude_ids or [])
    matches: list[dict[str, Any]] = []
    for exercise in load_catalog():
        muscles = [m.lower() for m in exercise.get("primaryMuscles", []) + exercise.get("secondaryMuscles", [])]
        if exercise["id"] in excluded or exercise["category"] != "Strength":
            continue
        if query_lower and query_lower not in exercise["name"].lower():
            continue
        if equipment_normalized and equipment_normalized != exercise["equipment"]:
            continue
        if muscle_lower and not any(muscle_lower in m for m in muscles):
            continue
        matches.append({
            "id": exercise["id"],
            "name": exercise["name"],
            "equipment": exercise["equipment"],
            "primaryMuscles": exercise.get("primaryMuscles", []),
            "instructions": exercise.get("instructions", ""),
            "source": exercise.get("source", ""),
            "license": exercise.get("license", ""),
        })
    return matches[: max(1, min(limit, 12))]


@function_tool
def search_training_knowledge(
    query: str = "",
    goal: str = "any",
    experience: str = "any",
    limit: int = 8,
) -> list[dict[str, Any]]:
    """Search only reviewed coaching claims with provenance."""
    terms = [term for term in query.lower().split() if term]
    scored: list[tuple[float, KnowledgeRecord]] = []
    for record in load_knowledge():
        if record.reviewStatus != "reviewed" or record.sourceId == "reddit_data_api_terms":
            continue
        if record.goal not in {"any", goal}:
            continue
        if experience != "any" and record.experienceLevel not in {"any", experience, "intermediate_advanced"}:
            continue
        haystack = f"{record.claim} {record.routinePattern} {record.evidenceType}".lower()
        score = record.confidence + sum(0.25 for term in terms if term in haystack)
        scored.append((score, record))
    scored.sort(key=lambda item: item[0], reverse=True)
    return [{
        "id": record.id,
        "claim": record.claim,
        "sourceId": record.sourceId,
        "sourceUrl": record.sourceUrl,
        "confidence": record.confidence,
    } for _, record in scored[: max(1, min(limit, 12))]]


def build_agent() -> Agent:
    instructions = (Path(__file__).parent / "docs" / "prompt.md").read_text()
    return Agent(
        name="Recon Coach",
        model=os.environ.get("OPENAI_MODEL", "gpt-4.1-mini"),
        instructions=instructions,
        tools=[search_exercises, search_training_knowledge],
        output_type=CoachResponse,
    )


async def coach(request: dict[str, Any]) -> CoachResponse:
    parsed = CoachRequest.model_validate(request)
    prompt = (
        "Answer the user's question using the immutable PLAN_CONTEXT. "
        "Search reviewed knowledge before explaining. Search exercises only when a substitution is requested. "
        "Never recalculate or replace any target.\n\n"
        f"QUESTION:\n{parsed.question}\n\nPLAN_CONTEXT:\n{parsed.planContext.model_dump_json(indent=2)}"
    )
    result = await Runner.run(build_agent(), prompt)
    return result.final_output


def coach_sync(request: dict[str, Any]) -> CoachResponse:
    return asyncio.run(coach(request))
