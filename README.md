# Sift

Sift is a native iPhone app that turns screenshots, shared Apple Notes, links, and saved text into structured, source-backed tasks and collections.

**Location:** `/Users/megana/Desktop/Sift`

## Features

- Import screenshots (Photos picker + scan for new screenshots)
- Share Extension for text, URLs, and images (including from Apple Notes)
- App Intents / Shortcuts: Add Text, Add URL, Add Note, Process Inbox
- On-device OCR (Vision)
- OpenAI structured extraction (replaceable provider) with OCR-only fallback
- Multi-item drafts from one source; user review required before save
- Tasks, Today, Collections, Dashboard inbox overview
- Confirmed-deadline reminders (7-day / 1-day defaults)
- Optional official-link search (disabled until configured)
- Duplicate detection (hash / URL / OCR similarity) without silent deletion
- Local SwiftData persistence, Keychain API keys, JSON export / wipe

## Architecture

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

```
Sift/                 Main app (SwiftUI + SwiftData)
SiftShareExtension/   Share capture → App Group payloads
SiftTests/            Unit tests (Swift Testing)
SiftUITests/          UI tests
docs/                 Architecture, AI, Notes, Privacy, Testing
```

Core pipeline: **Import → SourceItem (queue) → OCR → AI → DraftItem(s) → Review → SiftTask**

## Requirements

- Xcode 16+ (developed with Xcode 26 / iOS 17 deployment target)
- iOS 17.0+
- Apple Developer team for device install and App Groups
- Optional: OpenAI API key
- Optional: Search API endpoint + key

## Setup

### 1. Open the project

```bash
open /Users/megana/Desktop/Sift/Sift.xcodeproj
```

### 2. Signing

1. Select the **Sift** target → Signing & Capabilities
2. Choose your Team
3. Confirm bundle ID `com.megana.sift`
4. Repeat for **SiftShareExtension** (`com.megana.sift.share`)

### 3. App Groups (required for Share / Intents)

Both targets need:

```text
group.com.siftapp.ios
```

Entitlements files already declare this. In Xcode, confirm the capability is enabled for both targets with the same group ID. If your Team cannot use that exact group string, change it in:

- `Sift/Sift.entitlements`
- `SiftShareExtension/SiftShareExtension.entitlements`
- `Sift/Services/Storage/AppGroupConstants.swift`
- `SiftShareExtension/SharePayload.swift` / Share extension constants
- App Intent writer in `Sift/AppIntents/SiftAppIntents.swift`

### 4. OpenAI key

1. Run the app → complete onboarding or open **Settings → AI**
2. Paste your key → **Validate**
3. Key is stored only in the Keychain (`com.megana.sift`)
4. Or choose **Skip and use OCR-only**

Never commit keys. Never put keys in source, UserDefaults, or SwiftData.

### 5. Search provider (optional)

Settings → Search: paste API key and configure endpoint used by `ConfigurableURLSearchService`.  
If unset, official-link search stays disabled; the rest of the app works.

### 6. Photos

Grant Photos access when importing or scanning. Sift does not upload your full library.

### 7. Notifications

Permission is requested after the first approved task with a **confirmed** deadline — not during onboarding.

## Apple Notes

Sift cannot read the Notes database. Use Share Sheet or Shortcuts. Details: [docs/APPLE_NOTES_INTEGRATION.md](docs/APPLE_NOTES_INTEGRATION.md).

## Run on Simulator

1. Open `Sift.xcodeproj` in Xcode
2. Select an iPhone simulator
3. Product → Run

## Install on a physical iPhone

1. Connect the iPhone, trust the computer
2. Select your device as the run destination
3. Ensure Signing Team is set for app + Share Extension
4. Product → Run
5. On device: Settings → General → VPN & Device Management → trust developer if needed

## Testing

```bash
cd /Users/megana/Desktop/Sift
xcodebuild test -project Sift.xcodeproj -scheme Sift \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```

Or Product → Test in Xcode. See [docs/TESTING.md](docs/TESTING.md).

## Privacy

OCR runs on-device. Cloud AI receives OCR text and optionally a resized image only when configured. See [docs/PRIVACY.md](docs/PRIVACY.md).

## Known limitations

- No continuous real-time screenshot monitoring (scan on open / manual scan)
- No silent full Apple Notes access
- Official-link search requires a configured provider
- App Group ID must match your Team’s allowed groups
- Empty App Icon slot — add a 1024×1024 icon before App Store submission
- Cloud sync, accounts, subscriptions deferred

## Deferred features

Accounts, cloud sync, web dashboard, Android, browser extension, collaboration, semantic vector search, App Store payments.

## Manual Xcode checklist

- [ ] Signing team for Sift + Share Extension
- [ ] App Group `group.com.siftapp.ios` on both targets
- [ ] Photos & Notifications usage strings present (`Info.plist`)
- [ ] Run once on device/simulator and complete onboarding
- [ ] Optional: add App Icon asset
