# Settings Sidebar and Transcript History Design

## Goals
1. Replace the Settings window's top tabs with a sidebar layout containing **General**, **Models**, **Dictionary**, and **History**.
2. Persist the last 20 completed transcriptions across launches, newest first.
3. Show each history entry's **Original** (raw ASR) text and **Corrected** (final delivered) text via a toggle.
4. Store and play back the original microphone audio for each history entry.
5. Record which foreground app received the delivered text, and how it was delivered.
6. Preserve all existing settings controls, callbacks, model/dictionary features, and tests.

## Non-Goals
- Model expansion (Whisper install/select, Moonshine Tiny Q8, Shruti Hindi) is a separate design.
- Editing or re-inserting history text.
- Cloud sync, export, search, or history beyond the last 20 entries.
- Audio compression, trimming, or waveform display.

## User Experience

### Settings window
- Resizable window, roughly `840 × 620`, minimum `760 × 560`, title `Speaky Settings`.
- Left sidebar (~190 px) with an app icon/name/version header and a source-list style `NSTableView`:
  - General
  - Models
  - Dictionary
  - History
- Right content area switches panes without rebuilding controls. Each pane is scrollable; the Models and Dictionary tables stay inside their own scroll views.
- **General** is regrouped into clear sections: input/trigger settings, text/formatting options, grammar cleanup, feedback/startup, and permissions/model status. All existing controls, sync logic, and callbacks remain intact.

### History pane
- Two-column split view inside the History pane:
  - **Left list**: last 20 entries, newest first. Each row shows a corrected-text preview plus date/time and target app. A footer shows the entry count and a `Clear History` button.
  - **Right detail**: date/time, delivery metadata (`Pasted into <App>` or `Copied to clipboard`, with bundle ID when available), an `Original | Corrected` segmented toggle, a read-only scrollable text view, a `Play`/`Stop` audio button with duration, and a `Delete` button.
- Empty state: centered message (`No transcriptions yet`) and disabled detail controls.
- Default detail view is **Corrected**; selecting another entry resets the toggle to Corrected.
- Deleting an entry removes its metadata and audio file. Clearing history asks for confirmation and removes all entries and audio files.
- Playback stops when the selection changes, the entry is deleted, history is cleared, or the Settings window closes.
- If an audio file is missing, the Play button is disabled and the detail view indicates the recording is unavailable.

## Architecture and Components

### `TranscriptHistoryEntry`
Value object representing one history record:
- `entryID` (`NSString`, UUID)
- `createdAt` (`NSDate`)
- `rawText` (`NSString`): engine's final text trimmed of surrounding whitespace, before filler removal, self-correction, dictionary, formatting, or grammar cleanup.
- `correctedText` (`NSString`): final output passed to delivery.
- `audioFileName` (`NSString`, nullable): `<entryID>.wav`.
- `audioDurationSeconds` (`double`)
- `targetAppName` (`NSString`, nullable)
- `targetAppBundleID` (`NSString`, nullable)
- `deliveryOutcome`: `pasted` or `copiedToClipboard`.

### `TranscriptHistoryStore`
New pure-Foundation module `src/TranscriptHistoryStore.h/.m`, testable without AppKit UI.

- Default root: `~/Library/Application Support/Speaky/history`.
- Layout:
  - `history.json`: metadata array, version `1`.
  - `audio/<entryID>.wav`: one 16 kHz mono 16-bit PCM WAV per entry.
- Initializer accepts an optional root URL so tests can use a temporary directory.
- Public behavior:
  - Load existing metadata on init; tolerate a missing/corrupt file by starting empty and logging.
  - Expose an immutable snapshot of entries ordered newest first.
  - Add an entry from raw text, corrected text, captured Float32 PCM, target app info, and delivery outcome. Appending enforces the 20-entry cap, removes evicted entries from metadata, and deletes evicted audio files.
  - Delete a single entry and its audio; clear all entries and all audio files.
  - Resolve an entry's audio URL and whether the file exists.
  - Notify the caller asynchronously on the main queue when a new entry finishes persisting.
- Internal mutations are serialized on a private queue; in-memory access is synchronized so UI reads and background writes remain safe.

