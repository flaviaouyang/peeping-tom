# Releasing

A release is a signed and notarized disk image on GitHub Releases, with its SHA-256 checksum. The steps run on the maintainer's Mac; there is no release CI.

## Once per Mac

1. A Developer ID Application certificate in the login keychain. Create it at [developer.apple.com](https://developer.apple.com/account/resources/certificates) (a paid Apple Developer account is needed), then install it. `security find-identity -v -p codesigning` should list it.
2. A notarytool keychain profile named `peeping-tom`:

   ```sh
   xcrun notarytool store-credentials peeping-tom --apple-id <Apple ID> --team-id <team ID>
   ```

   It asks for an app-specific password, which you create at [account.apple.com](https://account.apple.com) under Sign-In and Security. The password stays in the keychain.

## Each release

1. Set `CFBundleShortVersionString` in `Resources/Info.plist` to the new version, and raise `CFBundleVersion` by one. Put the new version in the Download link in `docs/index.html` too (both places in the address); `./scripts/check.sh` fails while the two differ. The page's link is dead from the merge until step 5 publishes the image, so publish promptly.
2. Give the version's section in `CHANGELOG.md` today's date in place of "unreleased".
3. Merge both through a pull request.
4. On an up-to-date `main`, run `./scripts/release.sh`. It builds the universal app, signs it with the hardened runtime, packages it, signs the image, waits for Apple's notarization, staples the ticket and writes `build/PeepingTom-<version>.dmg` and `.dmg.sha256`. Set `PEEPING_TOM_SIGN_IDENTITY` or `PEEPING_TOM_NOTARY_PROFILE` to use another certificate or profile.
5. Copy the version's section of `CHANGELOG.md` into a file and publish with it as the notes:

   ```sh
   gh release create v<version> build/PeepingTom-<version>.dmg build/PeepingTom-<version>.dmg.sha256 \
       --title "Peeping Tom <version>" --notes-file <notes file>
   ```

6. On another Mac, download the image from the release page, drag the app to Applications and open it. macOS should only ask whether to open an app downloaded from the internet, with no warning about an unidentified developer or malware.

`./scripts/release.sh --unsigned` packages the ad-hoc signed app in an unsigned image, `PeepingTom-<version>-unsigned.dmg`, without the certificate or notarization, to test the packaging. Never publish it: Gatekeeper blocks it on other Macs.
