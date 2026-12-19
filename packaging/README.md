# Export identity

Work on a disposable copy of the Godot project, not an installed game or the development checkout. Run `python3 packaging/prepare_export.py /path/to/staged-project TARGET` from the checkout. It creates a single `export_presets.cfg` without credentials; existing presets are never replaced. Targets: android, ios, macos, windows, linux and web. Supply owner-managed signing and SDK settings separately. Stage only the tracked public Godot project files. Export includes resources even when Git ignores them, so do not copy the full development environment into the stage. Keep the original PACs, game executable, extracted game directory, profiles, private notes and keystores out of it.

**Android identity.** All APKs, including test builds, use
`io.github.akachiina.aquarium` and the same release key. Do not use a
QA/custom ID without the owner's explicit approval. The first build with the canonical ID has versionCode 33. Older QA
APKs with a different package or signer are separate installations.
Its stored data does not automatically move. Canonical upgrades use a
strictly increasing versionCode without changing package or signer.

1. Restore the original owner's encrypted key backup into a private
   directory outside the project. The encrypted recovery archive
   travels separately from development files; preserve the recipient's
   private key separately and confirm recovery before relying on it.
   On a trusted machine with age, unpack a backup made for your key:

   ```sh
   umask 077
   RECOVERY=$(mktemp -d)
   age --decrypt -i "$RECIPIENT_IDENTITY" "$RECOVERY_ARCHIVE" |
     tar -x -C "$RECOVERY"
   export GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$RECOVERY/aquarium-release.p12"
   export GODOT_ANDROID_KEYSTORE_RELEASE_USER=aquarium-release
   export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD="$(cat "$RECOVERY/store.pass")"
   keytool -exportcert -keystore "$GODOT_ANDROID_KEYSTORE_RELEASE_PATH" \
     -alias "$GODOT_ANDROID_KEYSTORE_RELEASE_USER" \
     -storepass:env GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD | sha256sum
   ```

   Compare the public certificate digest to `ANDROID_CERT` in
   `verify_android_update.py`: `c39952e30f0589dd9c16b9391de5a11ad9425c37ff722969f0e6512eca037e10`.
   Use only a private signing session: no shell tracing, logs, secret
   on argv, commit, source ZIP, preset or credential fallback.
   Missing/mismatched key means stop, not generate a new ID or signer.
2. Use Godot 4.7.2 and matching Android export templates. Set the Android
   SDK and Java SDK paths in the Godot editor; put Android SDK Build
   Tools on PATH. Copy only the Godot project to an external disposable
   stage. Optional `--icons /private/icons` supplies the authentic art
   when authorized. Example for the next Android build (choose a code
   greater than the actual latest build, not a constant default):

   ```sh
   python3 packaging/prepare_export.py "$STAGE" android \
     --version-code 34 --version-name 0.33.0
   godot --headless --editor --path "$STAGE" --import --quit
   # Export unsigned, then sign without Godot putting the passphrase on argv.
   godot --headless --path "$STAGE" --export-release Android "$UNSIGNED_APK"
   zipalign -P 16 -f 4 "$UNSIGNED_APK" "$ALIGNED_APK"
   apksigner sign --ks "$GODOT_ANDROID_KEYSTORE_RELEASE_PATH" \
     --ks-key-alias "$GODOT_ANDROID_KEYSTORE_RELEASE_USER" \
     --ks-pass env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD \
     --v4-signing-enabled false --out "$CANDIDATE_APK" "$ALIGNED_APK"
   unset GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD
   python3 packaging/verify_android_update.py "$CANDIDATE_APK" \
     --previous "$LAST_DELIVERED_APK" --expected-version-code 34
   ```

   `--first-install` replaces `--previous` **only** for the first
   canonical installation, with expected code 33. Use the actual
   last APK delivered to users for all upgrades, and retain its
   package, certificate digest, versionCode and APK digest in the
   delivery record. Do not infer the trusted certificate from the
   candidate. A Play upload key is not the app signing key.
3. Also check ARM64, 16 KiB ZIP alignment, archive integrity and the
   absence of PACs, private documentation, saves and credentials.
   Clean up unlocked signing material after export. Never uninstall
   a previous canonical installation to apply an update. Check actual
   data retention on a device, not only package metadata.

**Owner-side Android signing.** If no signing key is available in the
build environment, prepare an explicitly unsigned candidate with
`--android-offline-previous "$LAST_DELIVERED_APK"`. The prior APK must
verify against the definitive package, trusted signer and lower version
code; this flag does not authorize installation or release. Export
without credentials, align, inspect the manifest, publish the
candidate's SHA-256 alongside the handoff, and label it unambiguously.
On the owner's machine, run `sign_android_offline.sh` with the unsigned
APK, exact prior signed APK, protected `*.tar.age` backup, local age
identity, expected versionCode, expected candidate SHA-256 and a fresh
output path. Use age 1.3+ for the hybrid recovery identity. The helper
opens the backup privately, checks the signer pin, and verifies the
signed candidate against the prior APK before writing the output. Do
not send the age identity, passphrase or clear keystore to the build
environment. If owner-side signing is unavailable, the APK remains
unsigned; never substitute an ID, test key, or alternate certificate.

