# Releasing

A release is a signed and notarized disk image on GitHub Releases, with its SHA-256 checksum and the feed that installed copies read to update themselves. The steps run on the maintainer's Mac; there is no release CI.

## Once per Mac

1. A Developer ID Application certificate in the login keychain. Create it at [developer.apple.com](https://developer.apple.com/account/resources/certificates) (a paid Apple Developer account is needed), then install it. `security find-identity -v -p codesigning` should list it.
2. A notarytool keychain profile named `peeping-tom`:

   ```sh
   xcrun notarytool store-credentials peeping-tom --apple-id <Apple ID> --team-id <team ID>
   ```

   It asks for an app-specific password, which you create at [account.apple.com](https://account.apple.com) under Sign-In and Security. The password stays in the keychain.
3. The key that signs updates, in the login keychain under the account `peeping-tom`. Its public half is `SUPublicEDKey` in `Resources/Info.plist`. After a build has downloaded Sparkle, bring the key over from its backup:

   ```sh
   .build/artifacts/sparkle/Sparkle/bin/generate_keys --account peeping-tom -f <key file>
   ```

   Keep a backup outside this Mac: the same command with `-x <key file>` in place of `-f <key file>` writes one. Never commit the file. Installed copies read only a feed signed with this key, so never edit `appcast.xml` by hand. If the key is lost, a release signed with a new key and the same Developer ID certificate still reaches them, but each copy accepts it only 20 days after it first refuses the feed, which happens when its user clicks Check for updates.

## Each release

1. Set `CFBundleShortVersionString` in `Resources/Info.plist` to the new version, and raise `CFBundleVersion` by one. Installed copies compare `CFBundleVersion` to decide whether a version is new, so a release that doesn't raise it is never offered. Put the new version in the Download link in `docs/index.html` too (both places in the address); `./scripts/check.sh` fails while the two differ. The page's link is dead from the merge until step 5 publishes the image, so publish promptly.
2. Give the version's section in `CHANGELOG.md` today's date in place of "unreleased".
3. Merge both through a pull request.
4. On an up-to-date `main`, run `./scripts/release.sh`. It builds the universal app, signs it with the hardened runtime, packages it, signs the image, waits for Apple's notarization, staples the ticket and writes `build/PeepingTom-<version>.dmg` and `.dmg.sha256`. It also writes the version's changelog section to `build/PeepingTom-<version>.md` (and stops at once if `CHANGELOG.md` has no section for the version) and, last, the signed update feed to `build/appcast.xml`. macOS may ask for the keychain password each time a key is used: the update key at the start and again for the feed, and the certificate five times in between. Set `PEEPING_TOM_SIGN_IDENTITY` or `PEEPING_TOM_NOTARY_PROFILE` to use another certificate or profile.
5. Publish, attaching the image, its checksum and the feed. Check for updates reads `appcast.xml` from the latest release, so it fails for everyone while the latest release lacks it:

   ```sh
   gh release create v<version> build/PeepingTom-<version>.dmg build/PeepingTom-<version>.dmg.sha256 \
       build/appcast.xml --title "Peeping Tom <version>" --notes-file build/PeepingTom-<version>.md
   ```

6. On another Mac, download the image from the release page, drag the app to Applications and open it. macOS should only ask whether to open an app downloaded from the internet, with no warning about an unidentified developer or malware.
7. On a Mac with the previous version, click Check for updates in Settings and install the new one. This starts with the release after 1.4.0: versions before 1.4.0 open the releases page instead.

`./scripts/release.sh --unsigned` packages the ad-hoc signed app in an unsigned image, `PeepingTom-<version>-unsigned.dmg`, without the certificate or notarization, to test the packaging. Never publish it: Gatekeeper blocks it on other Macs.
