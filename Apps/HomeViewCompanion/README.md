# HomeView iPhone companion

An independent iPhone prototype for capturing a room, marking fixtures, and mapping simulated smart lights onto the photo. It does not modify or launch the existing Mac simulator.

Open `HomeViewCompanion.xcodeproj`, select **HomeViewCompanion**, and run on an iPhone Simulator or iPhone. iOS 18 or later. Select your own signing team before running on a physical phone.

## Interface

The iPhone companion follows the Home app’s hierarchy: a full-screen meadow wallpaper, large home title, compact status categories, room sections, glass toolbar and room menu, a single Home navigation stack, and grouped setup sheets. The meadow is an original generated asset bundled with the app, not an extracted Apple asset.

The Home tab uses one photo card per room to avoid an ever-growing dashboard of accessory buttons. Tap the photo to open its room; the independent bulb button in its bottom-right corner toggles that room’s lights without navigating. The photo has no separate arrow button. Open a room to tap fixtures directly or use its two-column light controls. The Lights category opens all room lights. A glass bulb button in the photo’s bottom-right corner toggles all of that room’s lights, using the same treatment as the Mac HomeView. Long-press a saved room to remove it. Home is the only main screen; Automation and Discover tabs are omitted.

Bedroom 1, Bedroom 2, and Bathroom 1 are saved on first launch, in that order. Bedroom 1 uses the same four original lighting-state photos and two fixture positions as the Mac HomeView. All three rooms support independent lights, mapping, and removal. Bathroom 1 reuses the Mac photos, ceiling/sconce positions, and compact relighting masks, including the left sconce’s mirror reflection. The toolbar’s plus button opens Apple’s native camera capture UI on a physical iPhone. Simulator has no camera and opens the native Mac file chooser directly; it does not render a camera imitation.

## Wallpaper and appearance

Home Settings includes **Take Photo…**, **Choose from Existing**, preset thumbnails, and a full-screen preview with cancel and confirm. A confirmed choice is saved locally and shared by the home and room backgrounds. Confirming a selection returns directly to Home Settings with its updated wallpaper thumbnail visible. Imported-photo previews have Cancel, a droplet button to toggle photo blur, and Confirm. The confirmed sharp/blur choice is persisted with the original photo; cancelling leaves the previous setting unchanged. There is no full-screen glass layer over any wallpaper. Built-in wallpapers keep their original appearance. The collapsed toolbar uses clear Liquid Glass over wallpaper, then regular Liquid Glass and semantic primary foreground styling over scrolled content. The expanded text menu uses native regular Liquid Glass and semantic foreground styling so the system maintains contrast against the actual backdrop, rather than a color sampled from the wallpaper. This follows Apple’s [Materials guidelines](https://developer.apple.com/design/human-interface-guidelines/materials). The capsule and expanded menu share one continuous native glass transition, with no timed intermediate circle. Outside taps, upward/downward swipes, and native scroll tracking dismiss it. Reduce Motion uses a short fade instead of a spatial morph. Room photos remain clear for marking. The photo bulb is yellow whenever any room light is on, and white when all are off. Cancelling leaves the previous wallpaper unchanged. Settings and setup sheets follow the system light/dark appearance; the photo-based screens use white labels over their wallpaper.

In iOS Simulator, image import uses a native Mac file chooser through the local development helper `Tools/SimulatorPhotoPicker.py`. Xcode’s Run pre-action starts it automatically for Simulator through `Tools/StartSimulatorPhotoPicker.sh`. The development service runs independently of Xcode and terminal sessions for the current Mac login. It listens only on `127.0.0.1:49731`, accepts image requests from this companion, and returns only the file explicitly selected in the picker. Requests have unique IDs: closing a requesting screen cancels its chooser, and a new request replaces a stale chooser instead of failing busy. Old-request cleanup cannot close a newer chooser. For direct Simulator launches, start it once with `/bin/sh Tools/StartSimulatorPhotoPicker.sh`. Physical iPhones use the native Photos picker, with no helper dependency.

## Try the flow

1. Tap the toolbar’s **+** to open the camera directly.
2. On iPhone, take a photo using Apple’s native camera controls. Simulator directly opens the native Mac image chooser. The earlier custom viewfinder, shutter, lens toolbar, and sweep capture have been removed.
3. Tap to mark small fixtures, or trace a circle or any freehand shape around a larger one. The gesture selects the marking style automatically; there is no mode switch. Traced outlines are saved with their fixtures. Rename marks, move their markers, remove marks, and undo changes.
4. Continue to the preview. Tap a simulated accessory to show a simulated blink, then drag it onto a fixture marker. Selecting the accessory and tapping a marker also works. Each accessory can be linked to one fixture in a room.
5. Use the top-right checkmark, name the room, and tap **Done**. Partial mapping is supported. Saved photos and mappings survive relaunch.

The demo uses a bundled on/off photo pair and local Core Image compositing. Imported photos retain their original appearance while their markers and assignments are previewed. The preparation step normalizes and resizes the image; it does not claim to run AI generation.

## Prototype boundaries

- All accessory blink, state, and confirmation actions are simulated; no HomeKit permissions or real bulbs are used.
- Rooms are stored locally in the app's Application Support directory. Camera-photo metadata is not copied into the saved JPEG.
- The default-on automatic HomeView display preference is saved, but real HomeView discovery, delivery, and CloudKit synchronization are not connected. The UI does not report a successful sync.
- Native camera capture requires a physical iPhone and has been compiled for device but not hardware-tested here. Simulator uses the native Mac picker. UI tests inject a sample photo with a Debug-only launch argument; the shipping UI has no sample camera screen.
- The existing Mac AI processor is deliberately not coupled to this app yet.

## Validation

UI tests cover single-screen Home navigation, wallpaper confirm/cancel and persistence, room light controls and the photo bulb toggle, actual drag-and-drop mapping, tap-to-map, partial saving, default-on display preference, relaunch persistence, camera entry, fixture addition, automatic tap/freehand marking, and Undo.

```sh
xcodebuild test -project HomeViewCompanion.xcodeproj -scheme HomeViewCompanion \
  -destination 'platform=iOS Simulator,name=iPhone 17e,OS=27.2' \
  -derivedDataPath /tmp/homeview-companion-build CODE_SIGNING_ALLOWED=NO
```

Picker recovery regression checks: `python3 Tools/test_picker_recovery.py`.
