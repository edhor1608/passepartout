# iOS Collage mode

## Problem

A second mode next to single-photo framing: pick 1 to 16 photos, arrange them on one white canvas with a live
preview, and save one JPEG to the library. The same pixel rects must drive the preview and the full-resolution
render, sixteen 12 to 48 MP originals cannot stay decoded, and a load or save that finishes after the user cancelled
must never move the screen.

## Decisions

- **One owner per concern.** `CollageDocument` (1...16 photos with stable ids, order, per-photo shape, settings)
  owns the collage and the copies of its originals; dropping the last copy deletes them. `CollageLayout` is a pure
  function of the document. `CollagePhase` is the whole screen state, owned by `CollageSession`.
- **Rows by geometric mean of photo areas.** Of all `2^(n-1)` ways to cut the ordered photos into justified rows,
  take the one with the largest `sum(k * ln h)` at the widest block that fits. "Block aspect closest to the canvas"
  picks `[1, 11]` for 12 portrait photos on 3:4; the geometric mean picks `[3, 3, 3, 3]`. Ties go to fewer rows,
  then to fewer photos in the first rows. Spacing stays exact in pixels; only the choice uses `Double`.
- **The search skips what cannot win.** Scanning all splits took 51 ms per layout at 16 photos in a debug build,
  on every tick of the spacing slider. `RowSearch` walks the splits in the scan's order, from the last row
  backwards, and skips all splits that share their last rows when a bound shows none can come within 1e-6 of the
  best so far. The bound prices the height: for any `m >= 0` a split scores at most `m * (innerHeight + spacing)`
  plus, per row, the largest `photos * ln(h) - m * (h + spacing)` up to the row's height at full width. That is a
  sum over rows, so one table over prefixes bounds everything before the fixed last rows. Evaluating a split and
  replacing the best are the old code, and the order is the old order, because the 1e-9 tolerance in the
  comparison makes the result depend on it. The old scan is the oracle in `CollageLayoutTests`.
- **The layout is total.** Canvas sides >= 1440, spacing <= 150, at most 16 photos and cell aspects clamped to
  1:5...5:1 always leave a split that fits. A sweep test pins it, so the layout has no failure state.
- **16 photos, and the editor adds more.** The product owner raised the limit from 12 and asked for a plus in the
  editor. The sweeps hold at 16 without a changed bound, and the worst layout found costs 7.8 ms in a debug build
  (see the table below). New photos go to the end with `settings.shape`, never past 16, and leave the settings
  alone. Ids come from a counter in the document, so a removed photo's id is not given out again.
- **Adding is two phases, and only cancel leaves them.** `pickingMore` and `loadingMore` keep the document as it
  was. A finished load appends what loaded and reports the rest, also when nothing loaded. `close` gives up only
  the add. A non-empty pick in the editor counts as plus and pick in one step, so both orders in which SwiftUI
  reports the dismissal and the selection end in the same load. The picker is presented from the editor, because
  the start screen cannot present over the cover. The progress panel lies over the locked inspector, so the
  collage does not move.
- **Panoramas beyond 5:1 are centre-cropped to 5:1. Small photos may be scaled up to their cell** (collage only;
  `FrameLayout` keeps its no-upscale rule). Every cell shows the centred cover crop of its photo, which is also how
  `square` is drawn.
- **Saved is an editor state.** `edit` works in `editing` and `saved`; in `saved` a change returns to `editing`, a
  no-op keeps `saved`, and so does a change the image does not show, such as linking the margin
  (`CollageDocument.rendersSame`). So the screen says "Gesichert" only while exactly the shown preview is in the
  library, and saving again cannot add the same collage twice.
- **Late results.** Every phase change goes through `enter`, which counts runs and abandons the transfer in flight.
  A load checks the count after each `await`, and it reads and writes its queue through the phase, so a stale
  write cannot bring a loading phase back. Nothing leaves `saving` but the save's own result.
- **Settings** (format, free shape, spacing, margin, all-photos shape) are written on every edit that changes them
  and read when the next collage opens. Order and single-photo shapes belong to one collage.
- **"Erneut versuchen" reloads the same pick.** The saved file is named `Collage-passepartout.jpg`.
- **The shell holds `beginBackgroundTask` while saving** (`SaveKeepAlive`); the kit stays UIKit-free.
- **Three formats.** 3:4 (1440x1920), 1:1 (1440x1440) and 3:2 (2160x1440); 3:4 and 3:2 are the single-photo
  targets of `CONTEXT.md`. 4:5 is gone. A stored `"4:5"` is an unknown name now and gives the field's default,
  3:4, like any other unknown value, so there is no compatibility code.
