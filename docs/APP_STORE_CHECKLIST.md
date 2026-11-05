# App Store submission checklist

Things the repo now covers, and what still needs a human with an Apple account.

## Done in the repo

- [x] App icon (light, dark, tinted) in `Assets.xcassets/AppIcon.appiconset`.
- [x] `ITSAppUsesNonExemptEncryption = NO` in `Info.plist` (only HTTPS; no
      export compliance questionnaire each upload).
- [x] Privacy policy (`docs/privacy-policy.md`) and support page
      (`docs/support.md`), linked from Settings → About.
- [x] In-app account deletion when cloud backup is enabled (guideline 5.1.1 v).
- [x] No third-party SDKs, no tracking, no permissions prompts: App Privacy
      answer is **Data Not Collected** for an offline build, or **Email
      address + Fitness data, linked to the user, not used for tracking** when
      cloud backup is enabled.
- [x] Deployment target iOS 27, iPhone and iPad, light/dark/system appearance.
- [x] Onboarding, empty states, no dead ends.
- [x] Data redundancy: a JSON mirror of every plan and workout is written to
      Application Support after each save; export/import from Profile; archived
      plans can be reactivated; deleted workouts can be undone; the in-memory
      fallback store shows a warning instead of failing silently.

- [x] Apple Health: entitlement in `AdaptiveRIR.entitlements`, usage strings in
      `Info.plist`, privacy policy paragraph. App Privacy answer gains
      **Health & Fitness → Fitness, Heart rate (if the user enables it), not
      linked to identity, not used for tracking**.

## To do outside the repo

- [ ] Enable the **HealthKit** capability on the App ID in the Apple Developer
      portal (Xcode → Signing & Capabilities → + HealthKit does this for you).
      Health features don't run in the Simulator with real devices; test live
      heart rate on an iPhone with AirPods Pro 3 or a Watch.

- [ ] Put the privacy policy and support pages somewhere public. The app's
      links (`AppLinks` in `ProfileView.swift`) point at
      `https://edush-akrov.github.io/AdaptiveRIR2026/privacy-policy` and
      `/support`, which is GitHub Pages for this repository (Settings → Pages →
      source: `main` / `docs`). The repository is private, and Pages on a
      private repository needs GitHub Pro or Team; either make the repository
      public, upgrade, or host the two Markdown pages elsewhere and change the
      two URLs. Apple rejects a build whose privacy URL does not load.
- [ ] App Store Connect: create the app record with bundle ID
      `com.Rexdevelopments.AdaptiveRIR`, paste the privacy policy URL, fill the
      App Privacy questionnaire as above.
- [ ] Screenshots: 6.9" iPhone and 13" iPad are the two required sets.
      Suggested screens: Today (next workout), live workout, Plan (training
      maxes), Trends.
- [ ] Age rating: 4+. Category: Health & Fitness.
- [ ] Run the unit tests and the UI test on a simulator (⌘U) — they were
      written without a compiler available.
- [ ] Test on a physical device: keyboard behaviour on the set rows, rest
      timer while the screen is locked.
- [ ] If cloud backup ships: run both SQL migrations, set `SupabaseURL` and
      `SupabaseAnonKey` in `Info.plist`, and add a demo account to the review
      notes.

## Shipping this build

Everything below happens on a Mac with Xcode 27 and the Apple Developer
account; none of it can run from the repository.

1. Merge the release pull request into `main` and pull it.
2. Open `AdaptiveRIR/AdaptiveRIR.xcodeproj`, select the `AdaptiveRIR` scheme
   and **Any iOS Device (arm64)**.
3. Run the tests once on a simulator (⌘U): `AdaptiveRIRTests` and
   `AdaptiveRIRUITests`. They were written without a compiler at hand, so
   fix any compile errors they reveal before archiving.
4. Signing & Capabilities: Team set, **HealthKit** capability present (this
   adds it to the App ID). Bundle ID `com.Rexdevelopments.AdaptiveRIR`.
5. Leave version 1.0, build 1 for the first upload; bump the build number
   (`CURRENT_PROJECT_VERSION`) for every later upload of the same version.
6. Product → Archive, then Distribute App → App Store Connect → Upload.
   Export compliance is answered by `ITSAppUsesNonExemptEncryption = NO`.
7. In App Store Connect: attach the build to the 1.0 version, add the
   screenshots, privacy policy URL, App Privacy answers, age rating 4+,
   category Health & Fitness, and review notes (mention that Health and
   cloud backup are optional toggles). Submit for review.
8. TestFlight the same build to at least one device first if you want a
   last check of the rest timer with the screen locked.