### `SettingsWindowController`
- Refactored window/controller shell to use a source-list sidebar and content container while retaining the existing controller callbacks and methods.
- Initializer receives the shared `TranscriptHistoryStore` in addition to settings and model store.
- Adds History list/detail controls, reloads from the store when shown or when a new entry is saved, and owns `AVAudioPlayer` for playback.
- Existing General, Models, and Dictionary control actions remain unchanged; only container/layout code moves.

### `AppDelegate`
- Owns the shared `TranscriptHistoryStore` and creates it at launch.
- Accumulates recorded gain-processed Float32 PCM from `AudioCapture` during each session under a lock; clears it at session start, on cancel, or after delivery.
- In `finishDelivery`, before delivering, captures `NSWorkspace.sharedWorkspace.frontmostApplication` for `localizedName` and `bundleIdentifier`.
- Records `pasted` when `TextInjector insertText:...` is called, or `copiedToClipboard` when Accessibility is unavailable and text is copied instead.
- Saves history only when `finalOutput` is non-empty. Raw ASR is captured from the engine completion's `finalText` before cleanup. The recording PCM and store completion reload the Settings History pane if it exists.

## Audio Details
- Source audio is the same gain-processed, 16 kHz mono Float32 PCM sent to ASR.
- WAV writer converts Float32 samples to signed 16-bit little-endian PCM with clamping, and writes a standard RIFF/WAVE header (PCM format 1, 1 channel, 16000 Hz, 16 bits).
- Duration is `frameCount / 16000.0`.
- Conversion and file writing run on the history store's serial queue, not the audio callback or UI thread.
- If no PCM is available or writing fails, the entry is still saved with no audio file and playback disabled for that entry.

## Persistence Details
- `history.json` uses `NSJSONSerialization` with atomic writes. Each entry stores camelCase keys matching the fields above and `deliveryOutcome` as `"pasted"` or `"copied"`.
- Audio filenames are generated from the UUID only; no user text is used in paths.
- On load, malformed entries are skipped individually; a completely invalid file is treated as empty.
- Deletion and eviction ignore missing audio files; filesystem errors are logged without crashing.
- Metadata and audio are always bounded to the most recent 20 entries; clearing history removes the entire audio directory contents.

## Error Handling
- Audio write failure: log, keep metadata entry without audio, disable playback.
- Metadata write failure: log and keep runtime state usable.
- Missing audio file: show recording unavailable and disable Play.
- Corrupt metadata: log and start with empty history without deleting files.
- Playback failure: reset button state and log the error.

## Testing
Add `TranscriptHistoryStore` tests to `tests/test_main.m` using a temporary root directory:
1. Adding an entry creates metadata, a valid 16 kHz mono 16-bit WAV header, and matching duration; raw/corrected text, target app, and delivery outcome round-trip.
2. Reloading a new store instance restores entries in newest-first order with all fields.
3. Adding 21 entries keeps 20, removes the oldest entry, and deletes the oldest WAV while preserving newer audio.
4. Deleting an entry removes its audio; clearing removes all entries and WAV files.
5. Missing audio file remains an entry but reports audio unavailable.
6. Corrupt `history.json` loads as an empty history.
7. Existing smart-formatting, settings, model, dictionary, and grammar tests still pass.

Run `make test` and `make app` after implementation. Manually smoke-test sidebar switching and audio playback.

## Files
- New: `src/TranscriptHistoryStore.h`, `src/TranscriptHistoryStore.m`
- Modified: `src/AppDelegate.m`
- Modified: `src/SettingsWindowController.h`, `src/SettingsWindowController.m`
- Modified: `tests/test_main.m`
- Modified: `Makefile` (add history store to `CORE_SRCS`)

## Acceptance Criteria
- Sidebar Settings window contains General, Models, Dictionary, and History and preserves all existing functionality.
- Completing a dictation stores its raw ASR text, final delivered text, target app, delivery outcome, and playable WAV; canceling or producing empty output stores nothing.
- History survives app relaunch, displays newest first, is capped at 20, and deletes audio when entries are evicted or cleared.
- Original/Corrected toggle shows the correct text; Play/Stop controls the stored recording; missing audio degrades gracefully.
- `make test` and `make app` succeed.
