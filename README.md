# NeuroClass Mobile (Flutter)

Flutter replacement for the former Expo/React Native client. The legacy source is preserved in the repository branch `backup/legacy-expo-2026-12-28`. This branch keeps Git history (no force-push or destructive database reset).

## One account, one database

The mobile client uses the same Supabase Auth, database, Row Level Security, classrooms, exams, attendance and Vercel API as the website. It uses only the publishable client key and the signed-in user's session. The server remains authoritative for roles, grading, access, attendance and submitted records. No separate mobile database, administrative key, AI secret, or Google secret is stored in the app.

## Local development

Install the Flutter stable SDK, Android Studio/Android SDK for Android, and Xcode on macOS for iOS. Use Flutter 3.50.4 (Dart 3.14.4) for this build. From the project directory:

```sh
flutter pub get
flutter analyze
flutter test
flutter run
flutter build apk --debug
```

Use a disposable account in a staging environment for device-level integration tests. The production default endpoints are the existing public NeuroClass endpoints. Optional build-time settings can select a separately authorized staging deployment: `NEUROCLASS_SUPABASE_URL`, `NEUROCLASS_SUPABASE_PUBLISHABLE_KEY`, and `NEUROCLASS_API_URL`. Never supply a service role key.

Google mobile OAuth uses the external system browser and PKCE. The production Supabase Auth allowlist now includes the owner-approved exact callback `neuroclass://auth/callback`, separately from the website callback. Enable it on production-target builds with `--dart-define=NEUROCLASS_GOOGLE_REDIRECT_URL=neuroclass://auth/callback`. Only use this flag for a Supabase project whose exact redirect is verified. Email sign-in remains available; a build without the flag disables Google sign-in rather than faking success. Real-device sign-in still needs validation. Version 2.0.1 adds a ten-minute encrypted pending-flow marker, exact single-code callback handling, explicitly cancellable browser waits, one exchange at a time, and rejection of callbacks outside a pending signed-out flow. It avoids relying on the SDK global automatic link detector; the pinned SDK still generates and exchanges PKCE. The custom URI scheme is not a verified HTTPS app link, so other installed apps could intercept or disrupt the return; they do not receive the encrypted PKCE verifier.

## Native versus web

The app reimplements the main classroom workflows in native Flutter widgets with the web's brand mark, Inter typography, light/dark tokens, teacher/student roles, and layouts adapted to mobile. The native UI uses the same server endpoints and RLS-limited reads. It never claims unconfirmed writes succeeded.

- Account sign-in, onboarding role, profile preferences and classroom create/join.
- Role-aware dashboard, classroom roster and scoped navigation.
- Assessments: teacher test management and question editor, AI generation, server-controlled native attempts where supported, code runner, results/review.
- Learning materials, file upload/download, classroom-grounded AI tutor, assignment editing, submission and grading.
- Attendance, session lifecycle, PIN/location/face verification and registration using existing backend workflows.
- Some browser-specific security controls, advanced IDE features, camera monitoring, integrations, and unsupported exam configurations are explicitly labelled web-only; open the official NeuroClass website rather than silently weakening the exam policy.

No app can promise to prevent all copying, share auth sessions with arbitrary third-party browsers, or guarantee zero data loss during network failure. The UI identifies cloud-confirmed state and protects pending edits where possible. Server credentials, sandbox execution capacity, and the production web/API's safe rollout remain shared operational prerequisites. Test results using mocked or synthetic data do not certify production capacity or imply actual student records were changed.

## Policy

Website terms: https://neuroclass.pages.dev/terms
Privacy: https://neuroclass.pages.dev/privacy
Help: https://neuroclass.pages.dev/help

Inter is distributed under the SIL Open Font License bundled in `assets/fonts/OFL.txt`. The app's existing brand assets come from the NeuroClass web repository.

The Android debug build is for local testing only. A store-release update needs the existing authorized signing identity and a verified build number; do not replace that key or publish unsigned artifacts. iOS builds must be verified on macOS.
