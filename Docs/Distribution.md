# InstruPad on the Mac App Store

## Two builds

| | Universal download and Store | Enhanced build |
|---|---|---|
| Build | `InstruPad.xcodeproj`, scheme **InstruPad Store** | `./build.sh` |
| Bundle ID | `io.github.neovand.instrupad` | `music.instrupad.InstruPad` |
| Touch | AppKit positions, motion and shared Force Touch | Optional enhanced contacts and individual pressure estimates |
| System gestures | macOS controls desktop gestures | Optional Gesture Lock with Accessibility access |
| Saved music | Private app container | Existing local session |

Apple requires [sandboxing and public APIs](https://developer.apple.com/app-store/review/guidelines/#software-requirements). The Xcode target sets `APP_STORE` at compile time. It excludes the private sensor framework, hardware registry probe, event tap, cursor capture, Accessibility prompt, restart helper and development commands. The only file entitlement beyond the sandbox covers user-selected files for WAV export. There is no microphone or network entitlement.

The Store build starts with Balanced pressure because AppKit supplies a fixed initial load in our implementation. Place the melody finger first, add harmony, then press through the two click stages to shape the lead. Each contact keeps its own position and motion. Area blend and pressure repeats rely on measurements this version cannot obtain. Set physical dimensions in **Calibrate** if needed.

## Check a local build

Use Xcode 26 with its command-line tools selected. Run these from the repository root.

```sh
Tools/Distribution/check-store.sh
swift test -c release --scratch-path .build/StoreSPM -Xswiftc -DAPP_STORE
swift test -c release
```

The first command creates `.build/LocalStore.xcarchive` with an ad hoc signature for testing. It checks both architectures, the signature, sandbox permissions, app metadata, resource copies and common signs of direct-only code. It leaves `dist/` alone. The same script accepts an existing archive path to inspect it without rebuilding. Keep the version and build numbers in `Store.xcconfig` and `Assets/Info.plist` in sync.

## Sign and submit

1. [Enroll with Apple](https://developer.apple.com/programs/enroll/) using an Apple Account with two-factor authentication. For an individual or sole proprietor the legal name is the public seller name. [Membership costs US$99 annually](https://developer.apple.com/programs/whats-included/) or the local equivalent. Complete verification, agreements and payment directly with Apple.
2. Once membership is active, add the account under **Xcode → Settings → Apple Accounts**. Open [InstruPad.xcodeproj](../InstruPad.xcodeproj), select **InstruPad Store → Signing & Capabilities**, leave automatic signing enabled and select the paid team for both configurations. Keep signing keys in Keychain. Check the project diff before sharing any team-specific settings.
3. Confirm the proposed identifier is available and [register an explicit App ID](https://developer.apple.com/help/account/identifiers/register-an-app-id/) if Xcode has not already registered it. If necessary, change the Store identifier in [Store.xcconfig](../Tools/Distribution/Store.xcconfig) before creating the listing. Keep this identifier stable after release.
4. [Create the macOS app record](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app/) for that ID in App Store Connect. Check the name and SKU. Set the category to Music. Supply Store-specific screenshots, support and privacy URLs, age rating, privacy answers, export compliance, review contact and availability.
5. Review and publish the [bundled privacy text](../Tools/Distribution/Privacy.txt) at a public URL. It is also available offline under **InstruPad → Privacy Policy**. Recheck the [privacy manifest](../Assets/PrivacyInfo.xcprivacy) and App Store Connect answers if any analytics or network services are added. See [Apple’s privacy requirements](https://developer.apple.com/app-store/review/guidelines/#privacy).
6. Select the **InstruPad Store** scheme and **Any Mac**, then **Product → Archive**. In Organizer choose **Validate App**. Resolve signing or provisioning issues before using **Distribute App → App Store Connect**. Xcode manages distribution signing during this process. [Apple’s distribution guide](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases/) covers validation and upload.
7. Test the processed build with TestFlight. Check audio, two-finger chords, Force Touch stages, switching Spaces, MPE, WAV export to a chosen folder and session recovery after quitting. Select the processed build, finish the listing and submit to App Review. Uploading alone does not publish the app.

## Suggested review notes

No account or microphone is needed to play. Press **P** to hear the built-in demo on first launch. Press **A S D F** on the Mac keyboard for individual notes, or **1–7** for chords. Press **Return** to perform in full screen with an Apple trackpad. Keep the pointer inside the window. A Force Touch trackpad with Force Click enabled is needed for the second click and pull gesture. **Esc** stops the sound. With an empty loop, press **R**, play some notes and press **R** again. Use **File → Export loop as WAV** to choose a destination.

## GitHub distribution

The [universal ZIP](https://github.com/NeoVand/InstruPad/releases/download/v2.8/InstruPad-2.8-Universal-Notarized.zip) uses the same sandboxed Xcode target as the Store build. For this download, use a separate copy of the Xcode archive and choose **Direct Distribution**. Follow [Apple’s Developer ID signing and notarization instructions](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution). Verify the notarization ticket, Gatekeeper assessment and checksum on a fresh extraction before publication. Keep the Mac App Store installer package for App Store Connect.

The original enhanced build uses the Swift package, a separate identifier and an ad hoc signature.
