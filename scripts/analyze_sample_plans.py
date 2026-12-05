#!/usr/bin/env python3
"""Audit real sample output using the current catalog, with no network or user writes."""
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
catalog = {x['id']: x for x in json.loads((ROOT/'Recon/Resources/exercises.normalized.json').read_text())}
results = []
for arg in sys.argv[1:]:
    folder = Path(arg)
    read = lambda name: json.loads((folder/name).read_text())
    profile = read('profile-and-nutrition.json')
    sample, nutrition = profile['sample'], profile['nutrition']
    program, weeks, rendered = read('program.json'), read('weekly-prescriptions.json'), read('rendered-weekly-prescriptions.json')
    evidence = read('run-evidence.json')
    assert evidence['handlerStatus'] == 200 and evidence['providerStatus'] == 200 and not evidence['diagnostics']
    assert len(weeks) == len(rendered) == program['durationWeeks'] == nutrition['effectiveWeeks'] == sample['resolvedWeeks']
    equipment = set(sample['equipment'])
    available = ({'dumbbells', 'bench'} if 'dumbbells' in equipment else set()) | ({'bar', 'bands', 'bench'} if 'bodyweight' in equipment else set())
    maximum_minutes, prescriptions = 0, 0
    trajectory = {}
    for week_index, week in enumerate(weeks):
        assert len(week) == sample['trainingDays'], (folder.name, 'requested training days', sample['trainingDays'], 'generated', len(week))
        for session_index, session in enumerate(week):
            ids = [e['catalogExerciseID'] for e in session['exercises']]
            assert len(set(ids)) == len(ids), (folder.name, 'duplicate session exercise')
            total = 5
            for index, exercise in enumerate(session['exercises']):
                rendered_exercise = rendered[week_index][session_index][index]
                prescriptions += 1
                assert exercise['minimumReps'] == exercise['maximumReps']
                assert exercise['restSeconds'] in [90, 120, 180]
                total += rendered_exercise['estimatedMinutes']
                assert rendered_exercise['workingLoadPounds'] >= 0
                assert exercise['selectionReason'].rstrip().endswith(('.', '!', '?'))
                for exercise_id in [exercise['catalogExerciseID']] + exercise['substitutionIDs']:
                    item = catalog[exercise_id]
                    assert item['planEligible'], (folder.name, 'unreviewed', exercise_id)
                    if 'fullGym' not in equipment:
                        assert item['equipment'] == 'bodyweight' or item['equipment'] in equipment
                        assert set(item.get('requiredEquipment', [])) <= available, (folder.name, 'equipment', exercise_id)
                    load = exercise['startingLoadsPounds'][exercise_id]
                    assert load >= 0
                    if item['equipment'] == 'bodyweight': assert load == 0
                trajectory.setdefault(exercise['slotID'], []).append((rendered_exercise['workingLoadPounds'], rendered_exercise['workingReps'], exercise['prescribedSets']))
            assert total <= sample['minutesPerSession'], (folder.name, 'duration', week_index + 1, total)
            maximum_minutes = max(maximum_minutes, total)
    assert any(len(set(values)) > 1 for values in trajectory.values()), (folder.name, 'static program')
    days = sample['trainingDays']
    mean = (nutrition['trainingDay']['calories']*days + nutrition['restDay']['calories']*(7-days))/7
    assert abs(mean - nutrition['average']['calories']) <= 1
    for kind in ['average', 'trainingDay', 'restDay']:
        macro = nutrition[kind]
        assert abs(macro['calories'] - (4*macro['proteinGrams'] + 4*macro['carbsGrams'] + 9*macro['fatGrams'])) <= 6
    if sample['goal'] == 'cut': assert nutrition['average']['calories'] < nutrition['maintenanceCalories']
    if sample['goal'] in ['bulk', 'buildMuscle']: assert nutrition['average']['calories'] > nutrition['maintenanceCalories']
    if sample['goal'] == 'liftHeavier': assert nutrition['average']['calories'] == nutrition['maintenanceCalories']
    result = {'sample': folder.name, 'weeks': len(weeks), 'prescriptionsChecked': prescriptions,
              'maxEstimatedSessionMinutes': maximum_minutes, 'budgetMinutes': sample['minutesPerSession'],
              'calories': nutrition['average']['calories'], 'proteinGrams': nutrition['average']['proteinGrams'],
              'changingSlots': sum(len(set(v)) > 1 for v in trajectory.values()), 'totalSlots': len(trajectory)}
    results.append(result)
print(json.dumps({'passed': len(results), 'results': results}, indent=2))
