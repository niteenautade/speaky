# Settings Sidebar and Transcript History Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the Settings tab layout with a sidebar and add a persistent 20-entry transcript history with raw/corrected text, original audio playback, and target-app metadata.

**Architecture:** A pure-Foundation `TranscriptHistoryStore` owns `history.json` and 16 kHz mono WAV files under `Application Support/Speaky/history`. `AppDelegate` accumulates recorded PCM, captures the foreground app before delivery, and appends completed transcripts. `SettingsWindowController` moves to a sidebar shell and adds a split History pane with `AVAudioPlayer` playback.

**Tech Stack:** Objective-C (ARC), AppKit, AVFoundation, Foundation JSON/WAV I/O, existing Makefile build/test runner.

**Spec:** `docs/superpowers/specs/2026-12-31-settings-sidebar-and-transcript-history-design.md`

## Global Constraints

- Deployment target remains macOS 11.0; do not add third-party dependencies.
- Preserve all existing Settings controls, model/dictionary features, and callbacks.
- Do not revert or overwrite pre-existing uncommitted WIP in the working tree.
- History newest first, maximum 20 entries; evicting or clearing deletes audio files.
- Raw text = trimmed engine `finalText` before cleanup/formatting; corrected text = final delivered output.
- Audio = 16 kHz mono 16-bit PCM WAV; root = `~/Library/Application Support/Speaky/history`.
- `history.json` schema version is `1`; delivery outcomes serialize as `"pasted"` or `"copied"`.
- Settings window starts ~840 × 620, minimum 760 × 560, with General, Models, Dictionary, History.
- Do not commit unless the user explicitly asks; omit commit steps during implementation.

## Review Focus

- Concurrent audio buffer appends and stop/clear must not crash, race, or lose the final audio buffer.
- Async history writes must complete on the main queue without deadlocking tests or UI updates.
- Eviction/clear must delete only audio files inside the history audio directory; unsafe metadata filenames must be rejected.
- Missing or corrupt metadata/audio must load degraded history and disable playback rather than crash.
- Canceled/empty dictations must not create entries; clipboard fallback must record target app and `copied` outcome.

---

### Task 1: TranscriptHistoryStore and WAV persistence

**Files:**
- Create: `src/TranscriptHistoryStore.h`
- Create: `src/TranscriptHistoryStore.m`
- Modify: `Makefile` (`CORE_SRCS`: add `src/TranscriptHistoryStore.m`)
- Test: `tests/test_main.m` (add `TestTranscriptHistoryStore`, register before `SelfCorrectionDetector` test or at end)

**Interfaces:**
- Consumes: `AppLogger.h` (`TinyLog`), existing test runner.
- Produces:
  - `typedef NS_ENUM(NSInteger, TranscriptDeliveryOutcome) { TranscriptDeliveryOutcomePasted = 0, TranscriptDeliveryOutcomeCopiedToClipboard = 1 };`
  - Immutable `TranscriptHistoryEntry` readonly properties: `entryID`, `createdAt`, `rawText`, `correctedText`, `audioFileName`, `audioDurationSeconds`, `targetAppName`, `targetAppBundleID`, `deliveryOutcome`.
  - `TranscriptHistoryStore`:
    - `- (instancetype)initWithRootDirectory:(nullable NSURL *)rootDirectory;`
    - `- (instancetype)init;`
    - `@property (nonatomic, copy, readonly) NSArray<TranscriptHistoryEntry *> *entries;`
    - `- (nullable NSURL *)audioURLForEntry:(TranscriptHistoryEntry *)entry;`
    - `- (BOOL)hasAudioForEntry:(TranscriptHistoryEntry *)entry;`
    - `- (void)addEntryWithRawText:(NSString *)rawText correctedText:(NSString *)correctedText floatPCM16kMono:(nullable NSData *)pcm targetAppName:(nullable NSString *)targetAppName targetAppBundleID:(nullable NSString *)targetAppBundleID deliveryOutcome:(TranscriptDeliveryOutcome)outcome completion:(nullable void (^)(TranscriptHistoryEntry * _Nullable entry))completion;`
    - `- (void)removeEntryWithID:(NSString *)entryID;`
    - `- (void)clearAllEntries;`
  - Default init uses Application Support/Speaky/history.

