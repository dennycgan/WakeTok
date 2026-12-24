# Cap A1: playback proof of concept

Date: 2026-12-24. Experiment: `7d13174` on branch `android-poc-a1`, not merged.
Decision: ADR-A004.

## Question
Can a Flutter feed with native Android video scroll fast and stably enough on
Device-B?

**Answer: yes.** The owner accepts the feel on Device-B. Device-A works.

## Method
- Profile build. The owner swiped by hand through the phone's own files, in
  random order, two videos for every photo. No fixed sample and no scripted
  scrolling.
- One ExoPlayer (Media3 1.11.2), 80 ms dwell, sound on.
- First-frame time runs from binding the player to the first rendered frame of
  that request. It does not include the dwell.
- "Cancelled" means the owner left before the first frame. Percentiles use the
  nearest-rank method and cover successful attempts only.
- Run 1 used one shared texture, and Device-A used a software decoder. Run 2 is
  the committed version: a new texture for each video, and hardware decoding on
  both phones.

## First attempts

| Device | Storage | Run | Attempts | Success | Error | Cancelled (500 ms or more) | p50 | p90 | Max |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|
| Device-B | Internal | 1 | 73 | 72 | 0 | 1 (0) | 142 ms | 178 ms | 764 ms |
| Device-B | Internal | 2 | 28 | 28 | 0 | 0 | 145 ms | 197 ms | 802 ms |
| Device-B | SD card | 1 | 20 | 11 | 0 | 9 (2) | 243 ms | 683 ms | 805 ms |
| Device-B | SD card | 2 | 20 | 10 | 2 | 8 (7) | 227 ms | 720 ms | 838 ms |
| Device-A | Internal | 1 | 18 | 18 | 0 | 0 | 153 ms | 338 ms | 467 ms |
| Device-A | Internal | 2 | 32 | 32 | 0 | 0 | 155 ms | 328 ms | 683 ms |

Repeated videos on internal storage, both runs: Device-B 57 of 57 succeeded,
p90 157 ms; Device-A 17 of 18 succeeded, p90 337 ms.

- Internal storage meets the 500 ms target on both phones.
- The SD card does not. All 17 cancelled attempts there ended before the file
  information was read, so the wait is for the card, not for decoding. The owner
  accepts this.
- Both errors in the table are containers that Media3 does not support.
- No crash was seen in these two runs.

## Problems found and fixed

| Problem | Cause | Fix |
|---|---|---|
| Portrait photos and videos were too small | A layout wrapper let them shrink but not grow | Fill the page and fit inside it |
| Some videos were refused | The support check rejected formats above the declared decoder limits | Let Media3 try them |
| No video played on Device-A | The hardware decoder refused the buffer count that an `ImageReader` surface asks for | `SurfaceTexture` on Android 10, with decoder fallback |
| Green strip on Device-A | The software decoder pads the picture and the `ImageReader` path does not crop it | Same as above |
| The previous video flashed for one frame | The first-frame event arrives before the picture, and the shared texture still held the old one | A new texture for each video, with the cover underneath |

## Memory
Checked by design, not by a long test. A finished texture is released as soon
as the next video starts, so at most one is kept. In Flutter 3.41.9, releasing a
`SurfaceProducer` closes its image readers and images and removes the texture
from the engine. Decoded thumbnails are held in Flutter's image cache, which is
limited to 100 MiB by default.

## Not covered
- Long scrolling with memory measurement (Cap A8).
- Android 12 and later.
- Sharp photos, zoom and special video formats (Cap A3).
- Setting a new texture on Device-A blocked the interface thread for more than
  16 ms in 20 of 43 cases, up to 117 ms. On Device-B the longest was 12 ms.
  Cap A3 handles this.
