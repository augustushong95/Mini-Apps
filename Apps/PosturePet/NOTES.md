# Posture Pet — notes

## Status (2026-12-04)

**v1.0.0 is uploaded and Waiting for Review** in App Store Connect (app ID 6842753879, bundle `com.miniapps.PosturePet`, team B5483636CN, listing name "Posture Pet - Sit with Mochi"). Submission assets live in `AppStore/` (metadata + privacy policy drafts); marketing screenshots are re-rendered in `.build/AppStore/` after any UI change with `-RenderAppStoreShots YES`. Still open while review runs: the AirPods background checklist below — if it fails, remove the version from review, fix, and resubmit as 1.0.1. **Direct distribution (Developer ID) is also live**: the same 1.0.0 archive was signed with the Developer ID Application certificate, notarized and stapled — `.build/Direct/Posture Pet 1.0.0.zip` passes `spctl -a -t exec` (2026-12-04). Hardened Runtime is already on in the template.

**Direct-build recipe** (after `make generate` and a fresh archive):
1. `xcodebuild -exportArchive -archivePath … -exportOptionsPlist <method: developer-id, teamID: B5483636CN> -exportPath …` — or sign the archive's app directly: `codesign --force --deep --sign "Developer ID Application: Chiemezie Gbughemobi (B5483636CN)" --options runtime --timestamp --entitlements PosturePet.entitlements "Posture Pet.app"` (Xcode 26 cloud signing failed twice on 2026-12-04; local signing works).
2. `ditto -c -k --keepParent "Posture Pet.app" upload.zip`
3. `xcrun notarytool submit upload.zip --keychain-profile POSTUREPET_NOTARY --wait` (keychain profile stored on this Mac; notarization took ~40 min that day)
4. `xcrun stapler staple "Posture Pet.app"`, re-zip, verify `spctl -a -t exec -vv`.

**Versioning rule (user-set, 2026-12-04):** the ASC build and the direct builds (DMG, zip) always carry the same version going forward. A rebuild from changed source is a version change on both sides at once — and before bumping, ask the user whether to keep the current version or move to a new one (marketing and/or build number). Versions are written **without** the parenthesized build number: "1.0.1", never "1.0.1 (1)" — the build number stays an ASC-internal detail. What is already uploaded to ASC stays as uploaded: 1.0.0 keeps its review as-is, and the direct build moves **ahead** of it instead — the update-check source ships as **1.0.1** (user chose a marketing bump over a build-number bump), and ASC catches up by creating a 1.0.1 version there after 1.0.0 releases. Notarization follows the binary: every re-signed app and every rebuilt DMG/zip is re-notarized and re-stapled; an old ticket never covers a new binary.