- [ ] **Step 1: Write failing store tests in `tests/test_main.m`**

Add `#import "TranscriptHistoryStore.h"` and a helper that creates a temp root and waits for async completion by pumping `NSRunLoop` until the completion fires (timeout 5 s; assert non-nil). Add assertions covering:
1. Adding 0.1 s PCM (1600 Float32 frames, amplitude 0.5) with raw `"hello uh world"`, corrected `"Hello world."`, app `"Safari"`, bundle `"com.apple.Safari"`, outcome pasted: `entries.count == 1`, all fields match, audio file exists, first 4 WAV bytes are `"RIFF"`, channels=1, sampleRate=16000, bits=16, duration ≈ 0.1, file length = 44 + 3200 bytes.
2. New store from same root reloads one entry with identical fields/outcome.
3. Adding 21 entries keeps newest 20, oldest `entryID` absent, oldest WAV path removed, newest WAV exists.
4. `removeEntryWithID:` removes entry and audio; `clearAllEntries` leaves zero entries and no WAV files.
5. Deleting an entry's WAV then checking `hasAudioForEntry:` returns NO while `audioURLForEntry:` still returns the path; reload retains the metadata entry with missing audio.
6. Writing invalid JSON into `history.json` and creating a new store yields `entries.count == 0`.
7. Metadata entry with `audioFileName` equal to `"../escape.wav"` loads as an entry with `audioFileName == nil`, `audioDurationSeconds == 0`, and `hasAudioForEntry: == NO`; loader never accesses a path outside the audio directory.

Print `[PASS] TranscriptHistoryStore tests` when done.

- [ ] **Step 2: Run `make test` to verify failure**

Expected: compile/link failure for missing `TranscriptHistoryStore.h` / implementation (or failing assertions once stubs exist).

- [ ] **Step 3: Implement store and WAV writer**