- **A fourth format, "Frei", cuts the paper to the photos.** Users want to set the outer white on its own, and on
  an Instagram canvas it is whatever the block leaves over. "Frei" arranges the photos on one of the three canvases
  (hoch 3:4, quadratisch 1:1, quer 3:2) exactly as that format does at the same spacing, then makes the paper the
  block plus a margin of 0 to 300 px on all four sides. The paper is no Instagram size, which the product owner
  accepts. By default the margin is linked to the spacing and one slider sets both; a chain button unlinks it
  into a second "Rand" slider that starts at the spacing, and links it again. `nil` means linked, which is also
  what an older store without the key loads. `CollageFormat` is `.instagram(CollageCanvas)` or `.free`. The shape is a setting of its own
  and not a payload of `.free`, so it survives a visit to 3:4 and is stored whichever format was chosen last. The
  format keeps the key `collage.canvas` with the new value `"free"`, so older values load without compatibility
  code. In the editor the chosen "Frei" entry is a menu for the shape, which costs the paper no height. While
  linked there is no "Rand" slider, so `CollageDocument.setMargin` does nothing then, and no stray step can
  unlink the margin.
- **The editor is one screen that never scrolls.** "Abbrechen" and "Sichern" sit in the navigation bar, whose
  centre shows "Sichert …" and "Gesichert". The stage takes the height that is left, with the format glyphs on it
  directly above the paper. The paper sits at the top of the stage and the free height below it, so the glyphs
  stay put when the format changes. One inspector below holds the spacing, in "Frei" an unlinked margin, and one shape
  row: it sets all photos while none is selected and the selected photo otherwise. `CollageDocument.shape(of:)` and `setShape(_:of:)` own
  that rule; only the all-photos case writes the settings. Text grows up to `accessibility1`.
- **Reorder by dragging in the collage, committed on the drop.** The layout stays still while the finger is down
  and the target photo is marked. A justified layout re-cuts its rows on every reorder, so a live reflow would
  move the targets away. The immediate drag with a marked target beats the system long-press drag, which marks
  no target. The marking is a layer above all photos and the lifted photo is slightly translucent, so the finger
  and the photo under it do not hide the target. `CollageLayout.dropIndex(x:y:)` is the rule for the target: the
  photo containing the point, else the nearest, ties to the earlier one, and no target beside the paper, so
  letting go there calls the drag off. An edge two photos share belongs to the photo that starts there. The drop
  calls `move(_:to:)`. VoiceOver reorders with the actions "Nach vorne" and "Nach hinten".
- **Reduce Motion.** The collage takes every edit without animation. One transaction modifier on the canvas does
  it, because a gesture's reset transaction cannot read the environment. The lifted photo still follows the
  finger.
- **Extractions first.** `PhotoPixels.swift` (decode, crop, resample, white canvas, JPEG) and `OriginalTransfer.swift`
  (handover, stall timeout, abandon) came out of `PhotoFramer` and `FramingSession` before any collage code, so both
  modes share one quality path and one background-kill rule.

## Statechart

```mermaid
stateDiagram-v2
  state "Collage" as App {
    state "Bildschirm" as Screen {
      state "Startseite" as Home
      state "Fotoauswahl offen" as Picking
      state "Fotos laden" as Loading
      state "Kein Foto geladen" as LoadFailed
      state "Collage-Vorschau" as Editing
      state "Sichert" as Saving
      state "Gesichert" as Saved
      state "Weitere Fotos wählen" as AddPicking
      state "Weitere Fotos laden" as AddLoading
      [*] --> Home
      Home --> Picking : du tippst Collage
      Picking --> Home : du schließt die Auswahl ohne Fotos
      Picking --> Loading : du wählst Fotos
      Loading --> Editing : mindestens ein Foto ist geladen
      Loading --> LoadFailed : kein Foto lädt
      Loading --> Home : du brichst ab
      LoadFailed --> Loading : du tippst Erneut versuchen
      LoadFailed --> Home : du brichst ab
      Editing --> Editing : du änderst Format, Abstand, Reihenfolge oder Form
      Editing --> Home : du verwirfst die Collage
      Editing --> Saving : du tippst Sichern
      Saving --> Saved : die Mediathek nimmt die Collage an
      Saving --> Editing : Sichern schlägt fehl
      Saved --> Editing : du änderst Format, Abstand, Reihenfolge oder Form
      Saved --> Home : du tippst Fertig
      Editing --> AddPicking : du tippst Plus
      Saved --> AddPicking : du tippst Plus
      AddPicking --> Editing : du schließt die Auswahl ohne Fotos
      AddPicking --> AddLoading : du wählst weitere Fotos
      AddLoading --> Editing : die neuen Fotos sind geladen
      AddLoading --> Editing : keins der neuen Fotos lädt
      AddLoading --> Editing : du brichst das Laden ab
    }
    --
    state "Mediathek" as Library {
      state "Vorschau nicht gesichert" as Unsaved
      state "Vorschau gesichert" as InLibrary
      [*] --> Unsaved
      Unsaved --> InLibrary : die Mediathek nimmt die Collage an
      InLibrary --> Unsaved : du änderst Format, Abstand, Reihenfolge oder Form
      InLibrary --> Unsaved : du tippst Fertig
      InLibrary --> Unsaved : du tippst Plus
    }
  }
  [*] --> App
  %% never SavedMeansInLibrary: Gesichert & Vorschau nicht gesichert -- Du siehst „Gesichert“ nur, wenn genau diese Vorschau in deiner Mediathek liegt.
```