**Display names.** English/default is `#AQUARIUM`; Japanese is `#あくありうむ。`. The Android exporter consumes the project’s localized name map and the preset fallback. Keep the internal project name independent from native and runtime display names. Windows exports `Aquarium.exe` with an invariant ProductName/FileDescription; Linux exports `aquarium`. Install the included desktop entry under its full filename and the icon under its matching hicolor ID. On Apple export with the canonical bundle identifier. The macOS staging preset deliberately disables automatic signing: an ad-hoc signature would prevent localizing the bundle safely. After localization, sign with the owner’s identity before distribution. On unsigned macOS app bundles, or in Xcode after processing Copy Bundle Resources/Info.plist and before CodeSign, run `python3 packaging/localize_apple_bundle.py /path/to/Aquarium.app`. This sets the base display name plus native en/ja.lproj entries while retaining other keys, and refuses an already signed bundle. Do not reprocess signed or notarized applications. Web exports set the page title using the browser locale. Keep the preset filename `index.html` and place the included `aquarium.webmanifest` next to it: its icon refers to Godot’s generated `index.icon.png`. This is metadata, not an offline service worker or a claim of PWA functionality. These presets do not establish native player, video or storefront compatibility.

**Private artwork.** Search owned extracted assets first; prefer the original matching artwork at higher native resolution. In the reference PC install no matching square source was found. Its one RT_GROUP_ICON (117, Japanese locale 1041) contains authentic 16/24/32/48/256 px frames. A reproducible fallback using icoutils is `wrestool -x -t14 -n117 -l1041 Aquarium.exe > /private/Aquarium.ico`. No game execution or binary modification. Run `python3 packaging/prepare_icon.py /private/Aquarium.ico /private/icons` (Pillow, build time only); use `--icons /private/icons` with the preset helper. This keeps the original Windows ICO frames and derives a lossless full-size PNG for legacy launchers, Apple bundles, desktop windows and Web. The reference art is an opaque, framed square. Only the Android adaptive layer uses a different composition: 248px of artwork on the 432px (108dp) canvas, with an optical offset of +6/−8px to protect the face, mascot and title. The background extends the frame’s own pink instead of adding a white ring. Masked corners and small footer decoration need not survive every launcher; the original source and legacy image are not cropped. Do not apply Android’s padding to the other platforms. Sizes above 256 add no new detail. There is no authored themed monochrome icon. Supplying `--icons` stages the project icon for desktop windows and Web in the disposable copy only. Import that copy before exporting. The iOS exporter scales the shared base PNG to its required sizes; macOS receives the same PNG for its bundle. Install the source-size PNG in the Linux hicolor theme as `256x256/apps/io.github.akachiina.aquarium.png`. When no private art is supplied, do not call the engine fallback an AQUARIUM icon.

The icon belongs to the original game's rights holders; the port’s MIT license does not grant redistribution rights. A private APK containing it embeds extractable artwork. No icon bytes, game executable or credentials belong in the public patch, source archive, or public releases without separate permission.

**Game category.** The Android preset explicitly chooses `package/app_category=2` (Godot's enum index for Game, *not* the encoded Android value). In the binary manifest check `android:appCategory=0` and legacy `android:isGame=true`. The stock Godot Android template already defaulted to Game. This metadata needs no new permissions; it does not force any OEM Game Space listing, game dashboard, Game Mode performance policy or store category. macOS uses `application/app_category="Games"` (Launch Services `public.app-category.games`); Linux already advertises `Game;AdventureGame;`. The Web manifest’s `games` category is a discovery hint. For a future store submission, choose Games in App Store Connect (iOS) or create a game submission in Microsoft Partner Center; an ordinary Win32 EXE has no equivalent universal shell game-category flag. Store submissions, Game Center, OS game-mode optimizations and OEM integrations are separate decisions.

**Future QoL (not implemented).** Keep the reference artwork separate from per-platform export composition. Revisit optional alternate launcher icons only when there is licensed alternate artwork: Android activity aliases and Apple's declared alternate bundle icons are platform-specific and affect neither saves nor app identity. A desktop window/shortcut or browser favicon is not a runtime replacement for a signed Windows executable, signed macOS bundle or an already installed Web app. Do not add aliases, change bundle resources at runtime or introduce a cross-platform selector in advance.