Implement immutable entry construction, JSON load/save (atomic `NSJSONSerialization`, version `1`), serialized mutation queue/synchronized snapshots, 20-entry eviction, file deletion confined to `audioDirectory`, filename validation (no `/`, `\`, or `..`), and default root resolution. Convert Float32 samples to clamped little-endian int16 and write canonical 44-byte RIFF/WAVE header. Empty/invalid PCM writes no file and stores nil audio metadata; write failures log and keep the entry without audio. Completion is dispatched to the main queue (for sync callers when already main, still `dispatch_async`). Add source to `Makefile` `CORE_SRCS`.

- [ ] **Step 4: Run `make test`**

Expected: all existing suites pass plus `[PASS] TranscriptHistoryStore tests`.

---

### Task 2: AppDelegate capture of PCM, raw text, target app, and delivery outcome

**Files:**
- Modify: `src/AppDelegate.m`

**Interfaces:**
- Consumes: `TranscriptHistoryStore` API above, `AudioCapture` Float32 callback, `TextInjector`, `NSWorkspace`.
- Produces: `_historyStore` owned by AppDelegate; `_recordingPCM` accumulated per session; completed entries added with raw/corrected text, captured PCM, target app, delivery outcome.

- [ ] **Step 1: Add store and PCM accumulation**

Import `TranscriptHistoryStore.h`; add ivars `TranscriptHistoryStore *_historyStore`, `NSMutableData *_recordingPCM`, `NSLock *_recordingPCMLock`. Initialize store in `applicationDidFinishLaunching` before controller setup. At `startRecordingLocked:` reset `_recordingPCM` under lock. In the `AudioCapture` callback, append a copy of `pcmFloat32Data` under lock on the audio-callback thread before the existing `dispatch_async` to main. After `[_audioCapture stop]` in `stopRecordingAndTranscribe`, snapshot and clear `_recordingPCM` into a local `NSData *recordingPCM` captured by the engine completion block. In `cancelRecording`, clear `_recordingPCM` under lock.

- [ ] **Step 2: Capture raw text and target app at delivery**

In `stopRecordingAndTranscribe`, capture `NSString *rawASR = [finalText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @""` before cleanup. In `finishDelivery`, if `finalOutput.length == 0` return without saving. Immediately before delivery capture:
```objc
NSRunningApplication *front = [NSWorkspace sharedWorkspace].frontmostApplication;
NSString *targetName = front.localizedName;
NSString *targetBundleID = front.bundleIdentifier;
```
Set outcome `TranscriptDeliveryOutcomeCopiedToClipboard` for the no-Accessibility clipboard branch and `TranscriptDeliveryOutcomePasted` when `TextInjector insertText:mode:` is called. After starting/copying delivery, call `[_historyStore addEntryWithRawText:rawASR correctedText:finalOutput floatPCM16kMono:recordingPCM targetAppName:targetName targetAppBundleID:targetBundleID deliveryOutcome:outcome completion:nil]` (live UI reload is added in Task 4). Ensure syntax and lifetime captures compile under ARC.

- [ ] **Step 3: Verify build and existing tests**

Run `make test && make app`. Expected: all tests pass and app builds with no warnings from AppDelegate.

---

### Task 3: Settings sidebar shell for General, Models, Dictionary, and History

**Files:**
- Modify: `src/SettingsWindowController.m` (and only if needed `.h` for internal UI methods; public callbacks unchanged)
- Test: manual smoke via `make app`

**Interfaces:**
- Consumes: existing `buildGeneralTabInView:`, `buildModelsTabInView:`, `buildDictionaryTabInView:`, existing control ivars/actions, `AppSettings`, `ModelStore`.
- Produces: sidebar-driven settings window with pane switching; existing controls still synchronized by `syncFromSettings`.

- [ ] **Step 1: Replace top-tab shell with sidebar shell**

Change window creation to `NSMakeRect(0, 0, 840, 620)`, add `NSWindowStyleMaskResizable`, set `contentMinSize = NSMakeSize(760, 560)`. In `buildUI`, remove top icon/title/tabview layout; build:
- Left `NSVisualEffectView` sidebar (~190 px, material sidebar, within-window blending) containing app icon/name/version header and a source-list `NSTableView` with rows `General`, `Models`, `Dictionary`, `History` (SF Symbol images when available, fallback no image; row height ~34).
- Right content container filling remaining area; create pane views for all four items, constrain General/Models/Dictionary pane containers to content edges; add a temporary History placeholder label (`History`) until Task 4 replaces its builder.
- Add `SpeakyFlippedView : NSView` helper (`isFlipped = YES`) in this `.m` for scrollable General content. Wrap General pane in `NSScrollView` with flipped document view; constrain document view width to scroll content width and height ≥ clip height; keep existing General grid/controls intact and grouped under existing section titles. Models/Dictionary panes keep their internal table scroll views and existing constraints.
- Add `_sidebarTable` ivar and `tableViewSelectionDidChange:` branch to show the selected pane (default row 0 General). Add `selectSidebarRow:` helper. Update `tableView:numberOfRowsInTableView:` and `tableView:viewForTableColumn:row:` to handle `_sidebarTable` before models/dictionary; return `NSTableCellView` with title and optional image. Do not alter existing model/dictionary row behavior.

- [ ] **Step 2: Verify app build and manual smoke**

Run `make app`; expected success. Launch app manually, open Settings, verify sidebar shows four rows, switching General/Models/Dictionary shows intact existing controls/tables, window resizes cleanly, and settings changes still invoke existing callbacks. History placeholder acceptable at this step.

---

### Task 4: History pane UI, playback, sidebar injection, and live reload

**Files:**
- Modify: `src/SettingsWindowController.h`
- Modify: `src/SettingsWindowController.m`
- Modify: `src/AppDelegate.m`
- Test: `tests/test_main.m` existing tests + manual smoke

**Interfaces:**
- Consumes: `TranscriptHistoryStore`, `TranscriptHistoryEntry`, `TranscriptDeliveryOutcome`.
- Produces:
  - `SettingsWindowController` initializer:
    `- (instancetype)initWithSettings:(AppSettings *)settings modelStore:(ModelStore *)modelStore historyStore:(TranscriptHistoryStore *)historyStore;`
  - `- (void)reloadHistory;`
  - History list/detail UI and `AVAudioPlayer` playback.

- [ ] **Step 1: Wire store into controller and AppDelegate**

In header import/forward-declare store or entry as needed; change initializer to include `historyStore:` and add `- (void)reloadHistory;`. In AppDelegate `showSettingsWindow`, pass `_historyStore` to initializer. In Task 2 history-add completion, dispatch back to main and call `[s->_settingsWindow reloadHistory]` if `_settingsWindow` exists (the store already delivers completion on main; guard with weak self). Update `showAndFocus` to call `reloadHistory` before showing; add `windowWillClose:` to stop playback.

- [ ] **Step 2: Build History pane**

Replace History placeholder in SettingsWindowController:
- Add ivars: `TranscriptHistoryStore *_historyStore; NSArray<TranscriptHistoryEntry *> *_historyEntries; NSTableView *_historyTable; NSTextField *_historyEmptyLabel, *_historyCountLabel, *_historyTimeLabel, *_historyDeliveryLabel, *_historyAudioLabel; NSSegmentedControl *_historyToggle; NSTextView *_historyTextView; NSButton *_historyPlayButton, *_historyDeleteButton, *_historyClearButton; AVAudioPlayer *_historyPlayer; TranscriptHistoryEntry *_historySelectedEntry;`.
- Build a horizontal `NSSplitView` (list ~240 px + detail) with a left container: table list (single scroll view, row height ~52, custom cell showing corrected preview + date/app metadata), footer count label, `Clear History` button; empty-state label centered over list. Right container: date/time label, delivery label, `NSSegmentedControl` labels `@[@"Original", @"Corrected"]` (select Corrected = index 1), read-only selectable scrollable `NSTextView`, audio label/duration, `Play` button, `Delete` button. Disable detail controls when no selection.
- Add `tableView:numberOfRowsInTableView:` / `viewForTableColumn:row:` branches for `_historyTable`; add `tableViewSelectionDidChange:` branch for `_historyTable`.
- Implement `reloadHistory`: refresh `_historyEntries = _historyStore.entries`, reload table, update empty state/count; preserve selected entry ID if still present else select first row (or clear selection when empty); call selection update.
- Implement selection update: stop playback; reset toggle to Corrected; set labels (`Pasted into <AppName>` or `Copied to clipboard`; append bundle ID when available; fallback `Unknown app` if pasted with nil name); set `_historyTextView.string` to corrected; set audio label from duration or `No recording available`; enable Play iff `hasAudioForEntry:`; update Delete enablement.
- Implement `historyToggleChanged:` to swap between `rawText` and `correctedText`.
- Implement playback: `historyPlayClicked:` stops if playing; else create `AVAudioPlayer` from `audioURLForEntry:`, set delegate, `prepareToPlay`, `play`, button title `Stop`; on failure log/reset. Conform to `AVAudioPlayerDelegate`; `audioPlayerDidFinishPlaying:successfully:` resets button/label. On stop/deinit/selection change/delete/clear/window close stop player and reset. Format duration `%.1fs`.
- Implement `historyDeleteClicked:` (selected entry remove then reload) and `historyClearClicked:` (confirmation `NSAlert`; clear store then reload). Ignore actions when no selection. Use existing UI helpers/label fonts consistent with Settings.

- [ ] **Step 3: Run tests and build**

Run `make test && make app`. Expected: all store and existing tests pass; app compiles/links.

- [ ] **Step 4: Manual smoke checklist**

Verify:
1. Dictate into TextEdit/Safari, open Settings → History: entry appears newest first with corrected text, timestamp, `Pasted into <App>`, duration, enabled Play; Play/Stop works and stops on selection change/close.
2. Toggle Original shows raw ASR (pre-cleanup) and Corrected shows final delivered text.
3. Cancel a recording and dictate silence/empty output: no history entry created.
4. Record and stop immediately; final audio includes the ending without crashing or truncating.
5. Disable Accessibility permission or exercise copied fallback: entry records `Copied to clipboard` and target app.
6. Quit/relaunch: last entries/audio restored; add >20 entries or simulate in tests: oldest evicted and WAV removed. Delete one and Clear History (with confirmation) remove files.
7. Remove a WAV manually then select entry: Play disabled, recording unavailable, no crash.
8. Record while Settings/history is open and clear history immediately after: no crash or resurrection of deleted entries.
9. Smart formatting, models, dictionary, grammar, permissions controls still work after sidebar refactor.
