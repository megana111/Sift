# AI Extraction

## Hybrid pipeline

1. Local OCR (Vision, accurate mode)
2. Local metadata (URLs, emails, dates candidates)
3. Cloud AI receives OCR text and optionally a resized JPEG (≤1280px)
4. Model returns structured JSON only
5. Local validation of enums, dates, confidence
6. DraftItems created for user review — never auto-approved

## System prompt (summary)

Extract zero or more actionable/reference items. Categories: application, event, place, product, content, task. Do not invent facts. Mark inferred dates. Prefer search queries over invented official URLs. Return valid JSON only.

## Context passed to the model

- Current date
- Time zone: the device's current time zone
- OCR text
- Optional compressed image
- Source type

## Schema

See `AIModels.swift` (`AIExtractionResponse` / `AIExtractedItem`). Key fields include title, category, due dates with inference flags, evidence_text, suggested_search_query, suggested_collection_names, and confidence.

## OCR-only mode

When no API key is configured (or OCR-only is enabled), `OCROnlyProcessingService` builds a minimal draft from the first lines of OCR text. For images, leading status bar lines (clock, battery, network) are skipped. Due dates come from calendar dates ("January 20, 2027", "20 Jan at 5 PM", "1/20/2027", "2027-01-20") or relative phrases ("tomorrow", "in 2 weeks", "Friday"); a date after a word like "due" or "closes" is preferred. Numeric dates are read month first. Review is still required.

## Provider setup

1. Open Settings → AI
2. Paste OpenAI API key (stored in Keychain only)
3. Tap Validate
4. Choose model (default `gpt-4o-mini`)
5. Optionally disable image upload

Never commit API keys. Never store them in UserDefaults or SwiftData.
