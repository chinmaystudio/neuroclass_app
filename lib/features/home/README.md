# Native classroom workspace

The signed-in entry is `HomeScreen(api: ..., auth: ...)`. It keys a nested navigator by the confirmed account ID and role, so a switch of account cannot preserve another classroom screen. Application-wide `neuroTheme(Brightness)` and the device-only `neuroAppearance` preference are in `lib/theme`.

## Native paths

- **Home / Classes**: teacher-owned classrooms or the current student's enrollments; search, create with a generated class code, join with the existing database function, open classwork, copy the class code.
- **Classroom**: tests, assignments, materials, attendance and the student tutor. The teacher roster is paged, name/roll searchable, and fetches email for a selected student only. Face registration status is not an attendance mark.
- **Progress / Reports**: the same versioned assessment endpoints as the website. Students see only marks the server labels published; missing results are never treated as zero. Class reports use server-provided active and pending-review counts. An existing result opens its own native review; opening a progress row never starts an exam attempt.
- **Profile**: name, optional phone and student classroom email preference use the same account row as web. Theme selection (system, light, dark) is device-only. The student can clear their own stored Face ID records with explicit typed confirmation. This does not certify erasure by external providers or backups.
- **Owner management**: class deletion requires the exact displayed name and a final confirmation. The app calls the existing owner-checked delete endpoint and checks its receipt; it never deletes related tables from the client.
- **Web links**: policies, help and connected-client setup link to the official HTTPS site, clearly labelled as external. Native credentials are never appended to a URL.

No service-role key, new database schema, live mutation fixture, real student information, invented class or score is needed for the home tests. The source uses authenticated Supabase RLS or server endpoints; local UI roles are not server permissions. Sensitive workflows such as assessment grades and attendance corrections remain in their dedicated modules.

The native tokens match the website's Inter typography, light/dark colors, 5px buttons, 8px cards, brand gradients and 24-unit line drawings. Touch navigation and keyboard-safe forms intentionally adapt to the device rather than embedding the desktop website. Font licensing is included in the assets and the native license page.
