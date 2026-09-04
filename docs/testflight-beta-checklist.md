# TestFlight Beta Checklist

## Backend

- Dry-run and apply the normalized schema and legacy backfill migrations.
- Enable Apple as an authentication provider and verify the native ID-token exchange.
- Set Edge Function secrets and deploy all functions with JWT verification.
- Run ownership and cross-user foreign-key tests against every normalized table with two separate users.
- Confirm `recon_records` is owner-readable and no longer writable for the compatibility release.
- Verify two-device incremental cursors, stale-write rejection, immutable history, and 90-day tombstone acknowledgement.
- Verify account export includes every user-owned normalized table and excludes photos, anatomy geometry, and Apple Health data.
- Verify account deletion removes Auth and database records.

## Apple

- Use an App ID with Sign in with Apple and HealthKit capabilities.
- Confirm HealthKit read-purpose wording against the final requested types.
- Host the privacy policy at a public HTTPS URL and enter it in App Store Connect.
- Complete App Privacy disclosures for account, health, fitness, and nutrition data.

## Real Device

- New-user Apple sign-in and onboarding.
- Returning-user restore after reinstall.
- Health permission, partial sharing, empty data, and later revoked access.
- Offline food/workout edits followed by a successful background sync.
- Export, sign out with pending edits, and permanent deletion.

## Four-Week Loop

- A plan produces 2-5 sustainable weekly lifting sessions.
- Users can complete or late-log workouts within two calendar days.
- Food days can be finished and edited; estimated entries require confirmation.
- Weekly review waits for sufficient weight, food, workout, and activity evidence.
- Applied changes create a next-day plan revision without rewriting history.
