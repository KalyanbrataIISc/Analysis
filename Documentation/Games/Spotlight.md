# Spotlight: four-disc SSVEP covert-attention task (game id `spotlight`)

Written against the code added on 2026-11-27 (branch `Kalyanbrata`), including the same-day minimum-RT and disc-outline update (task CSV schema 2), which replaced the Arrow game in the CogLab app. Where this document and `README.md` disagree, this document follows the code.
BciCore acquisition, the EEG CSV formats and the board marker protocol are described in `BciCore-Documentation.md` in the CogLab-Games repository. This file states how Spotlight uses them.

Abbreviations: `SGC` = `Assets/Games/Spotlight/Scripts/SpotlightGameController.cs`, `CORE` = `Assets/Games/Spotlight/Scripts/SpotlightCore.cs`, `LOG` = `Assets/Games/Spotlight/Scripts/SpotlightCsvLogger.cs`, `PREFAB` = `Assets/Games/Spotlight/Prefabs/SpotlightGame.prefab`. Line numbers refer to the version listed above.

**Summary for an analysis agent.** Each trial shows four flickering grating discs (top-right 19 Hz, top-left 29 Hz, bottom-left 17 Hz, bottom-right 31 Hz) for 10 s. A central arrow cues one disc or one hemifield (two discs). Coloured letters change every 100–300 ms in a small white disc inside each grating. The participant touches a button whenever a **red** letter appears in a **cued** disc. A hit is a touch 0.15–0.6 s after that red onset; faster touches are anticipations (marker 43). There is **no neurofeedback**. EEG is recorded through BciCore. Each of the six trial types has its own trial-start marker (21–24, 31, 32). Red-letter onsets (target / distractor) and responses (hit / anticipation / false alarm) have their own markers. Every letter, response, frame and marker is also written to task CSVs.

---

## 1. Overview & paradigm

