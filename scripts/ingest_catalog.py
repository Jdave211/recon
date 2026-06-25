#!/usr/bin/env python3
"""Normalize licensed fitness catalog sources into Recon seed JSON.

This is intentionally conservative: it records source metadata and writes only
normalized records whose upstream license is known. OpenClaw can run this as a
resumable job, and Playwright-based scraping should only be added for sources
whose terms allow reuse.
"""

from __future__ import annotations

import argparse
import json
import shutil
import subprocess
from pathlib import Path
from urllib.request import Request, urlopen


FREE_EXERCISE_DB_URL = "https://raw.githubusercontent.com/yuhonas/free-exercise-db/main/dist/exercises.json"
FREE_EXERCISE_IMAGE_BASE_URL = "https://raw.githubusercontent.com/yuhonas/free-exercise-db/main/exercises/"
FREE_EXERCISE_DB_REPO = "https://github.com/yuhonas/free-exercise-db.git"


def fetch_json(url: str) -> list[dict]:
    request = Request(url, headers={"User-Agent": "ReconCatalogImporter/1.0"})
    with urlopen(request, timeout=60) as response:
        return json.loads(response.read().decode("utf-8"))


def write_json(path: Path, records: list[dict]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(records, indent=2, sort_keys=True) + "\n")


def normalize_seed(source_path: Path, output_path: Path) -> int:
    raw_records = json.loads(source_path.read_text())
    normalized = normalize_records(raw_records, source_name="Recon seed", license_name="Project seed")
    write_json(output_path, normalized)
    return len(normalized)


def normalize_free_exercise_db(raw_records: list[dict], output_path: Path, image_output_dir: Path | None = None) -> int:
    normalized = normalize_records(
        raw_records,
        source_name="free-exercise-db",
        license_name="Unlicense",
        local_image_root=image_output_dir.name if image_output_dir else None,
    )
    write_json(output_path, normalized)
    return len(normalized)


def normalize_records(
    raw_records: list[dict],
    source_name: str,
    license_name: str,
    local_image_root: str | None = None,
) -> list[dict]:
    normalized = []

    for record in raw_records:
        record_id = record.get("id") or slugify(record.get("name", "exercise"))
        images = record.get("images") or []
        local_images = [f"{local_image_root}/{image}" for image in images] if local_image_root else []
        normalized.append(
            {
                "id": record_id,
                "name": record.get("name", record_id.replace("_", " ")),
                "category": normalize_category(record.get("category")),
                "equipment": normalize_equipment(record.get("equipment")),
                "difficulty": record.get("level"),
                "force": record.get("force"),
                "mechanic": record.get("mechanic"),
                "primaryMuscles": record.get("primaryMuscles", []),
                "secondaryMuscles": record.get("secondaryMuscles", []),
                "instructions": normalize_instructions(record.get("instructions")),
                "imageURLs": [
                    image if str(image).startswith("http") else f"{FREE_EXERCISE_IMAGE_BASE_URL}{image}"
                    for image in images
                ],
                "localImageNames": local_images,
                "mediaName": record.get("mediaName") or (images[0] if images else None),
                "source": source_name,
                "license": license_name,
                "attribution": record.get("attribution") or f"{source_name} ({license_name})",
            }
        )

    return normalized


def clone_or_update_free_exercise_db(cache_dir: Path) -> Path:
    repo_dir = cache_dir / "free-exercise-db"
    if (repo_dir / ".git").exists():
        subprocess.run(["git", "-C", str(repo_dir), "fetch", "--depth", "1", "origin", "main"], check=True)
        subprocess.run(["git", "-C", str(repo_dir), "checkout", "--force", "FETCH_HEAD"], check=True)
    else:
        cache_dir.mkdir(parents=True, exist_ok=True)
        subprocess.run(["git", "clone", "--depth", "1", FREE_EXERCISE_DB_REPO, str(repo_dir)], check=True)
    return repo_dir


def copy_free_exercise_images(repo_dir: Path, raw_records: list[dict], output_dir: Path) -> int:
    if output_dir.exists():
        shutil.rmtree(output_dir)
    output_dir.mkdir(parents=True, exist_ok=True)

    copied = 0
    source_root = repo_dir / "exercises"
    for record in raw_records:
        for image in record.get("images") or []:
            source = source_root / image
            destination = output_dir / image
            if not source.exists():
                continue
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, destination)
            copied += 1
    return copied


def normalize_instructions(value: object) -> str:
    if isinstance(value, list):
        return "\n".join(str(item).strip() for item in value if str(item).strip())
    return str(value or "").strip()


def normalize_category(value: object) -> str:
    category = str(value or "strength").strip().lower()
    if category in {"cardio", "plyometrics"}:
        return "Cardio"
    if category in {"stretching", "mobility"}:
        return "Mobility"
    if category in {"strongman", "powerlifting", "olympic weightlifting", "strength"}:
        return "Strength"
    return category.title()


def normalize_equipment(value: object) -> str:
    equipment = str(value or "body only").strip().lower()
    if equipment in {"body only", "none"}:
        return "bodyweight"
    if "dumbbell" in equipment or "kettlebell" in equipment:
        return "dumbbells"
    if equipment in {"other", "medicine ball", "exercise ball", "foam roll"}:
        return "bodyweight"
    if equipment in {"bodyweight"}:
        return "bodyweight"
    return "fullGym"


def slugify(value: str) -> str:
    return "".join(character if character.isalnum() else "-" for character in value.lower()).strip("-")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", default="data/catalog/exercises.seed.json")
    parser.add_argument("--output", default="Recon/Resources/exercises.normalized.json")
    parser.add_argument("--provider", choices=["seed", "free-exercise-db"], default="free-exercise-db")
    parser.add_argument("--raw-output", default="data/catalog/free-exercise-db.raw.json")
    parser.add_argument("--cache-dir", default="data/catalog/cache")
    parser.add_argument("--image-output-dir", default="Recon/Resources/ExerciseImages")
    parser.add_argument("--download-images", action="store_true")
    args = parser.parse_args()

    if args.provider == "free-exercise-db":
        repo_dir = clone_or_update_free_exercise_db(Path(args.cache_dir))
        records_path = repo_dir / "dist" / "exercises.json"
        records = json.loads(records_path.read_text()) if records_path.exists() else fetch_json(FREE_EXERCISE_DB_URL)
        write_json(Path(args.raw_output), records)
        copied_images = 0
        image_output_dir = Path(args.image_output_dir)
        if args.download_images:
            copied_images = copy_free_exercise_images(repo_dir, records, image_output_dir)
        count = normalize_free_exercise_db(
            records,
            Path(args.output),
            image_output_dir=image_output_dir if args.download_images else None,
        )
    else:
        copied_images = 0
        count = normalize_seed(Path(args.source), Path(args.output))

    print(f"normalized {count} exercises -> {args.output}")
    if copied_images:
        print(f"copied {copied_images} images -> {args.image_output_dir}")


if __name__ == "__main__":
    main()
