# Releasing

```
Scripts/release.sh 2027.1
```

This builds the Mac app and the runner for Linux from one commit, under one version. It publishes nothing, and ends with the commands that do.

1. **It checks first:** `main` is clean and the same as GitHub's, the version is new, the tests passed on this code, the keys are there, and the notes are written, in `docs/release-notes/<version>.md`.
2. **It builds from a copy of the commit,** in `build/release/<version>/`. The app is signed with Developer ID, notarized, zipped, and checked as a downloader's Mac would.
3. **It writes two feeds and the version:** `docs/appcast.xml` for the app, `docs/runner-appcast.xml` for the runner, and `Apple/Configuration/Version.xcconfig`. They're the release's commit.

A version is the year and a number, such as `2027.1`, or `2027.1.1` for a fix. It's also the build number, so a released version is never built again.

Set `TRANSOM_LINUX_HOST` to a computer that SSH reaches without a password, and the release also checks that the runner passed its tests there. `TRANSOM_LINUX_CHECKOUT` says where its clone is, from the home folder, when that isn't `git/transom`.

## How updates are trusted

- **One key signs everything:** the app's zip, the runner's tarballs, and both feeds. The app and the runner refuse a feed or a download it didn't sign, and the runner also checks that a download is the version the feed says.
- **Losing the key means nobody's copy can update again.** Keep a copy of it somewhere safe.
- **A copy you build yourself doesn't update itself,** unless your `Signing.local.xcconfig` has `UPDATES_SITE` and `UPDATES_PUBLIC_KEY`.

## Setting up, once

1. **`Apple/Configuration/Signing.local.xcconfig`,** from the template beside it.
2. **A Developer ID Application certificate,** in Xcode's settings, under Accounts and Manage Certificates.
3. **The notary key:** an App Store Connect API key, from Users and Access > Integrations. `Scripts/release.sh store-notary-key <AuthKey_KEYID.p8> <issuer ID>` keeps it in the login Keychain. Then delete the file.
4. **The update key:** Sparkle's, which is one for each developer and not for each app. `Scripts/sparkle-tools.sh generate_keys` makes it in the login Keychain, or finds the one that's there. Put the public half it prints in `UPDATES_PUBLIC_KEY`. To keep a copy, run it with `-x <file>` too, put that file in a password manager, and delete it.
5. **GitHub Pages,** from the `docs` folder of `main`, in the repository's settings. `UPDATES_SITE` is its address, without `https://`.

If Sparkle's tools have never used the key on this Mac, make the first release at its own screen. macOS asks for the login password the first time each of the two uses it. Choose Always Allow, or it asks every time.

## Trying an update

`Scripts/release.sh --rehearsal <version>` builds the working tree the same way, without notarizing, into `build/rehearsal/`, and says how to have an installed release update to it. A rehearsal's tarballs are in the runner's feed there too, under the address in `UPDATES_SITE`, since the runner takes nothing over plain HTTP.

## Licenses

`Scripts/write-third-party-notices.py` writes the licenses of everything Transom ships. Run it after changing a dependency. `Scripts/build-and-test.sh` fails when they're out of date.
