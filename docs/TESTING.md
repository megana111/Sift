# Testing

## Unit tests (`SiftTests`)

Cover:

- AI JSON decoding and invalid responses
- Relative date parsing
- URL normalization
- Duplicate detection
- Draft approval mapping
- Queue recovery (stuck `processing` → `queued`)
- Keychain wrapper (in-memory double in tests)
- Search result ranking
- Zero-item and multi-item extraction scenarios
- Share payload ingestion

## UI tests (`SiftUITests`)

Happy path:

```text
Create manual task → appears in Tasks
```

Full AI path (requires key / mock injection) is covered at unit level for draft → approve → task.

## Running tests

```bash
cd /Users/megana/Desktop/Sift
xcodebuild test \
  -project Sift.xcodeproj \
  -scheme Sift \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```

Or use Product → Test in Xcode.

## Mocks

`MockAIProcessingService` is for tests and previews only. Production uses Claude or OpenAI when configured, otherwise OCR-only.