**DMG variant** (2026-12-04, what customers actually get): stage the stapled app with an `/Applications` symlink (`mkdir dmg-stage && cp -R "Posture Pet.app" dmg-stage/ && ln -s /Applications dmg-stage/Applications`), `hdiutil create -volname "Posture Pet" -srcfolder dmg-stage -format UDZO "Posture Pet 1.0.0.dmg"`, notarize the .dmg itself with notarytool, `xcrun stapler staple "Posture Pet 1.0.0.dmg"` (disk images can be stapled), then mount-and-`spctl` the app inside as the final check. **Styled like VS Code**: `.build/Direct/make_bg.swift` renders the background (sky, hills, clouds, sparkles, the three text lines and the drag arrow), `.build/Direct/style.applescript` sets the window bounds (560×340), the 96 px icons, their positions and the background picture via Finder AppleScript — the recipe: build a UDRW image, mount, run `osascript style.applescript "/Volumes/Posture Pet"` (writes `.DS_Store`), detach, convert to UDZO, then re-notarize and re-staple (restyling invalidates the old ticket). Window restyling fails if a stale `/Volumes/Posture Pet N` mount exists — detach those first. Finder measures icon positions from the top of the window and shows the background unscaled from the top-left. The content area is an estimated ~308 pt of the 340 pt window height (the title bar takes the rest; not measured directly), so keep everything within the top ~300 pt. `.build/Direct/preview.swift` composes the background with the stored positions into an image, which is how to check the layout without a screenshot. These three scripts are not committed. Deliverable: `.build/Direct/Posture Pet 1.0.1.dmg`, copied to `Delivery/` (styled: 560×340 window, headline + subtitle at the top center, 96 px icons at {170,174}/{390,174} with the system `arrow.right` symbol between them and a small light "Drag to Applications" line under the labels, no dashes/periods per review; version 1.0.1 on the update-check build, DMG notarization id `a7aa16d7`, SHA-256 after stapling `3009ba9a…54e4` — staple rewrites the file, so hash only after it; a same-version `.zip` sits next to it, built from the stapled app since zips can't be stapled themselves). Staple the **app** first, then stage the DMG from it and staple the DMG — restaging after stapling the app invalidates the DMG ticket and forces a re-notarization, as happened on 2026-12-04. Take the app for this from a **fresh archive**, not a plain Release build: `xcodebuild build -configuration Release` skips archive-time stripping and produces an 8.8 MB binary where the archive's is 3.6 MB. Direct-channel open decisions: hosting, auto-updates (Sparkle), and how Pro works outside the App Store (StoreKit IAP can't run in a Developer ID build).

v1 is feature-complete in code, apart from the AirPods device check below:

- Mochi in the menu bar and on the desktop.
- Posture mirroring and nudges.
- Break timer with wind-down.
- Neck Arcade: three games.
- Today and history.
- Pro purchase.
- Onboarding.

`make build` is clean. `make test` runs 213 Posture Pet tests; all pass as of 2026-12-04, including `ProStoreTests.owningProUnlocksItAndARefundTakesItAway`, which had failed on this Mac until today (the StoreKit test session's purchase never reached `Transaction.currentEntitlements` on macOS 27.2.1 — it works now).

**Behavior:** Mochi has 60 short acts (`Pet/PetAct.swift`). `Pet/BehaviorDirector.swift` picks one per situation by weighted random choice: it never repeats any of the last 3, respects cooldowns, and keeps to face-only acts under Reduce Motion. Idle acts play every 12–35 s while Mochi is visible (more often at the strong and intense steps of a distress). Event reactions go through `PetEngine.react(to:)`. Lines rotate from `Pet/PetLines.swift`. `-RenderSnapshots` draws a contact sheet of every act (`Debug/acts-light.png`).

**Arcade:** the three games are alive: Leaf Glide has sun glow, dew glow pulses and speed lines — and a cost: a thorn hit drops a quarter of the dewdrops gathered (they scatter away); Puddle Hop has rain, landing dust, a hop shadow and splash rings; Star Float has shooting stars, hillside window lights and a swaying balloon. Collecting pops a "+1" where it happened; getting hit shakes the screen. First-time players get glyph-only guides (Leaf Glide: a boxed AirPods head swaying at the corner; the others: arrows + the input icon) during the countdown and the first 8 seconds, gone the moment they move; results rain confetti behind the card.

**Wandering:** the desktop Mochi roams a small region around where you left it (±140 pt sideways, ±60 pt up/down, always on screen), but only when it has the spirit: content, or only mildly stiff or aching — a struggling, sleepy or unwell Mochi rests instead. Every 12–25 s it glances toward the destination ("눈치보는 인상"), then moves one axis at a time — sometimes two legs in either order, never diagonally — sideways waddling (`PetAct.waddle`, 15° swings), or up/down crawling like an inchworm (`PetAct.inchworm`) — then settles with a relieved smile. It holds off while anything is on screen, during calls or full-screen apps or when the display is asleep, under Reduce Motion, or mid-drag (a drag cancels any running wander instantly), and never saves roamed positions as its real spot.

**Happiness:** starts at 70 (`PetBrain.startingHappiness`), not 100. Taking a break earns +4, missing an owed one costs −9; posture is neutral at 75% and worse hurts twice as much as better helps; late hours weigh heavily. Mochi flinches before it smiles, so it needs looking after.

**Habitat:** the Home scene is alive: clouds drift across the day sky, and at night stars twinkle at their own rates while the moon's glow breathes. Static under Reduce Motion.

**Voice:** every speech bubble types its line in character by character (Reduce Motion shows it whole) and plays a short synthesized chirp (`Pet/PetVoice.swift` — pitch glides, no audio assets; happy rises, distress sinks). Between nudges, Mochi says how it feels every 9–18 minutes — **voice only, no dialog**: the tray icon shows sound waves and Mochi's mouth flaps while the chirp plays. All of it obeys Settings › More › Sounds. Nudge bubbles always drop under the menu bar icon — the desktop Mochi never gets a dialog beside it.

**Updates:** Posture Pet notices when a newer version of it is on the App Store — MenuBarKit's `AppStoreUpdates`, backed by one HTTPS GET to the public `itunes.apple.com/lookup` API (the only reason the app holds the network-client entitlement). A find shows a card at the top of Settings with the What's New text, an Update button that opens the App Store page, and Skip (hides that version until a newer one). Checks run ~8 s after launch, on wake, at most every 6 hours, and from the menu bar's Check for Updates…; installing itself stays with the App Store. Failures are silent, and a remembered find dies the moment the running app catches up to it. `Store/ProductIDs.appStoreID` holds the registered Apple ID (6842753879), so this goes live the moment v1.0.0 passes review — until then the lookup returns nothing and everything stays quiet. `UpdateCheckTests` covers the whole flow against a stubbed lookup.

**Feelings:** every mood comes in three steps — mild, strong, intense (`Pet/Feeling.swift`). A slump turns aching from 4 minutes and crying from 10, but only once the posture bubble has been shown and ignored (head pitch alone can't tell a slump from reading a phone). An overdue break turns creaky from 15 minutes over and exhausted from 30; happiness steps up with streaks and met goals. Quiet (a call, a full-screen app) holds distress to mild, and Settings › More › "Gentle expressions" caps it short of streaming tears. The engine remembers the worst step of each bad spell (`distressPeak`), so the relief reaction when it's fixed matches how bad it got. `FeelingTests` covers the steps and the engine end to end.

**Growth:** eight stages now — Seedling, Sprout, Leafy, Budlet, Bud, Bloom, Full Bloom, Golden Bloom — so the plant on Mochi's head changes every few days. A stage advances per 3-day period with 2 cared days (`PetBrain.growthPeriodDays`, `caredDaysToGrow`). The last two stages have eight petals and sparkles; Golden Bloom is golden. Saved states from before this change keep their stage (seedling/sprout/bud/bloom map to the same names) and re-derive progress from the history.

**Still open: the AirPods checklist.** It decides whether head tracking works for a menu bar app in the background.

**Axes and signs** are defined in `HeadFrame` (Sources/Sensing/HeadSample.swift):

- **Frame:** x points to the right ear, y out of the nose, z out of the crown.
- **Pitch:** computed so it equals Core Motion's `attitude.pitch`; negative means looking down.
- **Roll:** equals Core Motion's `attitude.roll`; positive means tilting toward the right shoulder.

This replaces the earlier `MotionAxes` guess, which had pitch backwards: a real slump would have read as looking up.

The convention comes from Core Motion's rotation model (`Rz·Rx·Ry`), together with three open-source AirPods apps:

- HeadOrbit, whose notes record the frame measured on a device;
- Workwell;
- airpods_motion_flutter.

`HeadFrameTests` pins it against a physical head model and Core Motion's matrices. The checklist's sign check now confirms it on a device (it should read OK, not FLIPPED).

## Device findings

Checked on the development Mac (macOS 27.2.1, M2 Pro, sandboxed debug build):

| Signal | Result in the sandbox | Decision |
| --- | --- | --- |
| Headphone motion available (`isDeviceMotionAvailable`) | true | — |
| `NSMotionUsageDescription` in the built Info.plist | present | Keep `INFOPLIST_KEY_NSMotionUsageDescription` |
| Entitlements | `app-sandbox` only | No extra entitlement so far |
| Per-process mic input (`kAudioHardwarePropertyProcessObjectList`) | process list visible | **Main call signal** |
| Camera in use (CoreMediaIO) | 0 devices visible in the sandbox; 1 outside it | **Dropped for v1**: needs the camera entitlement. Revisit in 1.1 with the camera fallback |
| Display mirroring (`CGDisplayIsInMirrorSet`) | true, because this Mac mirrors its built-in display to a monitor all day | **Dropped**: everyday mirroring would keep Mochi quiet forever. Presentations are caught by the full-screen check |
| Full-screen front app (window bounds; no Screen Recording permission) | readable | Keep |
| Idle time (`CGEventSource`) | readable, no prompt | Keep |

**Motion access is only ever requested in onboarding's AirPods step and in Re-centre.** Starting motion is what shows the system prompt, and macOS ends a process that touches motion data without a usage string it can attribute. A debug run caught a game starting motion with no prompt context, so games now use the head only when access was already granted.

## AirPods checklist (needs your AirPods)

Run the frozen copy in `.build/Spike`, so rebuilding doesn't swap the app out from under the test:

```sh
open ".build/Spike/Posture Pet.app"
```

A leaf icon appears in the menu bar. Click it to open the Sensor Lab.

1. **Start.** Put your AirPods in, connected to this Mac. Click **Start recording** and allow motion access when macOS asks. "Stream" should become `live`, at about 25 Hz or more.
2. **Sign check.** Click **Begin**, then **Capture** three times as prompted (look at the screen, look down, tilt right). Both results should read **OK**.
3. **Background, 30 min.** Switch to another app and work normally. During that time:
   - watch about 5 minutes of full-screen video;
   - lock the screen (Control-Command-Q) for 2 minutes.

   Come back and look at **Samples per minute**: blue bars should be as tall as green ones.
4. **Window closed, 10 min.** Close the Sensor Lab window (recording continues), wait, then reopen it from the menu bar.
5. **Call, 2 min.** Make a FaceTime or Zoom call using the AirPods mic. Check that **Mic processes** lists the call app, and that motion keeps flowing.
6. **Disruptions.**
   - Take one AirPod out for 1 minute, then put it back.
   - Put both in the case for 1 minute, then back in.
   - Play music with Spatial Audio on for 1 minute.
   - If you have an iPhone nearby, let the AirPods switch to it, then switch back.
7. **Battery.** Note the AirPods battery level at the start and after 2 hours of recording.
8. **Report.** Click **Copy report** and paste it into the chat, along with the battery levels.

If step 3 shows short blue bars, run 10 more minutes with **Hold activity assertion** on, then copy the report again.

## Testing without AirPods

**Simulated AirPods** (debug builds only) feed head angles into `MotionHub` exactly where real AirPods samples arrive. Everything downstream is the real code: posture, mood, Mochi's pose, stats, nudges, games and calibration. `MotionHub(streamingEnabled: false)` guarantees that tests and snapshot runs never start real motion.

- **`make test`**: unit tests by feature.
  - The AirPods axes, checked against a physical head model, Core Motion's rotation matrices, and `CMDeviceMotion` itself (`HeadFrameTests`). Simulated samples are built from the same physics, so every simulated test below is physically right.
  - `MotionHub` over fake headphones (`MotionHubTests`): permission, warm-up, stalls, disconnects, errors, and onboarding through to a slump on the real AirPods code path. Only the pass-through to `CMHeadphoneMotionManager` (`CoreMotionHeadphones`) needs a device.
  - The engine end to end with simulated AirPods (`EngineTests`).
  - Arcade sessions with keyboard and head (`GameSessionTests`).
  - Rules: posture, breaks, nudges, mood and growth, games, head input.
  - Appearance; storage, settings and quiet; Pro, through StoreKitTest and `PosturePet.storekit`.

  Each test gets its own temporary data folder and settings (`Tests/TestRig.swift`).
- **`make test-report`**: runs the tests, renders Mochi from the real engine fed simulated AirPods, and opens `.build/TestReport/index.html`. The page shows every test grouped by feature (in Korean), the simulated frames with the engine's readings, the latest in-app demo result, and screen snapshots.
- **In the app**: right-click Mochi › **Debug** › **AirPods Simulation Demo…**. It plays a 13-step session while a checklist window shows each step passing:
  1. Connect AirPods.
  2. Save the sitting position.
  3. Sit tall.
  4. Tilt right.
  5. Tilt left.
  6. Slump slowly.
  7. Hold the slump for 2 minutes (shown at 12× speed).
  8. Get the posture bubble.
  9. Recover.
  10. Get the break invite.
  11. Steer Leaf Glide with your head.
  12. See the results.
  13. Take the AirPods out.

  Your real data is restored afterwards.

  To run it unattended in a separate copy without touching real data:

  ```sh
  open -n "<app>" --args -EphemeralState YES -AirPodsDemo YES
  ```

  It writes `Debug/AirPodsDemo.txt`.

## Running and debugging

- `make build`, then run `.build/DerivedData/Build/Products/Debug/Posture Pet.app`, or open the workspace (`make open`) and run the PosturePet scheme. Xcode's Run action uses `PosturePet.storekit` for local purchase testing.
- **First-launch test:** saved state lives outside the app, in `~/Library/Containers/com.miniapps.PosturePet`, so deleting or reinstalling the app keeps onboarding done. To start over: quit the app, delete that container, and run `tccutil reset All com.miniapps.PosturePet` so the motion prompt comes back. Launch the copy in `/Applications` directly; Launch Services also knows the build-folder copies.
- In debug builds, right-click Mochi and choose **Debug**:
  - Sensor Lab;
  - a posture simulator (fake AirPods with pitch and roll sliders);
  - Time ×60, to walk through a day in minutes;
  - add sitting time, take a break, add treats;
  - show any nudge;
  - set the growth stage;
  - toggle Pro;
  - show onboarding.
- Launch arguments (debug builds):

  | Argument | Does |
  | --- | --- |
  | `-RenderSnapshots YES` | Renders every mood, growth stage, menu bar icon and SwiftUI screen to PNGs in the container's `Application Support/Debug` folder, then quits. Uses throwaway state. |
  | `-RenderAppIcon YES` | Renders the AppIcon sizes from Mochi's geometry into `Debug/AppIcon`. |
  | `-RenderAppStoreShots YES` | Renders four marketing screenshots (headline + live panel) into `Debug/appstore-*.png` at 2880×1800; halve them for the 1440×900 slot. |
  | `-SmokeTest YES` | Drives the live app (panel and its tabs, paywall, bubble, a game round), logs each step to `Debug/SmokeTest.txt`, then quits. |
  | `-SpeakMood YES` | Mochi speaks its current mood line out loud two seconds after launch (the 9–18 minute timer is what does this in normal use). |
  | `-Recenter YES` | Opens the re-centre window as-is, to inspect its waiting guide without AirPods. |
  | `-RecenterSim YES` | Opens the re-centre window fed simulated AirPods samples (head swaying), so the live angle readouts can be seen without real AirPods. |
  | `-PetOriginX x -PetOriginY y` | Moves the desktop pet, to test how bubbles and the panel place themselves at every screen position. |
  | `-OpenPanel home`, `-ShowNudge breakInvite`, `-Play leafGlide` | Opens that surface at launch. |

- The snapshot renderer captures layers, so outlined pill buttons show faint vertical lines at their ends. That's a capture artifact; SwiftUI's own renderer draws them cleanly.

## App Review notes (draft for App Store Connect)

> Posture Pet is a menu bar companion. Click the creature in the menu bar to open its panel; right-click for the menu.
>
> **Head tracking uses AirPods.** It needs AirPods Pro, AirPods (3rd generation or later), AirPods Max or supported Beats. Motion data is processed on the Mac and never stored or transmitted, and the app has no account and no network features beyond StoreKit.
>
> **Without AirPods**, everything else works:
> - the break timer and its reminders;
> - the Today summary;
> - all three Neck Arcade games, played with the arrow keys or Space (Arcade tab, or "Play" on Home).
>
> To see a break reminder right away, open Settings in the panel and set "Remind me every" to 30 minutes.
>
> **Pro** is a one-time non-consumable ("posturepet.pro"). It unlocks Puddle Hop, Star Float and history beyond 7 days. Restore is in the paywall and in Settings.
>
> The app makes no medical claims; it encourages regular breaks and gentle movement.

## Before submitting

Verified on the Release build (2026-11-27): sandbox-only entitlements (`get-task-allow` comes from ad-hoc local signing and disappears with the distribution profile — confirm it on the archive), `LSUIElement`, `NSMotionUsageDescription`, category (healthcare-fitness), version 1.0.0, macOS 14 minimum, privacy manifest in the bundle, and the `.storekit` test file not shipped. All ten app icon slots are filled at the right sizes. Four marketing screenshots are in `.build/AppStore/` (2880×1800 and 1440×900; re-render with `-RenderAppStoreShots YES` after any UI change).

- Set `DEVELOPMENT_TEAM` and `BUNDLE_ID_PREFIX` in `Configs/MenuBarApp.yml` (see the README).
- **The AirPods checklist above is still open — complete it before submitting.** It decides whether head tracking works for a menu bar app in the background, which is the app's core promise.
- In App Store Connect:
  - create the non-consumable `posturepet.pro` and choose its price. The local test file uses $4.99.
  - Privacy nutrition label: **Data Not Collected**. `Resources/PrivacyInfo.xcprivacy` declares UserDefaults (CA92.1) and system boot time (35F9.1); there is no tracking.
  - Encryption: the app uses no custom encryption (standard Apple frameworks only) — answer "no" to non-exempt encryption.
- Keep marketing copy honest: Mochi "stays quiet when it can tell you're in a call or presenting". Screen sharing without a call or a full-screen app can't be detected.
