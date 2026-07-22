# Apple Notes Integration

Sift **cannot** read the Apple Notes database. iOS does not provide a public API for third-party apps to access all notes.

## Supported paths

### 1. Share Sheet

1. Open a note in Apple Notes
2. Tap Share
3. Choose **Save to Sift**
4. Optionally add a title → Save

The Share Extension writes a JSON payload into the App Group container (`group.com.siftapp.ios`). The main app ingests payloads on launch.

### 2. Shortcuts + App Intents

Create a Shortcut:

1. **Receive** text (or Get Contents of Note / Ask for Input)
2. Run **Add Note to Sift** (pass note text + optional title)
3. Optionally open Sift

Available intents:

- Add Text to Sift
- Add URL to Sift
- Add Note to Sift
- Process Sift Inbox

## App Group

Both the main app and Share Extension must enable App Groups with:

```text
group.com.siftapp.ios
```

Pending payloads live in `PendingImports/`. Shared images live in `SharedMedia/`.
