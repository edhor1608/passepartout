# Passepartout

I wanted a white border around my photos without resizing each one by hand. Passepartout now has two ways to do that.

- **[On iPhone](#ios-app)**, frame individual photos or arrange up to 16 in a collage. Adjust the layout, preview it and save a new photo. Build the SwiftUI app from source.
- **[At the command line](#usage)**, pass a PNG, JPEG, TIFF or a directory to `prepare-image`. It writes one framed JPEG per image for manual upload to Instagram.

## Two details worth a look

[Saving the preview](https://github.com/edhor1608/passepartout/pull/79). The iPhone app uses the layout you saw in the editor when it renders the final collage. You can also [let the photos set the shape of the canvas](https://github.com/edhor1608/passepartout/pull/82).

[Testing a crop](tests/integration/prepare_image.integration.test.ts#L351-L374). An 80 × 40 image has a blue stripe at either end. A centered 60 × 40 crop removes both. Squeezing the photo gives you the right dimensions too, so the test reads pixels from the exported JPEG. [A mutation test run](https://github.com/edhor1608/passepartout/pull/81) exposed that gap.

## CLI export rules

- Adds the white-canvas look used for the final Instagram post.
- Exports landscape images as `3:2`, up to `2160x1440`.
- Exports portrait and square images as `3:4`, up to `1440x1920`.
- Uses a `57px` default border at full target size.
- Avoids upscaling small source images.
- Applies EXIF orientation before choosing landscape or portrait output.
- Strips EXIF/XMP metadata from the final JPEG.
- Never overwrites existing exports.

**Color profiles.** The CLI drops embedded ICC profiles without converting wide-gamut colors to sRGB. A Display P3 photo can look less saturated after export. Convert it to sRGB first if color fidelity matters.

## Prerequisites

- Bun 1.3 or newer.
- TypeScript through `bunx tsc`.
- `ffmpeg` and `ffprobe` on `PATH` are preferred. Bundled fallback binaries are installed through `bun install`.

## Install

```bash
bun install --frozen-lockfile
```

## Usage

Prepare one image:

```bash
bun run prepare-image /full/path/input.png --out /full/path/exports/photo
```

Prepare every supported top-level image in a directory:

```bash
bun run prepare-image /full/path/input-directory --out /full/path/exports
```

Set a custom border:

```bash
bun run prepare-image /full/path/input.jpg --out /full/path/exports/photo --border-px 0
```

## Options

- `--out <file-path-or-directory>`: required output path. For file input, this is a file path and the extension is normalized to `.jpg`. For directory input, this is the output directory.
- `--border-px <integer>`: optional non-negative border size. Default is `57`. `0` is valid.

## Output Rules

- File inputs print one output path.
- Directory inputs process top-level PNG, JPEG, and TIFF files in filename order and print one output path per export. If one image fails, the run writes no exports.
- Existing outputs are suffixed as `photo-1.jpg`, `photo-2.jpg`, and so on.
- Landscape inputs use centered cover fitting into an equal-border inner frame.
- Portrait and square inputs use contain fitting so the full source image remains visible.
- Transparent pixels are composited onto white.

## Quality Gate

```bash
bun run check
```

This runs TypeScript 7 typechecking, type-aware Oxlint, Oxfmt verification, unit tests, and the v1 integration test.
The integration test fixture helpers call system `ffmpeg` and `ffprobe`, so local checks still need both tools on `PATH`.

## Project Structure

- `src/cli/prepare_image.ts`: command parsing, file-vs-directory orchestration, and stdout/stderr behavior.
- `src/domain/prepare_image.ts`: source probing, layout selection, FFmpeg export, and all-or-nothing directory runs.
- `src/domain/prepare_image_layout.ts`: pure target, border, crop, and contain math.
- `src/domain/output_path.ts`: `.jpg` normalization, parent directory creation, and suffixing.
- `src/domain/media_process.ts`: FFmpeg/ffprobe process boundary.
- `tests/integration/prepare_image.integration.test.ts`: CLI and FFmpeg integration coverage.

## iOS App

`ios/` contains Passepartout for iPhone. Pick photos from the Photos library, and the app saves a framed copy of each one as a new photo, dated when it is saved. The originals stay unchanged. It uses the CLI's layout and `57px` border, held equal by a shared test fixture. It reads every format Photos stores, including HEIC and RAW, and needs permission to add photos. If you also allow access to all photos, a batch keeps running while you switch to another app, and iOS shows its progress. Without that access, the app loads photos only while it is open. If iOS ends this background work, or you stop it in the system UI, the photo in progress finishes and the batch pauses. Tap **Fortsetzen** in the app to continue with the rest. If iOS does not give the batch background work at all, iOS suspends the app about 30 seconds after you leave it, and the batch continues when you return.

The app runs on iPhone with iOS 26 or newer. To install it on your iPhone:

1. Install Xcode 26 or newer and xcodegen: `brew install xcodegen`.
2. Generate the Xcode project: `make -C ios project`.
3. Open `ios/Passepartout.xcodeproj`, connect the iPhone, and select it as the run destination.
4. Under **Signing & Capabilities**, select your own development team. Use a unique bundle identifier if needed. Click **Run**.
5. If the iPhone asks for it, turn on **Developer Mode** in **Settings > Privacy & Security**, then run again.

Before a PR, run `make -C ios check`. It lints, runs the kit tests on the Mac and on the simulator, and builds the app.

## Docs

- `docs/v1_split_plan.md`: product contract and split plan.
- `docs/plans/decisions-log.md`: decision log.
- `docs/plans/v1-prepare-image-layout.md`: layout slice notes.
- `docs/plans/v1-prepare-image-cli.md`: CLI slice notes.
- `docs/plans/prepare-image-directory-input.md`: directory input slice notes.