![Spotlight trial screen on the test tablet, with each SSVEP disc's frequency and start trigger marked](images/spotlight_screen_annotated.png)

*Real screenshot from the test tablet (3200×2136, 120 Hz) taken on 2026-11-27 during a single-disc trial cueing the top-right disc. The amber labels were added afterwards and are not shown to participants. The flicker captured in this frame is mid-cycle, so the discs show different contrasts. The telemetry readout (top right) appears only when **Show Display Telemetry** is on.*

**What the participant sees** (`SGC:DrawTrial`, line 962).

* Black background (`backgroundSrgb`).
* Four **grating discs**, one per screen quadrant, at ±`patchOffsetXPx`, ±`patchOffsetYPx` from the screen centre. Each is a vertical square-wave grating with `gratingCyclesPerPatch` (6) cycles across its diameter (`patchDiameterPx` = 360 reference px), surrounded by a steady mid-grey ring (`patchOutlineWidthPx` = 6 reference px, `patchOutlineSrgb` = 0.5 grey). Without the ring, the black bars at full contrast merge with the black background and the disc outline would pulse with the flicker; the ring keeps the edge fixed. It has the grating's mean luminance and does not flicker.

| Disc (`Patch` enum value) | Position | Default frequency |
|---|---|---|
| 0 `TopRight` | upper right | **19 Hz** (`frequencyTopRightHz`) |
| 1 `TopLeft` | upper left | **29 Hz** (`frequencyTopLeftHz`) |
| 2 `BottomLeft` | lower left | **17 Hz** (`frequencyBottomLeftHz`) |
| 3 `BottomRight` | lower right | **31 Hz** (`frequencyBottomRightHz`) |

  The patch order 0–3 is quadrant I, II, III, IV. It is used in every CSV column and index.
* A small **white disc** (`innerDiscDiameterPx` = 130) sits in the centre of each grating. One bold **letter** is shown in it at all times during a trial.
* Letters change independently in each disc. Each letter stays for a random 100–300 ms (`minLetterSec`, `maxLetterSec`, uniform over whole display frames: 12–36 frames at 120 Hz). Every change gives a new letter **and** a new colour (section 5).
* **Six colours** (index: default name): 0 red (target, RGB 230,0,0), 1 green (0,160,0), 2 blue (0,70,255), 3 purple (150,0,210), 4 gold (205,160,0), 5 black. Two discs **never show the same colour on the same frame**.
* **Flicker.** Each grating's contrast and its letter's contrast against the white disc follow the same sinusoid at that disc's frequency, **in phase** (section 6).
* A white **cue arrow** at the screen centre, visible from the first frame of the trial to its last frame:
  * single-disc trial: a diagonal arrow pointing at the centre of the cued disc;
  * hemifield trial: a horizontal arrow pointing left (both left discs cued) or right (both right discs cued).
* A round grey **response button** labelled "RED" in the bottom-right corner of the safe area (`responseButtonSizePx` = 150, margin 30). It briefly turns lighter (120 ms) when pressed. The touch target extends 15% beyond the drawn button on each side.
* A dim "Exit" button in the top-left corner (operator only; two taps within 3 s end the block).

**What the participant does.** Keep fixation on the central arrow, attend covertly to the cued disc(s) and touch the button as fast as possible when a red letter appears in a cued disc. Red letters in uncued discs must be ignored.

**After each trial.** The screen shows `Score: <hits> / <targets>` and `False touches: <n>` for `scoreDisplaySec` (2 s), then a black inter-trial interval of `itiSec` (3 s) with a small grey fixation dot (`showFixationDotBetweenTrials`). The next trial (and its cue) starts immediately after the ITI.

**Purpose.** Spatial (covert) attention with frequency-tagged locations. The four tags let you compare the SSVEP power at the cued vs uncued locations, single location vs hemifield, and relate it to red-letter detection performance. Red onsets in uncued discs give distractor events.

---

## 2. Code map

| File | Type | Role |
|---|---|---|
| `SGC` | `CogLab.Games.Spotlight.SpotlightGameController : MonoBehaviour, IGameSession` | Settings, state machine, BciCore server, calibration, trial loop, input, markers, drawing (IMGUI), task logging |
| `CORE` | `Patch`, `CueType`, `SpotlightCues`, `LetterEvent`, `LetterPlanSettings`, `LetterPlanner`, `TargetRecord`, `ResponseScorer` | Trial block plan, letter/colour schedule, hit scoring (pure C#, unit-tested) |
| `LOG` | `SpotlightCsvLogger` | File naming, run suffix, CSV headers, number formats |
| `Assets/Games/Spotlight/Scripts/SpotlightGameModule.cs` | `SpotlightGameModule : GameModule` | Launcher registration and settings validation |
| `PREFAB` | GameObject with disabled `SpotlightGameController` (settings template) + `SpotlightGameModule` | Defaults = C# initialisers |
| `Assets/Games/Spotlight/Tests/Editor/SpotlightCoreTests.cs` | NUnit EditMode tests | 24-trial block composition; hemifield masks; letter durations, contiguity, colour/letter change, **no shared colour across discs on any frame**, red spacing, no red at onset or in the final 0.6 s (200 seeds × 60/120/144 Hz); typical red count; scorer window and single assignment |

| Item | Value |
|---|---|
| Assembly | `CogLab.Games.Spotlight` (refs `CogLab.Framework`, `CogLab.Shared`, `BciCore`, `Unity.InputSystem`) |
| Game ID / display name | `spotlight` / `Spotlight` (launcher button "Play Spotlight", orange) |
| PlayerPrefs key | `CogLab.Games.spotlight.v1` |
| Scene | prefab instance under `Games` in `Assets/CogLab/App/Scenes/CogLab.unity`, in the slot Arrow used |
| EEG folder name | `eeg_spotlight_p<participant>_s<session>_<yyyyMMdd_HHmmss>` (`GameName` = game id, set by the launcher) |

---

## 3. Session flow

```
Launch ─► Calibration (shared BCI GUI; BciCore only) ─Proceed─► Instructions ─Begin─► Lead-in (3 s, fixation dot)
          │ Back → launcher                                      │ Exit to menu → export
          ▼
   ┌──────────────────────────────────────────────────────────────┐
   │ Trial (10 s) ─► Score (2 s) ─► ITI (3 s, fixation dot) ─► …  │ × 24
   └──────────────────────────────────────────────────────────────┘
          ▼
   Exporting (task CSVs flushed, BciCore EEG closed/converted) ─► Summary ─"Back to games"─► launcher
```

* `Start` (`SGC`): validates settings, requests the display rate (120 Hz, VSync 1), starts `BciServer` with the launcher's EEG logging mode and opens the shared calibration GUI.
* `BeginSession` (line 344, on calibration **Proceed**): sets `experimentT0 = MonotonicClock.Now`, seeds the RNG, plans the 24-trial order, creates the task files, sends marker **0** (reset) and writes the session JSON.
* `Escape` (keyboard), the in-trial Exit (double tap), the Instructions "Exit to menu" button and the Fatal "Save and exit" button all call `EndBlock` (line 750). A trial in progress is then **not scored or logged** in the task CSVs; a `trialstop` (30) marker is still sent.
* `EndBlock` waits ≥ 0.5 s and until the marker queue is empty, so the last marker reaches the board before the EEG file closes.
* **120 Hz is mandatory** (all CogLab games, `DisplayRateManager.RequiredRefreshHz`, ±1 Hz). The launcher will not start Spotlight unless the panel is at 120 Hz, and Spotlight checks again before every trial (`DisplayRateManager.CheckRequiredRefresh`). If the check fails, the block stops (Fatal) with fix instructions. On the HyperOS test tablet the app keeps the system setting `miui_refresh_rate` at 120 itself, once it has been granted `WRITE_SECURE_SETTINGS` (`adb shell pm grant org.iisc.coglab.games android.permission.WRITE_SECURE_SETTINGS`; repeat after an uninstall). On device, a red banner over the game reports any drop off 120 Hz lasting > 1.5 s. In the Editor the check always passes.
* Fatal: settings invalid, or the display is not at 120 Hz at a trial start.

---

## 4. Trial structure & timing

### 4.1 Timeline of one trial (defaults, 120 Hz)

| t (s, from trial start) | Event | Marker |
|---|---|---|
| 0 (frame 1) | Cue arrow, four gratings, four first letters (never red) and button appear together; SSVEP phase origin | trial start **21–24 / 31 / 32** at the end of frame 1 |
| 0.1 … 9.4 | letter changes; red onsets | **51** (red in a cued disc = target) / **52** (red in an uncued disc = distractor), end of the frame that first shows it |
| any time | button touch | **41** hit / **42** false alarm, sent in the `Update` of the touch frame |
| 10.0 | first score frame replaces the stimulus | **30** trial stop, end of that frame |
| 10 – 12 | score screen | – |
| 12 – 15 | ITI, black + fixation dot | – |
| 15 | next trial frame 1 | next start marker |

A block of 24 trials lasts ≈ 3 s lead-in + 24 × 15 s ≈ 6.1 min.

### 4.2 Timing rules

* **Trial length** is `trialDurationSec` (10 s), rounded to whole display slots: `TrialSlots = round(10 × refreshHz)` (1200 at 120 Hz). The trial ends on the first frame whose slot index ≥ `TrialSlots` (`SGC:UpdateTrial`, line 468). The slot index is `round(phaseTime × refreshHz)`, with `phaseTime` = predicted presentation time − frame-1 predicted presentation time (shared `PresentationClock`). Late frames therefore do not lengthen the trial.
* **Letter schedule** is planned in display slots before the trial (section 5). Each frame shows, for each disc, the last planned letter whose onset slot ≤ the current slot. A dropped frame therefore never shifts later letters.
* **Score** and **ITI** use `MonotonicClock` deadlines (not frame counts).
* `refreshHz` for a trial = `DisplayRateManager.ObservedRefreshRateHz` at trial start (fallback: requested rate). A trial only starts at 120 Hz (section 3). If the observed rate moves by > 0.5 Hz during the trial, the trial is flagged (`RefreshHz` column ends with ` (changed)`) and the red off-rate banner appears; the running trial is **not** aborted, and the next trial start stops the block.
* Garbage collection is paused during each trial (device builds) and a full collection runs on the first score frame, to avoid frame stalls.

---

## 5. Trial planning / randomisation

### 5.1 Block (`CORE:BuildBlock`, line 48)

`trialsPerPatch` (3) single-disc trials for each of the four discs + `trialsPerHemifield` (6) trials for each hemifield = **24 trials**, Fisher–Yates shuffled (no further constraints, so repeats of the same type can occur). The order is in the session JSON (`trialOrder`).

| `CueType` | Cued discs | Trial-start marker (default field) |
|---|---|---|
| 0 `TopRight` | TR (19 Hz) | **21** `startTopRightTrigger` |
| 1 `TopLeft` | TL (29 Hz) | **22** `startTopLeftTrigger` |
| 2 `BottomLeft` | BL (17 Hz) | **23** `startBottomLeftTrigger` |
| 3 `BottomRight` | BR (31 Hz) | **24** `startBottomRightTrigger` |
| 4 `LeftHemifield` | TL + BL (29 + 17 Hz) | **31** `startLeftHemifieldTrigger` |
| 5 `RightHemifield` | TR + BR (19 + 31 Hz) | **32** `startRightHemifieldTrigger` |

All six are EEG-board trial-start codes (the board recognises 20, 21–24, 31–34 as starts).

### 5.2 Seed

`useFixedRandomSeed` (Off) → seed = `Environment.TickCount × 397 XOR hash(participant) XOR hash(session)`; On → `fixedRandomSeed` (20261127). One `System.Random` drives the block order and every trial's letter plan, in that order. The seed is in the session JSON.

### 5.3 Letter plan (`CORE:LetterPlanner.Plan`, line 106)

Event-driven over the four discs, all times in display slots of the trial's `refreshHz`:

1. All discs change at slot 0. Afterwards each disc changes when its current letter ends. Changes are processed in time order; simultaneous changes are taken in a random disc order.
2. **Letter**: uniform from `letterSet` (`ABCDEFGHJKLMNPRSTUVWXYZ`, no I, O, Q), different from the disc's previous letter. Letters may repeat across discs.
3. **Colour**: excluded are (a) colours currently shown in the other three discs and (b) the disc's own previous colour. Red (index 0) is additionally excluded when:
   * slot < `max(minLetterSec, 0.1 s)` → no red in the first letters (they share the trial-start frame);
   * slot > `TrialSlots − ceil(responseWindowSec × hz)` → no red in the last 0.6 s, so every response window ends inside the trial;
   * fewer than `ceil(minTargetSeparationSec × hz)` slots (0.6 s) since the last red onset **in any disc** → at most one red onset per response window, block-wide.

   Among the allowed colours, red has weight `targetColorWeight` (1) and every other allowed colour weight 1. With six colours at least two remain allowed, even when red is excluded.
4. **Duration**: uniform integer in `[ceil(0.1 × hz), floor(0.3 × hz)]` slots (12–36 at 120 Hz); the last letter of a disc is cut at `TrialSlots`.

Consequences: a red onset is always a colour change (never red → red). Two discs are never red at the same time. Red onsets anywhere are ≥ 0.6 s apart. With defaults a 10 s trial has on average ≈ 10 red onsets over all four discs (unit test: between 5 and 17 on average), so a single-disc trial has ≈ 2–3 targets and a hemifield trial ≈ 5.

---

## 6. Stimulus

### 6.1 Geometry (reference px at a 1080 px short side)

`uiScale = clamp(min(Screen.width, Screen.height) / 1080, 0.3, 4)`; on the 3200×2136 test tablet `uiScale ≈ 1.98`. `EnsureLayout` (line 822) places the button in the bottom-right of the safe area, then shrinks the disc layout (`geometryScale`, starting at `uiScale`, steps of ×0.97) until all four discs, including their outline rings, are fully on screen and ≥ 8·uiScale px clear of the button rectangle. The effective size can therefore be smaller than requested on narrow (e.g. 4:3) screens. Disc rectangles are pixel-rounded. Screen size is in the session JSON; the effective `geometryScale` is not logged (recompute it from the settings and screen size with the rule above).

| Element | Reference px | On a 3200×2136 tablet (×1.98) |
|---|---|---|
| Disc diameter | 360 | ≈ 712 |
| Outline ring width (outside the disc) | 6 | ≈ 12 |
| Disc centre offset x / y | 420 / 270 | ≈ 831 / 534 |
| Grating period | 360 / 6 = 60 | ≈ 119 (bars ≈ 59 px) |
| Inner white disc | 130 | ≈ 257 |
| Letter font size | 84 | ≈ 166 |
| Cue arrow length | 110 | ≈ 218 |
| Response button | 150, margin 30 | ≈ 297, margin 59 |

### 6.2 Flicker

For disc `p` with frequency `f_p`, every trial frame computes

`e_p = 0.5 + 0.5·sin(2π f_p · phaseTime)` (shared `PresentationClock.Intensity`; phase 0 at frame 1 for all discs).

* **Grating**: contrast `c = (1 − gratingModulationDepth) + gratingModulationDepth · e_p` (default depth 1 → c = e_p). Bright bars = `lerp(gratingMidSrgb, gratingBrightSrgb, c)`, dark bars = `lerp(gratingMidSrgb, gratingDarkSrgb, c)` (mid grey 0.5, white, black). This is contrast modulation around a constant mean grey: at `e = 0` the disc is uniform grey, at `e = 1` full-contrast black/white bars. The fundamental is at `f_p`.
* **Letter**: colour = `lerp(innerDiscSrgb, letterColour, (1 − letterModulationDepth) + letterModulationDepth · e_p)`. With default depth 1 the letter fades to the white disc at `e = 0` and reaches full colour at `e = 1`, **in phase with its grating**. The white disc itself is steady.
* Colours are specified in sRGB and converted to linear when the project renders in linear space (`Render()`).
* Sampling at 120 Hz gives ≈ 6.3 (19 Hz), 4.1 (29 Hz), 7.1 (17 Hz) and 3.9 (31 Hz) frames per cycle. The exact commanded value of every frame is in `_frames.csv`.

### 6.3 Cue arrow

A right-pointing arrow texture rotated about the screen centre by `atan2(dy, dx)` toward the cued disc's centre (screen y down), or 0°/180° for right/left hemifield trials. It is on from trial frame 1 to the last stimulus frame.

---

## 7. Responses & scoring (`CORE:ResponseScorer.Score`, line 198; `SGC:RegisterResponse`, line 505)

* Inputs polled every trial frame in `Update` (`TryGetResponse`, line 672): any new touch that starts inside the (enlarged) button; otherwise a mouse click on it; Space bar if `enableKeyboardResponse`. At most one response per frame. Touches outside the button are ignored. Responses are only polled during the 10 s trial.
* Response time `r` = `MonotonicClock.Now` in that `Update` (up to one frame after the physical touch).
* **Targets** are red onsets in cued discs. Each target's onset time `o` = CPU end of the first frame that shows it (same instant its marker 51 is sent).
* A response is a **hit** for the earliest not-yet-hit target with `minimumReactionSec ≤ r − o ≤ responseWindowSec` (0.15–0.6 s); `RT = r − o`.
* A response less than `minimumReactionSec` (0.15 s) after the onset of a not-yet-hit target is an **anticipation**: too fast to be a reaction to that letter. It is not a hit, gets its own marker (43) and CSV class, and does **not** use up the target, so a later touch inside the valid window can still hit it.
* Anything else is a **false alarm**: a second touch for an already-hit target, touches with no target, touches after the window, and touches to uncued red letters.
* A target with no hit is a **miss**.
* Trial score shown = hits / targets; "False touches" shown = false alarms + anticipations. The summary screen shows block totals: hits / targets (%), false touches.

---

## 8. Event markers / triggers

### 8.1 Marker table (defaults)

| Code | Name (in `_markers.csv` and `health.csv`) | Moment | Condition |
|---|---|---|---|
| 0 | `reset` | `BeginSession`, after calibration Proceed | once per session |
| 21 / 22 / 23 / 24 | `trialstart_TopRight` / `_TopLeft` / `_BottomLeft` / `_BottomRight` | CPU end of trial frame 1 (first stimulus frame) | single-disc trials |
| 31 / 32 | `trialstart_LeftHemifield` / `_RightHemifield` | same | hemifield trials |
| 51 | `target_onset` | CPU end of the first frame showing a red letter in a **cued** disc | every target |
| 52 | `distractor_red_onset` | same, red letter in an **uncued** disc | every distractor red |
| 41 | `hit` | in `Update` of the touch frame | response matched a target |
| 42 | `false_alarm` | same | response matched no target |
| 43 | `anticipation` | same | response < `minimumReactionSec` after an unanswered target's onset |
| 30 | `trialstop` | CPU end of the first score frame (stimulus offset) | every completed trial; also once when a block is ended during a trial |

No marker is sent for non-red letter changes (they are in `_letters.csv`), the score screen or the ITI. Expected per trial: `START, {51|52|41|42|43}*, 30`.

### 8.2 Marker spacing

`SendMarker` queues markers and `PumpMarkers` (line 710) sends one only when ≥ `minimumMarkerGapSec` (0.02 s) has passed since the previous one, so the board latches each code into its own sample. The queue is pumped every `Update` and every end-of-frame. A delayed marker is therefore late by up to ≈ 20 ms + 1 frame; `_markers.csv` records the requested and the actual send time of every marker. With the 0.6 s red spacing, delays occur only when a response and a red onset fall within 20 ms of each other.

### 8.3 Transport

`BciCoreTriggerSender`: `BciServer.LogTriggerSent(name, code)` (a `health.csv` row `trigger_sent:<name>`) then `BciServer.SendMarker(code)` → CMD frame to the ESP32, which latches the code into the `marker` column of the EEG stream. No UDP copy is sent. `_markers.csv` column `SentToBoard` = 1 if `BciServer.State == Connected` at send time (it does not prove the board latched it; check the EEG marker column).

### 8.4 Validation (`SGC:ValidateSettings`, line 257)

The six start codes must be distinct board start codes (20–24, 31–34). Stop must be 30 or 60. Reset, target, distractor, hit, false-alarm and anticipation codes must be distinct and must not be a start or stop code. `minimumReactionSec` must be ≥ 0 and < `responseWindowSec`. Also checked: ≥ 1 trial, positive durations, min ≤ max letter duration, ≥ 2 letters, four distinct positive frequencies, six distinct colours.

---

## 9. Output files

### 9.1 File set

Task files: `Application.persistentDataPath/<dataFolderName>/` (default `data`; on the tablet `/storage/emulated/0/Android/data/org.iisc.coglab.games/files/data/`).

| File | Content | Written |
|---|---|---|
| `p{P}_b{B}_spotlight{_rN}_session.json` | settings, seed, trial order, screen size, refresh, clock origin | at `BeginSession` |
| `…_trialdata.csv` | one row per completed trial | on a background thread right after each trial stop |
| `…_letters.csv` | one row per planned letter | same |
| `…_responses.csv` | one row per response | same |
| `…_frames.csv` | one row per stimulus frame | same |
| `…_markers.csv` | one row per marker sent | same, plus a final flush at export |

`{P}`/`{B}` = launcher participant and block strings; characters other than letters, digits and `-` become `_`. `{_rN}`: if a `_trialdata.csv` or `_session.json` with the same stem exists, the next free `_r2`, `_r3`, … is used for all six files. Headers are written at creation, so an aborted session leaves header-only files. Numbers: invariant culture, up to 6 decimals, `NaN` for missing; booleans `0/1`.

**Time base.** Every `…Sec` column is seconds since `experimentT0` = `MonotonicClock.Now` at `BeginSession`; the absolute value is `experimentT0MonotonicSec` in the session JSON (same clock as the shared stimframes `…MonotonicSec` columns).

EEG (BciCore): `persistentDataPath/BciCoreLogs/eeg_spotlight_p{P}_s{B}_{yyyyMMdd_HHmmss}/` with `_raw.csv`, `_signals.csv`, `_features.csv`, `_health.csv`, `_config.txt` (DirectCsv, launcher default) or `.bin` converted at export (BinaryThenCsv). A new folder starts on every board (re)connection.

### 9.2 `_trialdata.csv`

| Column | Meaning |
|---|---|
| `SchemaVersion` | 2 (1 = files from before the minimum-RT change: no anticipation class, no `Anticipations` columns) |
| `Participant`, `Session` | launcher strings |
| `TrialNumber` | 1-based |
| `CueType` | `TopRight`, `TopLeft`, `BottomLeft`, `BottomRight`, `LeftHemifield`, `RightHemifield` |
| `CueCode` | start marker sent |
| `CuedPatches` | e.g. `TopLeft+BottomLeft` |
| `FreqTopRightHz` … `FreqBottomRightHz` | disc frequencies |
| `TrialStartSec` | CPU end of frame 1 (= start-marker send request) |
| `TrialStopSec` | CPU end of the first score frame (= marker 30 request) |
| `PlannedTrialSec` | `TrialSlots / RefreshHz` |
| `ActualTrialSec` | `TrialStopSec − TrialStartSec` |
| `RefreshHz` | refresh used for this trial; suffix ` (changed)` if the observed rate drifted > 0.5 Hz |
| `LettersShown` | planned letters that were actually displayed |
| `Targets`, `Hits`, `Misses`, `FalseAlarms` | counts (targets = red onsets in cued discs that were displayed) |
| `MeanHitRtSec` | mean RT of hits (`NaN` if none) |
| `DistractorReds` | red onsets in uncued discs that were displayed |
| `SkippedSlots` | sum of predicted-slot jumps > 1 between consecutive stimulus frames |
| `TrialScore` | = `Hits` |
| `TotalHits`, `TotalTargets`, `TotalFalseAlarms` | cumulative over the run (false alarms exclude anticipations) |
| `Anticipations`, `TotalAnticipations` | anticipations in this trial / cumulative |

### 9.3 `_letters.csv`

One row per planned letter, all discs, sorted by onset slot then disc.

| Column | Meaning |
|---|---|
| `TrialNumber`, `CueType` | |
| `Patch`, `PatchFrequencyHz` | disc name and frequency |
| `Cued` | 1 if the disc is cued in this trial |
| `IndexInPatch` | 0-based order within the disc (`EventTopRight` … columns in `_frames.csv` use the row index within the trial instead, see 9.5) |
| `Letter` | the character |
| `ColorName`, `ColorIndex` | `colorNames` entry; 0 = red |
| `IsRed`, `IsTarget` | `IsTarget = IsRed AND Cued` |
| `OnsetSlot`, `DurationSlots` | planned, in display slots from frame 1 |
| `PlannedOnsetSec`, `PlannedDurationSec` | slots / `RefreshHz` (relative to trial start) |
| `PresentedOnsetSec` | CPU end of the first frame that showed it (experiment time); `NaN` if never shown (a frame drop skipped the whole letter) |
| `Hit` | targets only: 1 hit, 0 miss; empty for non-targets |
| `ReactionTimeSec` | hits only, else `NaN` |

### 9.4 `_responses.csv`

`TrialNumber, CueType, ResponseSec` (experiment time), `TrialTimeSec` (from `TrialStartSec`), `Classification` (`hit` / `anticipation` / `false_alarm`), `Patch` and `PatchIndexOfLetter` of the matched target (hits only), `ReactionTimeSec` (hits only), `MarkerCode` (41/43/42), `Source` (`touch`, `mouse`, `keyboard`).

### 9.5 `_frames.csv`

One row per stimulus frame (frame 1 to the last frame before the score screen).

| Column | Meaning |
|---|---|
| `TrialNumber`, `Frame` | frame 1-based within the trial |
| `UnityFrame` | `Time.frameCount` |
| `SampleSec` | when the presentation clock was sampled (experiment time) |
| `PredictedPresentationSec` | predicted vsync of this frame (experiment time) |
| `PhaseTimeSec` | predicted presentation − frame-1 predicted presentation |
| `Slot` | `round(PhaseTimeSec × RefreshHz)` |
| `SkippedSlots` | `Slot − previous Slot − 1` (≥ 0) |
| `IntensityTopRight` … `IntensityBottomRight` | `e_p` of each disc (0–1, section 6.2) |
| `EventTopRight` … `EventBottomRight` | 0-based row index **within this trial's rows of `_letters.csv`** of the letter shown in each disc |

### 9.6 `_markers.csv`

`Name, Code, TrialNumber` (0 for reset), `RequestedSec` (when the game asked to send), `SentSec` (when it was sent), `DelaySec`, `SentToBoard` (1/0).

### 9.7 `_session.json`

`game`, `schemaVersion`, `participant`, `session`, `startedUtc`, `unityVersion`, `deviceModel`, `eegLoggingMode`, `acquisition`, `seed`, `screenWidthPx`, `screenHeightPx`, `trialCount`, `observedRefreshHz` (at session start, may still be 60 before the mode switch), `experimentT0MonotonicSec`, `trialOrder` (array of cue-type names), `patchOrder`, `timeBase`, `settingsJson` (all serialized settings).

---

## 10. Settings reference (launcher tab "Spotlight")

| Group | Field | Default | Notes |
|---|---|---|---|
| Experiment Design | `trialsPerPatch` | 3 | per disc |
| | `trialsPerHemifield` | 6 | per side |
| | `useFixedRandomSeed`, `fixedRandomSeed` | Off, 20261127 | **Common tab** binds these |
| Trial Timing | `trialDurationSec` | 10 | |
| | `scoreDisplaySec`, `itiSec`, `leadInSec` | 2, 3, 3 | lead-in ≥ 0.5 s |
| Letters | `minLetterSec`, `maxLetterSec` | 0.1, 0.3 | |
| | `letterSet` | `ABCDEFGHJKLMNPRSTUVWXYZ` | |
| | `targetColorWeight` | 1 | relative chance of red when allowed |
| | `minTargetSeparationSec` | 0.6 | between any two red onsets |
| Response | `responseWindowSec` | 0.6 | also the no-red tail |
| | `minimumReactionSec` | 0.15 | faster touches are anticipations |
| | `enableKeyboardResponse`, `escapeEndsBlock` | On, On | |
| SSVEP Frequencies | `frequencyTopRightHz` / `TopLeft` / `BottomLeft` / `BottomRight` | 19 / 29 / 17 / 31 | not bound to the Common frequency pair |
| | `gratingModulationDepth`, `letterModulationDepth` | 1, 1 | |
| Display | `requestedDisplayRefreshRateHz`, `verticalSyncCount` | 120, 1 | **Common tab** binds these; the display is always forced to 120 Hz whatever this says |
| | `keepScreenAwake` | On | |
| Layout | `patchDiameterPx`, `patchOffsetXPx`, `patchOffsetYPx`, `gratingCyclesPerPatch`, `innerDiscDiameterPx`, `letterSizePx`, `cueArrowLengthPx`, `responseButtonSizePx`, `responseButtonMarginPx`, `patchOutlineWidthPx`, `showFixationDotBetweenTrials` | 360, 420, 270, 6, 130, 84, 110, 150, 30, 6, On | reference px |
| Colors (Advanced) | background, grating bright/dark/mid, disc outline (0.5 grey), inner disc, target + 5 distractor colours, `colorNames`, cue, button, text | section 1 | the six letter colours must differ |
| Trigger Codes (Advanced) | reset 0; starts 21, 22, 23, 24, 31, 32; stop 30; target 51; distractor 52; hit 41; false alarm 42; anticipation 43; `minimumMarkerGapSec` 0.02 | | section 8.4 |
| Acquisition | `acquisition` | `BciCore` | `None` = no server, no markers, no calibration (desktop testing only) |
| | `dataFolderName` | `data` | **Common tab** binds this |
| Text (Advanced) | `beginButtonLabel`, `responseButtonLabel`, `instructionsText` | | |

---

## 11. Analysis guide

### 11.1 Aligning EEG markers with task rows

1. In `_signals.csv` / `_raw.csv`, take marker onsets (sample where `marker` becomes non-zero). Sample rate: `_config.txt`.
2. Start markers in {21, 22, 23, 24, 31, 32} in order → `TrialNumber` 1, 2, … for completed trials. Check `code == CueCode`. A start without a trialdata row is a trial interrupted by Exit/Escape (followed by 30).
3. Map any task time `X` of trial k to EEG time: `t_start(k) + (X − TrialStartSec(k))`. Check with `t_30 − t_start ≈ TrialStopSec − TrialStartSec` (≈ 10 s) and with each 51/52 against `PresentedOnsetSec` of the red letters.
4. Marker 51/52/41/42 are each sent once per target / distractor / response, in order. Match the n-th 51 of a trial to the n-th target row (`IsTarget = 1`, sorted by `PresentedOnsetSec`) of that trial; same for 52/`IsRed AND NOT Cued` and 41/42/`_responses.csv`. `_markers.csv` `SentSec` gives the exact game-side send time if a marker was delayed.
5. **Clock drift.** The board's sample clock and the tablet's `MonotonicClock` drift. In the 2026-11-27 verification session it was −1058 ppm (≈ 10 ms per 10 s trial, ≈ 0.4 s over a block). Do not map with one offset for the whole block. Fit `EEG_time = a + b · SentSec` over all markers (pair EEG marker onsets with `_markers.csv` rows in order; reset code 0 never appears in the EEG). The residual SD after this fit was 2.3 ms (max 21 ms). Within one trial, mapping from that trial's start marker is accurate to ≈ 10 ms.
6. Visual onset of frame 1 ≈ `t_start + (PredictedPresentationSec(frame 1) − TrialStartSec)` + unknown display latency.

### 11.2 Epochs

| Epoch | Start | End |
|---|---|---|
| SSVEP (whole trial) | start marker | 30 (≈ 10 s) |
| Steady-state window | start + 0.5–1 s | 30 |
| Target ERP | 51 − 0.2 s | 51 + 0.8 s |
| Distractor ERP | 52 − 0.2 s | 52 + 0.8 s |
| Response-locked | 41/42/43 − 0.6 s | + 0.4 s |
| Baseline | 30 + 2.2 s (ITI) | next start |

SSVEP analysis: compare power / SNR at 17, 19, 29, 31 Hz (and harmonics; note 2×17 = 34 and 2×19 = 38 are close to the other tags' neighbourhoods but distinct) between cued and uncued discs. For single-disc trials one tag is cued; for hemifield trials two. Reference signals: `sin(2π f (t − t_frame1))` or the exact per-frame `Intensity*` columns at `PredictedPresentationSec`.

### 11.3 Behaviour

Hit rate = Hits / Targets; RT = `ReactionTimeSec` of hits; false-alarm rate = FalseAlarms per trial (or per uncued red, using `DistractorReds`); anticipation rate = Anticipations per target. Split by `CueType`, single vs hemifield, cued disc / frequency, trial position.

### 11.4 Sanity checks

1. 24 trialdata rows in a full block: 3 per single disc type, 6 per hemifield.
2. In `_frames.csv` no two discs have the same `ColorIndex` on any frame (join `Event*` with `_letters.csv`); `Intensity* = 0.5 + 0.5 sin(2π f · PhaseTimeSec)`.
3. Red `OnsetSlot`s within a trial are ≥ 0.6 s apart, none at slot 0, none after `TrialSlots − 0.6·hz`.
4. Planned letter durations 12–36 slots at 120 Hz (except each disc's last letter).
5. EEG: one start per trial row, each followed by a 30; count(51) = `Targets`, count(52) = `DistractorReds`, count(41) = `Hits`, count(42) = `FalseAlarms`, count(43) = `Anticipations` per trial.
6. `ActualTrialSec` ≈ 10 s; `SkippedSlots` small; `RefreshHz` ≈ 120 without ` (changed)`.

---

## 12. Known caveats

* Event times are CPU end-of-frame times, not measured photon times. `PredictedPresentationSec` is a vsync-lattice prediction; there is no actual scan-out timestamp.
* RT is measured from the CPU end of the target's first frame to the `Update` in which the touch is seen (input up to one frame old), so RT includes display latency and up to one frame of input quantisation.
* With six colours and the "never same colour in two discs" rule, colours are not independent across discs; red frequency per disc depends on what the other discs show and on the 0.6 s global red spacing.
* A frame drop long enough to skip an entire letter (≥ 12 frames) leaves that letter with `PresentedOnsetSec = NaN`; a skipped red letter is then not a target and has no marker.
* `geometryScale` is not logged (section 6.1).
* The board latches one marker per sample; markers are spaced ≥ 20 ms, but a delayed marker's EEG time is later than the event by `DelaySec`.
* Reset (code 0) is logged in `_markers.csv` and `health.csv` but can never appear in the EEG `marker` column (0 = no marker).
* Schema 1 files (the 2026-11-27 verification session, `p999_b1_spotlight_r2`) had no minimum RT and no outline ring: any touch 0–0.6 s after a cued red onset was a hit. Re-score those with `ReactionTimeSec ≥ 0.15` if needed.
* `signals.csv` / `features.csv` are empty when the board firmware streams RAW only (e.g. `ROLE_VALIDATION`); markers are then in `raw.csv`.

## 13. Verification session (2026-11-27)

Test tablet (Xiaomi 25097RP43I, 3200×2136, HyperOS display set to 120 Hz), board on the tablet hotspot, firmware `ROLE_VALIDATION` (RAW only, 250 Hz, 8 channels), participant 999 / block 1, run `_r2`, random taps on the button. Results: 24/24 trials (3 per disc, 6 per hemifield); 96,291/96,291 EEG samples, no loss; 537 EEG marker onsets = the 537 non-zero rows of `_markers.csv`, same order and codes; per-trial EEG counts of 51/52/41/42 equal `Targets`/`DistractorReds`/`Hits`/`FalseAlarms`; EEG start→stop 9.984–10.000 s; `ActualTrialSec` 9.997–10.004 s; `RefreshHz` 120.000008 every trial, 5 skipped slots in total; 28,796 frames with no shared colour; frame intensities equal the sine formula (max error 5e-5); letter durations ≤ 36 slots; minimum EEG marker spacing 16 ms (one 250 Hz sample = 4 ms). This session used schema 1 (before the minimum RT and the outline ring were added); hit RTs ranged 0.008–0.590 s because the taps were random.
