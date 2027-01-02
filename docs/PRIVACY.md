# Privacy

## On device

- OCR via Apple Vision
- SwiftData persistence
- Media files in Application Support
- API keys in Keychain
- Duplicate detection
- Local search

## Sent off device (only when configured)

When OCR-only mode is off and the chosen provider has an API key, Sift sends to that provider only (Anthropic for Claude, or OpenAI):

- OCR text and links
- Optionally a resized/compressed screenshot

Sift does not train models on your content. Keys are never logged. Production logs redact request/response bodies and never include full OCR or note text.

## Permissions

| Permission | When | Why |
|------------|------|-----|
| Photos | Import / scan | Read screenshots you choose or newly created screenshots |
| Notifications | After first approved deadline | Remind before due dates |

Notifications are **not** requested during onboarding.

## User controls

- OCR-only mode
- Image upload toggle
- Media retention policy
- Export JSON
- Delete all local data

## Claims we do not make

- Full Apple Notes library access
- Continuous real-time screenshot monitoring
- Uploading your entire Photos library automatically
