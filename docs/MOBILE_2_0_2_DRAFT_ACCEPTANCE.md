# Mobile assignment recovery follow-up (2.0.2+22)

This source-only follow-up is based on the tested 2.0.1 authentication candidate. It is not the 2.0.1 APK being compiled on D: and does not modify that checkout or the prior signed 2.0.0 release.

- Each edit starts encrypted device journaling immediately; if secure storage is busy, only the latest snapshot is retained for the next write. Cloud autosave remains debounced and server-acknowledged.
- On forced widget disposal (role failure or account change included), the latest dirty answer is captured before controllers are disposed, under the originally bound account/class/assignment key. Explicit discard does not recreate the removed journal.
- Per-storage/key serialization makes reopening wait for outstanding writes from an old view. Compare-and-clear prevents an obsolete cloud acknowledgement from deleting a newer draft. An opaque writer marker protects a newer view from an older view's explicit discard.
- A failed local write leaves the in-memory/cloud retry path intact and shows a recovery warning. No plaintext production files, unencrypted backup, new server endpoint, or database migration is introduced.
- Resetting an editor generation invalidates queued cloud acknowledgements. No new write or submission starts after a disposed view loses authorization.

Test a physical staging device with account logout, role loss, app suspend/resume, system kill, secure storage exhaustion/permission failure and reconnect. Android/iOS can terminate an app without allowing a final asynchronous write; do not promise absolute crash-proof recovery. A teacher should still rely only on cloud-confirmed submission and saves.

Windows release verification: the earlier 2.0.1+21 local Gradle run terminated at Kotlin incremental cache closure in image_picker_android and android_file_picker. No release APK was produced. A retry uses the existing D: Android build workspace and process-local Gradle properties disabling Kotlin incremental compilation and selecting in-process execution (no global change or cache deletion). If that fails, the clean Linux CI release build is the next appropriate compile gate; actual signing/device acceptance remains separate.
