# Recon Privacy Policy

Effective: August 8, 2026

Recon helps adults follow and evaluate a cut or bulk plan. This policy describes the data used by the TestFlight beta.

## Data You Provide

Recon stores profile details, goal cycles, food entries, manual weight and measurement logs, workout plans and logs, check-in notes, plan reviews, progress scores, and achievements. Account records are synchronized to Recon's Supabase project so a signed-in user can restore them on another device.

Food descriptions and food photos are sent to authenticated server functions only when you request an estimate. Food photos are processed for that request and are not retained in Supabase Storage. You must confirm estimated serving sizes and nutrition before saving.

## Apple Health

Apple Health access is optional, contextual, and read-only. Recon may read steps, walking/running distance, exercise minutes, active energy, workouts, sleep, resting heart rate, heart-rate variability, and cardio-fitness metrics that you choose to share. Recon does not request nutrition, clinical records, waist circumference, other body measurements, basal energy, stand time, flights climbed, respiratory rate, or broad heart-rate history. Imported Apple Health records, source identifiers, and connection status remain on your device and are not uploaded to Recon's database. Recon does not add activity calories back to food targets.

Apple Health data is never used for advertising, marketing profiles, or sale to data brokers.

## Photos And Anatomy Data

Regular progress photos remain on-device. If you choose optional anatomy mapping during onboarding, front, side, and optional back photos are sent through Recon's authenticated server function to OpenAI for one-time proportion analysis. Recon does not save those source photos in its database or storage; the app discards its in-memory copies after mapping and keeps only anonymous proportion values. OpenAI processing remains subject to OpenAI's API data controls, including applicable abuse-monitoring retention.

## Service Providers

Recon uses Apple for authentication, Supabase for account authentication and synchronized storage, USDA FoodData Central for generic food data, Open Food Facts for barcode data, and OpenAI through authenticated server functions for requested food estimates, anatomy mapping, and coaching explanations. Provider processing is limited to the feature the user invokes.

## Retention And Control

You can export all synchronized Recon records, device sync cursors, plan-generation jobs, sanitized diagnostics, and the temporary read-only legacy copy retained during migration. You can also sign out or permanently delete your account from Settings. Account deletion removes synchronized database records, storage objects associated with the account, migration reports, and the Supabase Auth user. Deleted synchronization tombstones are retained for up to 90 days only to propagate deletion to recently active devices. Sanitized diagnostic codes are retained for up to 30 days. Local Apple Health source data remains controlled through Apple Health.

## Security

Synced rows use account-scoped Row Level Security. Service-role and third-party credentials are not shipped in the iOS app. Recon stores local records using Apple's app container and device data-protection mechanisms.

## Limits

Recon provides fitness planning and tracking, not medical diagnosis or treatment. It does not prescribe meals, infer health conditions from photos, or guarantee body-composition outcomes.

## Contact

Beta privacy and deletion requests should use the support contact listed on Recon's TestFlight and App Store product page.
