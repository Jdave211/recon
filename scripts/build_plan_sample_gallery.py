#!/usr/bin/env python3
"""Package fictional, validated audit outputs for the Debug-only phone gallery."""
from pathlib import Path
import json
ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'docs/research/goal-planning/varied-inputs'
CASES = [
    ('cut-two-days', 'cut-two-days', [
        'Good conservative starting structure: two full-body sessions, with an opening phase for returning to training.',
        'The 16-week target fits the calorie limit. Dumbbells and an adjustable bench cover the selected movements.']),
    ('cut-five-days', 'cut-five-days-corrected', [
        'A split routine distributes the work across five days and includes lateral and rear-delt work for shoulder focus.',
        'The requested 16-week cut resolves to 17 weeks under the deficit limit; recalculation now keeps that date stable.']),
    ('bulk-five-days', 'bulk-five-days', [
        'Five split sessions provide chest and arm emphasis with a controlled surplus of about 278 kcal/day.',
        'Arm volume is relatively high. Recovery and subsequent performance should determine whether to keep that emphasis.']),
    ('muscle-two-days', 'muscle-two-days', [
        'Two full-body sessions deliver about 8 back and 12 glute set-equivalents per base week.',
        'Same person as the four-day version. Onboarding suggests a 14-week review; this comparison selects 12 weeks for both.']),
    ('muscle-four-days', 'muscle-four-days-inferred', [
        'Upper/lower distributes the work across four days, with more back/glute capacity. The schedule also raises inferred activity and calories.',
        'Onboarding suggests a 10-week review; this comparison selects 12. Every session now fits 45 minutes, including late progression.']),
    ('strength-five-days', 'strength-five-days', [
        'Recent bench, squat and deadlift sets inform starting loads. Heavy compounds receive three-minute rests.',
        'The bench forecast moves from 190 lb × 7 to 205 × 5, then 210 × 3. Those are planned targets, refined by completed workouts.']),
]
output = []
for key, folder, assessment in CASES:
    directory = SOURCE / folder
    read = lambda name: json.loads((directory / name).read_text())
    profile = read('profile-and-nutrition.json'); sample = profile['sample']; nutrition = profile['nutrition']
    program = read('program.json'); rendered = read('rendered-weekly-prescriptions.json')
    assert program['durationWeeks'] == sample['resolvedWeeks'] == nutrition['effectiveWeeks']
    assert len(program['trainingWeekdays']) == sample['trainingDays']
    assert all(5 + sum(x['estimatedMinutes'] for x in day) <= sample['minutesPerSession'] for week in rendered for day in week)
    target = f" → {sample['targetPounds']:g} lb" if sample['targetPounds'] is not None else ''
    subtitle = f"{sample['sex'].capitalize()}, {sample['age']} · {sample['heightInches']:g} in · {sample['weightPounds']:g} lb{target}\n{sample['experience'].capitalize()} · {sample['equipmentDescription']}"
    output.append(dict(id=key, title=sample['title'], subtitle=subtitle, assessment=assessment,
                       nutrition={key: nutrition[key] for key in ['average', 'trainingDay', 'restDay']},
                       nutritionSummary=nutrition['summary'], budgetMinutes=sample['minutesPerSession'],
                       program=program, rendered=rendered))
path = ROOT/'Recon/Resources/plan-audit-samples.json'
path.write_text(json.dumps(output, separators=(',', ':'))+'\n')
print(f'Packaged {len(output)} samples, {path.stat().st_size:,} bytes')
