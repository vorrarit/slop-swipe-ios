# Slop Swipe Keyboard (iOS)

iOS port of the Android keyboard: a host app (settings, my words, import/export) and a keyboard extension with Thai/English swipe typing.

```
ios/
  SwipeCore/        Swift package, no UIKit: decoder, layouts, key geometry, text tracker, user dictionary, settings
  Keyboard/         keyboard extension (UIInputViewController, KeyboardView, CandidateBar)
  App/              host app (SwiftUI): setup, try-it field, my words, import/export, options
  UITests/          simulator smoke test (switches to the keyboard, swipes the space bar, swipes a word)
  Resources/        dict_th.tsv, dict_en.tsv, parity*.json  (copied by tools/gen_android_assets.py)
  project.yml       XcodeGen spec; SlopSwipeKeyboard.xcodeproj is generated and git-ignored
```

## Build and test

```sh
brew install xcodegen                      # once
cd ios/SwipeCore && swift test             # decoder parity with Python + geometry/tracker/dictionary tests (macOS, no simulator)
cd ..; xcodegen generate
xcodebuild -project SlopSwipeKeyboard.xcodeproj -scheme SlopSwipeKeyboard -destination 'generic/platform=iOS Simulator' build
```

To run on a device: open the project in Xcode, set your team on both targets, keep the App Group `group.com.bitfactory.slopswipekeyboard`
(or change it in `SharedSettings.appGroup` and both `.entitlements`). Enable it in Settings > General > Keyboard > Keyboards > Add New Keyboard.
Full Access is not needed.

## Keeping it in sync with Android and Python

The layout (`Layout.swift`, `KeyboardModel.swift`) and decoder (`Decoder.swift`) mirror `swipe_decoder/` and the Android `Layout.kt`/`KeyboardView.kt`.
After changing the layout: edit `layout.py`, `Layout.kt` and `Layout.swift` together, run `python3 tools/gen_android_assets.py` (it also refreshes `ios/Resources`), then `swift test`.

## Differences from Android (iOS limits)

- No underlined composing text: keyboard extensions cannot set it. The last swiped word (with its space) is remembered instead, so Backspace removes it whole and another candidate replaces it in place, as long as the cursor has not moved.
- Hand-typed words: shown in the strip above the keys, long-press to add to my words (the text in the app cannot be long-pressed by a keyboard).
- A globe key is added to the bottom row only where iOS requires it (`needsInputModeSwitchKey`) and on iPad only while docked: the floating iPad keyboard has the system's globe at the bottom left (while `needsInputModeSwitchKey` still reports true), but the docked one has none. Floating is detected from the view width vs the screen width.
- Floating keyboard (iPad only): the key area follows the width the system gives; row height is capped (`KeyboardView.maxRowPx`) so wide keyboards stay reachable.
- Left/right-handed is iPhone only (hidden and ignored on iPad: use the floating keyboard). Pinching our keyboard does not float it (system limit, Gboard too): float with the system keyboard first, then switch.
- Not done yet: Crashlytics (needs Full Access to upload).

## Not verified

Only simulator checks on iPhone (keyboard shows, space-bar language switch, an English swipe gives the expected candidates). Not tried on a device or on iPad, including the floating keyboard; haptics and real-finger accuracy are untested.
