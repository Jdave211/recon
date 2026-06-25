# Recon

Recon is a local-first iOS app for cutting and bulking. It tracks full macros, prescribes training based on the user's goal and setup, and turns weight, food, and workout adherence into simple weekly guidance.

## V1 Shape

- SwiftUI app with SwiftData persistence.
- No accounts, no Supabase requirement, and no API keys in the app.
- Food logging supports photo, barcode, text, and manual entry UI. Photo/barcode/text currently use a mock estimator so users can confirm and edit macros before saving.
- Workout prescriptions are generated locally from goal, equipment, experience, training days, and cardio preference.
- Activity affects guidance only; workout calories are not automatically added back to macro targets.

## Catalog Pipeline

Open/licensed sources are tracked in `data/catalog/sources.json`. Run the local normalizer with:

```bash
python3 scripts/ingest_catalog.py
```

For larger ingest jobs, run the script through OpenClaw gateway so source fetches, attribution checks, and retries are resumable. Add Playwright scraping only for sources whose terms permit reuse.

## Build

```bash
xcodebuild test -project Recon.xcodeproj -scheme Recon -destination 'platform=iOS Simulator,name=iPhone 17'
```
