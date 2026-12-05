#!/usr/bin/env python3
"""Seed Recon's reviewed plan catalog into Supabase using the service role key."""

from __future__ import annotations

import json
import os
import urllib.request
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CATALOG = ROOT / "Recon" / "Resources" / "exercises.normalized.json"
CATALOG_VERSION = "2026.08.15-plan-v1"


def rows(include_ineligible: bool = False) -> list[dict]:
    records = json.loads(CATALOG.read_text())
    return [
        {
            "id": record["id"],
            "name": record["name"],
            "category": record["category"],
            "equipment": record["equipment"],
            "required_equipment": record.get("requiredEquipment", []),
            "difficulty": record.get("difficulty"),
            "movement_pattern": record.get("movementPattern"),
            "exercise_family": record.get("exerciseFamily"),
            "primary_muscles": record.get("primaryMuscles", []),
            "secondary_muscles": record.get("secondaryMuscles", []),
            "instructions": record.get("instructions", ""),
            "local_image_names": record.get("localImageNames", []),
            "source": record["source"],
            "license": record["license"],
            "attribution": record["attribution"],
            "plan_eligible": record.get("planEligible", False),
            "quality_score": record.get("qualityScore", 0),
            "review_status": record.get("reviewStatus", "unreviewed"),
            "catalog_version": CATALOG_VERSION,
        }
        for record in records
        if include_ineligible or (record.get("planEligible") and record.get("reviewStatus") == "reviewed")
    ]


def main() -> None:
    url = os.environ.get("SUPABASE_URL", "").rstrip("/")
    key = os.environ.get("SUPABASE_SERVICE_ROLE_KEY", "")
    if not url or not key:
        raise SystemExit("SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are required")

    catalog_rows = rows()
    for index in range(0, len(catalog_rows), 100):
        payload = json.dumps(catalog_rows[index:index + 100]).encode()
        request = urllib.request.Request(
            f"{url}/rest/v1/exercise_catalog?on_conflict=id",
            data=payload,
            method="POST",
            headers={
                "apikey": key,
                "authorization": f"Bearer {key}",
                "content-type": "application/json",
                "prefer": "resolution=merge-duplicates,return=minimal",
            },
        )
        with urllib.request.urlopen(request) as response:
            if response.status not in (200, 201, 204):
                raise RuntimeError(f"Catalog seed failed with HTTP {response.status}")
    print(f"Seeded {len(catalog_rows)} reviewed exercises for {CATALOG_VERSION}")


if __name__ == "__main__":
    main()
