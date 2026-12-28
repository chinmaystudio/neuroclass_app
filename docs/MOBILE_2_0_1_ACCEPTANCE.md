# Mobile 2.0.1 candidate acceptance

This is a local source candidate, not a deployment or an upgrade to the existing signed APK.

Independent fixes:
- Root navigation authorization scope includes phase, verified user ID, and server role. Same-account refresh preserves the route; sign-out, account switch, invalid role or profile failure clears root-pushed routes and dialogs, as well as nested workspace navigation.
- Workspace requests and direct SDK reads are tied to the original account; a late callback cannot send an old answer with a different account's bearer. Encrypted draft keys use the originally bound account. Authentication refresh retains a single flight after caller timeout; stale result checks remain in place.
- Google OAuth is external-browser PKCE through the existing exact callback; an encrypted, expiring pending marker and one callback exchange are required. Ambiguous or token-bearing URLs are rejected, cancellations invalidate marker and verifier, provider failures use generic safe text. An exchange cannot be cancelled midway, because that could race a later password login. A stuck secure cleanup requires a process restart; the expired marker or missing verifier fails closed on return.
- No schema migration, server secret, production account, role policy, attendance requirement, signing material, live API load, or published file was changed. The automatic code grader and secure web exam migration still depend on the shared backend rollout. Mobile remains explicit about unsupported proctored exam configurations.

Acceptance before signing/distribution:
1. Run the static analyzer and all Flutter tests. The synthetic endpoint test exercises the actual pinned GoTrue PKCE URL generation and code exchange without network access or a real account.
2. On a staging Android device, try browser success/cancellation, quick duplicate taps, invalid or late callbacks, browser back, process death while browser is open, ten-minute expiry and reconnect; confirm no unexpected account changes and no passwords/tokens logged. Verify actual approved redirect destination. A custom URI can be intercepted by another app; PKCE prevents exchange without its verifier. A verified HTTPS app link remains an optional future improvement requiring domain association.
3. Verify active synthetic exam draft restoration when account verification temporarily fails, account switch while a request is pending, and server receipt validation; do not accept an unsupported exam policy.
4. Use the existing owner-controlled signature to package release 2.0.1 (21), validate actual install/update on a staging handset, and retain the prior 2.0.0 (20) APK. iOS needs Mac/Xcode and current provisioning. Never replace a signing key or publish unsigned artifacts.
