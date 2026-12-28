# Native Android and iOS builds

## App identity

Keep the Android application ID and iOS bundle ID `com.app.neuroclassmobile`. Both belong to the previous NeuroClass app. Keeping the ID alone is **not** enough to update an installed release: the owner must sign Android updates with the correct existing key and provision the iOS app with the matching Apple team. Do not commit signing keys, `key.properties`, passwords or service-role/API secrets.

The native callback is `neuroclass://auth/callback`. Add this **exact** URI to the intended Supabase project's allowed redirect URLs; do not add a wildcard callback. Android's intent filter matches `neuroclass`, `auth` and the exact `/callback` path. iOS only registers URL schemes at the OS level; validate the authority and path when handling the link. Use the auth library's PKCE/state handling, not a token accepted from an arbitrary link. See [Supabase native deep linking](https://supabase.com/docs/guides/auth/native-mobile-deep-linking). If a future version needs universal/app links, that additionally requires a verified HTTPS domain and platform association files, not just a manifest edit.

## Toolchain

The initial native scaffold targets Flutter stable 3.50.4 / Dart 3.14.4 and Java 17. Install from [Flutter's official archive](https://docs.flutter.dev/install/archive) or [manual install guide](https://docs.flutter.dev/install/manual). Use the Gradle wrapper and settings generated with the same Flutter SDK. The Android template targets API 36 and minimum API 24; use the installed platform/build-tools and requested NDK version from Flutter/your plugins. Keep all SDK locations in local configuration, not source control.

**Windows / Android** (from the repository root, with Flutter, Android SDK and JDK configured for the current shell):

```powershell
flutter --version
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
# For an owner-signed distribution build, configure the real signing identity first.
flutter build appbundle --release
```

An installable local/debug-signed APK is for testing, not Play Store publication or an update to a differently signed app. Do not replace an existing installed copy with an incompatible signature without first considering its locally stored work. Android release artifact: `build/app/outputs/flutter-apk/app-release.apk` when building with `flutter build apk --release`; App Bundle: `build/app/outputs/bundle/release/app-release.aab`. Confirm actual artifact and signer after building.

**macOS / iOS**: install Xcode and its device/simulator toolchain, open `ios/Runner.xcworkspace`, select the owner's team, and configure the matching provisioning profile. Windows cannot compile, sign or run an iOS binary. For Swift Package Manager builds with geolocator, keep background location disabled:

```sh
export BYPASS_PERMISSION_LOCATION_ALWAYS=1
flutter pub get
flutter build ios --simulator
# After selecting the correct team/profile:
flutter build ipa --release
```

## Device checks before distribution

* Use a staging account with fictional classroom data. Verify sign-in → system browser → correct app callback while the app is both running and closed.
* At the attendance flow, verify camera/location are requested only after the user chooses the relevant action. Exercise denial, limited accuracy, permanently denied, cancellation, and reconnect. No microphone, gallery reading or background location is needed by these still-photo and foreground-position actions.
* Run on the minimum Android API and a recent handset; use a physical device to check camera and location. Verify app label and the same blue NeuroClass mark as the web app. Validate iOS on a Mac and a device before making an App Store claim.
* Use HTTPS endpoints and public client keys only. No access to production backend deployment, signing accounts, app stores or real student records is part of scaffolding this code.
