# Sift Architecture

## Overview

Sift is a native iOS app (SwiftUI + SwiftData) that turns screenshots, shared notes, URLs, and text into reviewable, source-backed tasks and collections.

## Layering

```
App / Features (SwiftUI)
        ↓
AppEnvironment (DI, settings, coordinators)
        ↓
Services (AI, OCR, Photos, Queue, Search, Notifications, Storage, Keychain)
        ↓
SwiftData models + Application Support media files + App Group payloads
```

## Key components

| Component | Role |
|-----------|------|
| `ProcessingCoordinator` | Persistent import queue; one-at-a-time OCR → AI → DraftItems |
| `AIProcessingService` | Provider-agnostic extraction (`ClaudeProcessingService`, `OpenAIProcessingService`, OCR-only fallback) |
| `OCRService` | On-device Vision text/QR/URL extraction |
| `MediaStore` | App-controlled image storage, thumbnails, AI-resized uploads |
| `ShareImportService` | Ingests App Group payloads from Share Extension / App Intents |
| `DuplicateDetectionService` | Hash / URL / OCR similarity flags (never silent delete) |
| `NotificationService` | Confirmed-deadline reminders (7-day / 1-day defaults) |
| `WebSearchService` | Optional official-link search; disabled when unconfigured |

## Data flow

```
Import (Photos / Share / Intent / Manual)
  → SourceItem (queued)
  → OCR + local metadata
  → AIExtractionResponse (0..N items)
  → DraftItem(s) awaiting review
  → User approval
  → SiftTask + optional CollectionMembership + ReminderRecord
```

## Extension points

- Swap AI providers by conforming to `AIProcessingService`
- Swap search providers via `WebSearchService`
- Cloud sync can later mirror SwiftData models without rewriting features
- Semantic search can wrap `LocalSearchService` later

## Concurrency

- Heavy OCR / image work runs off the main actor
- Queue processing is actor-isolated with a concurrency limit of 1
- SwiftData mutations occur on the main context via pipeline helpers
