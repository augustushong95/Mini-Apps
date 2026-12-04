# Posture Pet — App Store Connect metadata (v1.0.0)

Fields to paste into App Store Connect when creating the app record.
Bundle ID: `com.miniapps.PosturePet` · SKU: `posturepet-1` · Primary language: English (U.S.)

## App Information

| Field | Value |
| --- | --- |
| Name | Posture Pet - Sit with Mochi |
| Subtitle | Posture buddy in your menu bar |
| Bundle ID | com.miniapps.PosturePet |
| Primary category | Healthcare & Fitness |
| Secondary category | Productivity |
| Minimum macOS version | 14.0 |
| Copyright | © 2026 Chiemezie Gbughemobi |
| Price | Free (with one-time Pro purchase) |

## Promotional Text (≤170 chars, editable anytime)

> Mochi sits in your menu bar, feels your slump through your AirPods, and asks for a break before your neck does.

## Description

Meet Mochi, a little creature who lives in your menu bar and sits with you all day.

If you wear AirPods while you work, Mochi can feel how you're sitting. Slouch for a few minutes and Mochi feels it too — it droops, asks you to sit tall, and brightens the moment you do. Put in long hours without a pause and Mochi invites you to take a break, then celebrates when you do.

NO AIRPODS? NO PROBLEM.
Everything works without them. Set a break interval, get gentle reminders with a proper wind-down, keep an eye on your Today summary, and play all three games with the keyboard.

NECK ARCADE
Three tiny games you steer with your head tilt — or the arrow keys:
• Leaf Glide — glide a leaf past thorns to gather dewdrops.
• Puddle Hop — hop across puddles before the rain fills them in.
• Star Float — drift a balloon up the night hillside, catching stars.

MOCHI HAS FEELINGS
Mochi is not a status light. It starts every day needing a little care, flinches before it smiles, and remembers how bad a bad stretch got. Keep at it and the plant on Mochi's head grows through eight stages, from Seedling to Golden Bloom.

IT'S YOUR MACHINE, AND YOUR DATA
Mochi waits itself out while you're in a call or a full-screen app, stays out of the way while you drag it around, and keeps every posture signal on this Mac — nothing is collected, transmitted, or saved. No account, no analytics, no network beyond the App Store purchase itself.

POSTURE PET PRO
A single one-time purchase unlocks Puddle Hop and Star Float (Leaf Glide is always free) and your history beyond the last 7 days. No subscription. Restore anytime from the paywall or Settings.

HEAD TRACKING REQUIREMENTS
Head tracking needs AirPods Pro, AirPods (3rd generation or later), AirPods Max, or supported Beats. Motion is read only while you choose to start it, and the Mac's microphone and camera are never touched.

Posture Pet encourages regular breaks and gentle movement. It is a companion, not a medical device, and makes no medical claims.

## Keywords (≤100 chars)

> posture,airpods,break timer,menu bar,desk health,neck,stretch,reminder,mac pet,ergonomics,wellness

## What's New in This Version (1.0.0)

> First release. Mochi moves into your menu bar: posture mirroring with AirPods, break reminders with wind-down, the three-game Neck Arcade, a Today summary, and a one-time Pro purchase.

## URLs

| Field | Value | Note |
| --- | --- | --- |
| Support URL | PLACEHOLDER — propose https://github.com/augustushong95/posturepet/issues (or a Pages page) | must be live before review |
| Marketing URL | optional — omit for v1 | |
| Privacy Policy URL | PLACEHOLDER — see PrivacyPolicy.md; host on GitHub Pages | must be live before review |

## App Review Information

Notes to the reviewer (paste as-is):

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

- Demo account: not needed (no account system).
- Contact info: PLACEHOLDER (name, phone, email).

## Privacy Nutrition Label

- **Data Not Collected** (no data is collected off the device).
- Declared in `Resources/PrivacyInfo.xcprivacy`: UserDefaults (CA92.1), system boot time (35F9.1) — required-reason API declarations, not tracking.

## In-App Purchase (create in App Store Connect before review)

| Field | Value |
| --- | --- |
| Product ID | posturepet.pro |
| Type | Non-Consumable |
| Reference name | Posture Pet Pro |
| Price | $4.99 (matches the local `PosturePet.storekit` test config) |
| Display name | Posture Pet Pro |
| Description | One-time purchase: unlocks Puddle Hop, Star Float, and history beyond 7 days. |
| Review screenshot | screenshot of the paywall (capture from the app before submission) |
| Review notes | Leaf Glide is free; the paywall and Settings both have Restore. |

## Version release options

- **Manually release** after the AirPods background check and a TestFlight pass, or
- Automatic release — the AirPods check should still gate the "Submit for Review" click.
