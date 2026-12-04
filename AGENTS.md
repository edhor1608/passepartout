# AGENTS.md

## Purpose

This repo is a v1 Instagram image-prep tool. The production surface is one command:

```bash
bun run prepare-image <input> --out <file-path-or-directory> [--border-px <integer>]
```

The command accepts PNG, JPEG, and TIFF images or a directory of those images, places each image on a white canvas, and exports high-quality baseline sRGB JPEGs for manual Instagram app upload.

The iPhone app in `ios/` applies the same layout to photos from the Photos library. See [iOS App](#ios-app).

## Compatibility

Add compatibility code only for a documented consumer or an explicit
compatibility requirement.

## Prerequisites

- Bun 1.3 or newer.
- TypeScript through `bunx tsc`.
- `ffmpeg` and `ffprobe` on `PATH` are preferred. Bundled fallback binaries are installed through `bun install`.

## Install

```bash
bun install --frozen-lockfile
```

## Quality Gates

Use `bun run check` before PRs. It runs TypeScript 7 typechecking, type-aware Oxlint, Oxfmt verification, unit tests, and the v1 integration test.
The integration test fixture helpers call system `ffmpeg` and `ffprobe`, so local checks still need both tools on `PATH`.

## Common Commands

```bash
bun run prepare-image /full/path/input.png --out /full/path/exports/photo
bun run prepare-image /full/path/input-directory --out /full/path/exports
bun run prepare-image /full/path/input.tiff --out /full/path/exports/photo.png --border-px 0
bun run prepare-image --help
```

## Test Layers

- `bun run test:unit`: pure layout and output path tests.
- `bun run test:integration`: the v1 CLI/FFmpeg integration test.
- `bun run test:fast`: unit plus v1 integration tests.
- `bun run test:all`: every Bun test with an explicit 30 second timeout.

## Originals and Real Photos

Automated tests use generated fixtures. You may read Jonas's local photos without asking when real camera data or composition matters, and you may write test exports next to them.

- Never edit, rename, move, delete, or commit an original.
- Before a test export next to an original, pick a unique `--out` base name and check that its `.jpg` path does not exist. Take the written path from stdout.
- Delete a test export only when stdout printed exactly the path you checked. Leave a suffixed or unexpected path in place and report it.
- Never select files to delete by glob, name pattern, suffix range, or directory scan.
- Never commit personal photos or exports made from them.

## Architecture Map

- `src/cli/prepare_image.ts`: command parsing and stdout/stderr behavior.
- `src/domain/prepare_image.ts`: source probing, layout selection, FFmpeg export, and all-or-nothing directory runs.
- `src/domain/prepare_image_layout.ts`: pure target, border, crop, and contain math.
- `src/domain/output_path.ts`: `.jpg` normalization, parent directory creation, and suffixing.
- `src/domain/media_process.ts`: packaged FFmpeg/ffprobe process boundary.

## Known Gaps

- **Wide-gamut originals are not converted to sRGB.** The FFmpeg graph keeps the pixel values and drops the ICC profile, so viewers read the export as sRGB. A Display P3 PNG whose red is sRGB `(252, 0, 0)` exports as `(230, 51, 33)` without a profile, a visibly duller red. iPhone photos are usually Display P3. Do not report sRGB conversion as working until a test proves it.

## iOS App

`ios/` holds a SwiftUI iPhone app that frames photos picked from the Photos library and saves each result as a new photo. Its layout is a Swift port of `src/domain/prepare_image_layout.ts`. `tests/layout_parity.test.ts` generates the fixture the port must match. After a deliberate layout change, regenerate it with `UPDATE_LAYOUT_PARITY=1 bun test tests/layout_parity.test.ts`.

The Collage mode lays out 1 to 16 photos in justified rows on one canvas and saves one photo. It has no TypeScript counterpart; its decisions and statechart live in `docs/plans/ios-collage.md`.

The app needs Xcode 26 or newer and `xcodegen` (`brew install xcodegen`). The kit tests run on the Mac host, so `check` and `test` also need macOS 26 or newer.

```bash
make -C ios check         # swift-format lint, kit tests on the Mac and the simulator, app build
make -C ios test          # kit tests on the Mac host only
make -C ios run           # build, install, and launch on the booted simulator
make -C ios build-device  # signed build for a real iPhone
make -C ios format        # apply swift-format
make -C ios formal        # TLA+ model of the batch queue, needs Java 11+
```

- `ios/PassepartoutKit/`: all logic and tests: layout port, photo framer, framing and collage sessions, collage layout and renderer, Photos bridge.
- `ios/Passepartout/`: the SwiftUI app shell.
- `ios/project.yml`: the xcodegen spec. The generated `ios/Passepartout.xcodeproj` is gitignored.
- `ios/formal/`: TLA+ model of `FramingSession` and `BatchKeepAlive`. `.claude/skills/verify-batch-queue/SKILL.md` says when to rerun and update it.

## Branch Knowledge

For feature branches, update the relevant markdown in `docs/plans/` with the problem, decisions, commands run, and lessons learned.

## Agent skills

### Issue tracker

Executable work is tracked in Linear Issues/Subissues; durable planning knowledge lives in Linear Documents. See `docs/agents/issue-tracker.md`.

### Triage labels

Use the repo triage mapping with Linear `AFK` for agent-ready work and `HITL` for human-led work. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context repo: read root `CONTEXT.md` and root decision docs before domain-sensitive work. See `docs/agents/domain.md`.