Rule: the screen shows "Gesichert" only while exactly this preview is in the library. TLC on the chart: 17 states,
50 transitions, `SavedMeansInLibrary` holds. The first draft had `Gesichert --> Collage-Vorschau : du bearbeitest
weiter` and allowed edits on "Gesichert"; TLC found "Sichern, die Mediathek nimmt an, du änderst etwas" ending on
"Gesichert" with an unsaved preview. Making every edit on "Gesichert" lead to "Collage-Vorschau" fixed it.
The first draft with the two add states let "die neuen Fotos sind geladen" arrive after "Sichern" and "die
Mediathek nimmt an", which left "Gesichert" with a changed preview. In code that is an add the user cancelled
whose load finishes after the save. The run counter drops it, and
`anAbandonedAddThatFinishesAfterTheSaveChangesNothing` runs that sequence.
Every edge is a `CollageSessionTests` test. Regenerate from the block above saved as `collage.mmd`:

```bash
TLA2TOOLS=~/.local/share/tla/1.7.4/tla2tools.jar node ~/.claude/skills/statechart/scripts/statechart.mjs \
  from-chart collage.mmd --title Collage
```

## Red-green evidence

Each unit's tests ran red against stubs before the code existed (`swift test --package-path ios/PassepartoutKit
--filter <Suite>`). The extraction commit had no red phase; its only test edit is the `decodeLongEdge` call site.

| Unit                                                | Red against stubs                               | Green             |
| --------------------------------------------------- | ----------------------------------------------- | ----------------- |
| Settings                                            | 6 of 8 failed                                   | 8                 |
| Document and layout                                 | 14 of 17 failed                                 | 17                |
| Renderer                                            | 7 of 8 failed                                   | 9                 |
| Session                                             | 24 of 25 failed                                 | 27                |
| Three formats and the drop target (editor redesign) | 5 of 5 new tests failed                         | 100 in all suites |
| No drop target beside the paper                     | the test did not compile against `Int`          | 101 in all suites |
| Whose shape the shape row sets (fix round)          | 6 of 102 failed against a stub that set nothing | 102 in all suites |
| A drop on a shared edge (fix round)                 | 3 of 3 new cases failed                         | 103 in all suites |
| 16 photos                                           | 7 failed against the limit of 12                | 101 in all suites |
| Row search against the scan over every split        | 8 failed against "the first split that fits"    | 102 in all suites |
| Appending to a document                             | 3 of 3 new tests failed                         | 105 in all suites |
| Adding photos in the session                        | 14 of 15 new tests failed                       | 120 in all suites |
| Free format, its shape and margin in the settings   | 7 failed against a store without the new keys   | 130 in all suites |
| Free layout, its render and its save                | 8 of 8 failed against the uncut layout          | 137 in all suites |

The fix round then deleted two settings tests that restated other ones, which leaves 101 tests in 10 suites.

`make -C ios check` after the add-photos round: swift-format lint clean, 121 tests in 10 suites passed on the Mac
and on the iOS 26.5 simulator (34 before the collage), app build without warnings.

23 hand mutants ran against the collage suites. Three survived at first and each got a test:
`startingOverBeforeTheFirstLoadRanLoadsOnlyTheNewPick` (no run check in the load loop),
`leavingTheAppKeepsALoadThatCanRunInTheBackground` (leaving the app abandons every transfer) and
`keepsDetailThePreviewHasLost` (the export scales the 1000 px preview up instead of reading the original).
Two are equivalent: no minimum row height, and no rounding guard on the block height. Without both, 100,000 random
documents gave no cell under 1 px. Both guards stay, so "every cell is at least 1 px" holds by construction and not
only because the score never picks a degenerate split.

The editor ran by hand on two simulators, driven through agent-device:

- iPhone Duo (iOS 27.1, 466 x 678 pt): drag a photo onto another's place reorders it, the target ring shows above
  the lifted photo, letting go below the paper leaves the order pixel-identical, tap selects, "Foto n ✕" returns to
  all photos, the three formats switch at once with the paper right under the bar, save shows "Gesichert", and the
  next edit brings back "Sichern". Canvas, spacing and shape were preselected after a relaunch.
- iPhone SE 3rd generation (iOS 26.5, 375 x 667 pt): with nine photos the editor fits one screen without scrolling,
  the selected-photo row ("Foto 1 ✕", Original/Quadrat, trash) fits without truncation, and a drag from the last
  place to the first reorders the collage.

- iPhone SE again after the add-photos round: four navigation bar items fit, "+" opens the picker with "Wähle bis
  zu 7 Fotos aus." for nine photos, added photos land at the end, "+" is greyed out at 16, the spacing slider
  re-lays 16 photos while dragging, and a 16-photo collage saves.

Not seen: VoiceOver, Reduce Motion and Dynamic Type above the default size.

### Add photos, 16 photos, faster search

The fifteenth session test, a full collage refusing the add, passed against the stub, which refuses everything.
`make -C ios lint test build` at the end: lint clean, 120 tests in 10 suites on the Mac, app build passes. The
editor with the plus did not run on a simulator in this round.

CPU time per layout for 16 panoramas of 10000x1000 on 3:4 at spacing 150, the old scan against the whole new
layout in one process, best of five, Apple M2:

| Photos | Debug before | Debug after | Release before | Release after |
| ------ | ------------ | ----------- | -------------- | ------------- |
| 12     | 3.9 ms       | 0.66 ms     | 0.32 ms        | 0.020 ms      |
| 14     | 12.3 ms      | 0.90 ms     | 1.07 ms        | 0.032 ms      |
| 16     | 50.7 ms      | 1.53 ms     | 3.93 ms        | 0.050 ms      |

The slowest input found is 16 panoramas at spacing 3: 84 ms before and 7.8 ms after in debug, 5.6 ms and 0.36 ms
in release. Equal photos in rows of one and two give hundreds of exact ties, which no bound can skip. The seeded
test compares the rects of 3200 documents with the scan; a throwaway release run compared 60,000 more, a third
of them forced to 16 photos, with no difference in split, block width or score.

Seven hand mutants ran against the add flow. One survived at first: without the run check after a photo's read,
both late-result tests passed whenever the next load finished first. They now hold the next load open while the
late result arrives.

### The free format

Seven hand mutants ran against the collage suites and each failed a test: the block one pixel off the margin, the
paper one margin too low, a margin that ignores the spacing, an unset margin left in the store, a free collage
arranged on 3:4 whatever its shape, a stored margin cut at 150, and a free shape that is not stored.

iPhone SE, 667 pt high: the status and navigation bar take 64 pt, the format bar with the stage's spacing and
padding 60 pt, and the inspector 168 pt with an unlinked "Rand" or 120 pt without. So 375 pt stay for the paper
with an unlinked margin and 423 pt otherwise, and the stage takes what is left, so nothing scrolls. The four format entries need about 310 of
the 351 pt at the default text size. `ViewThatFits` drops the glyphs when they do not fit, which leaves about
290 pt at `accessibility1`.

`make -C ios lint test build` at the end: lint clean, 137 tests in 10 suites on the Mac, app build without
warnings. The editor with "Frei" did not run on a simulator in this round, so the widths above are arithmetic from
the font sizes and the menu on "Frei" is unseen.

## Lessons

- Run the red phase for real. Against an empty layout two tests passed, which would have stayed hollow.
- A tolerance needs the unit of the guarantee. "Within 1 %" was wrong for 77 px cells; "whole pixels" is the rule.
- Flat-colour test images cannot tell a full-resolution export from an upscaled preview. Use detail finer than the
  preview can hold.
- iOS 26 draws a tick for every `step` of a `Slider`. The spacing slider has none and rounds in its binding.
- State that is invisible at rest needs no reset. The dropped photo's raised z-index was cleared in an animation
  completion, which raced with the next drop. Photos at rest never overlap, so it stays raised.
- A test count in the evidence must come from the run it names.
- Measure CPU time, not wall time, on a shared host. Integer loops in the split search made a debug-build 12-photo
  layout 7.6x faster (36 ms to 4.8 ms), which keeps the spacing slider smooth.
- A comparison with a tolerance is not transitive, so its winner depends on the visiting order. A faster search
  is "the same" only if it keeps that order and proves what it skips.
- Profile again after the big win. With the scan gone, a tie comparison that built four arrays was most of the
  time left.
- A test that reads pixels must require the image size first. Against the uncut layout the free render test read
  below a 1440 px image and crashed the run, which hid every other red result.
- A write that does nothing in most phases can hide a missing guard. A late-result test must keep the next load
  in flight while the late result arrives.
