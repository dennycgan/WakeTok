# Android device survey

Date: 2026-12-24.

Method: read-only MediaStore queries over adb, including folder names and
folder paths. File names were not queried. Full file paths were read only for
the nine videos in the speed test and are not published. Video codec and frame
rate are left to Cap A1.

Working set: `is_pending=0`. On Device-B, `is_trashed=0` as well. Pending and
trashed counts were 0 on both phones.

## Gallery comparison

- Device-A: the owner added the built-in gallery album counts and got 156.
  One album lists every video and contains 63 items, which double-counts the
  folder albums. Removing that album leaves 93, which matches MediaStore.
  The owner confirmed this on the phone.
- Device-B: the built-in gallery does not show a total, so no comparison was
  possible.

## Totals

| Device | Storage | Photos | Videos |
|---|---|---:|---:|
| Device-A | Internal | 30 | 63 |
| Device-A | SD card | — | — |
| Device-B | Internal | 7329 | 1622 |
| Device-B | SD card | 16 | 40 |
| Device-B | All | 7345 | 1662 |

The images/video URIs and `media_type` counts from the files URI matched.

## Folders

Folders are counted by storage volume and `bucket_id`.

| Device | Photo folders | Video folders | Combined folders | Folder sums equal totals | Same-name groups | Cross-storage same-name groups | Same `bucket_id` on two volumes | Missing id or empty name |
|---|---:|---:|---:|---|---:|---:|---:|---:|
| Device-A | 3 | 3 | 6 | Yes | 0 | 0 | 0 | 0 |
| Device-B | 46 | 30 | 61 | Yes | 5 | 1 | 0 | 0 |

Folder size distribution, combined folders:

| Device | 1–9 | 10–99 | 100–999 | 1000+ |
|---|---:|---:|---:|---:|
| Device-A | 3 | 3 | 0 | 0 |
| Device-B | 35 | 15 | 7 | 4 |

## Capture time

`datetaken` missing means empty or ≤ 0. Close match means `datetaken` and
`date_modified` differ by less than 2 seconds. After the ADR-A001 fallback
(capture time, then modified time, then date added), every item still had a
usable time. No timestamp was earlier than 2000 or later than the survey date.

| Device | Photos missing `datetaken` | Videos missing `datetaken` | Photo close-match share | Video close-match share | Still no time after fallback |
|---|---:|---:|---:|---:|---:|
| Device-A | 22 / 30 (73.33%) | 43 / 63 (68.25%) | 8 / 8 (100%) | 0 / 20 (0%) | 0 |
| Device-B internal | 5968 / 7329 (81.43%) | 357 / 1622 (22.01%) | 95.08% of comparable photos | 0.40% of comparable videos | 0 |
| Device-B SD card | 16 / 16 (100%) | 26 / 40 (65.00%) | — | 0% of comparable videos | 0 |

The close-match figures are counts only. They are not a conclusion about
whether `datetaken` is a real capture time.

## Photos

Pixel buckets use 1 MP = 1,000,000 pixels. Exact maximum width and height are
omitted.

| Device | JPEG | PNG | WebP | GIF | HEIC/HEIF | Other | Missing width or height | Orientation NULL |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Device-A | 4 | 25 | 1 | 0 | 0 | 0 | 22 | 30 |
| Device-B internal | 5267 | 2051 | 4 | 6 | 0 | 1 (`image/jpg`) | 0 | 7112 |
| Device-B SD card | 15 | 0 | 0 | 1 | 0 | 0 | 0 | 14 |

| Device | <12 MP | 12–24 MP | 24–50 MP | 50–100 MP | ≥100 MP |
|---|---:|---:|---:|---:|---:|
| Device-A | 8 | 0 | 0 | 0 | 0 |
| Device-B internal | 7230 | 64 | 23 | 6 | 6 |
| Device-B SD card | 16 | 0 | 0 | 0 | 0 |

Device-B orientation values other than NULL: 0 → 176, 90 → 36, 270 → 7.

## Videos

Resolution buckets use the short side. One extra bucket, 1441–2159, is listed
because two Device-B videos fall between 1440 and 2160. File sizes are bytes
from MediaStore. Codec and frame rate were not read.

| Device | MP4 | QuickTime | WMV | Other | Missing duration | Missing width or height |
|---|---:|---:|---:|---:|---:|---:|
| Device-A | 52 | 11 | 0 | 0 | 0 | 1 |
| Device-B internal | 1614 | 0 | 5 | 3 | 6 | 1 |
| Device-B SD card | 34 | 0 | 4 | 2 | 1 | 1 |

Other on Device-B internal storage is 2 MPEG-TS and 1 WebM. Other on the
Device-B SD card is 1 Matroska and 1 AVI.

| Device | ≤480 | 481–720 | 721–1080 | 1081–1440 | 1441–2159 | ≥2160 |
|---|---:|---:|---:|---:|---:|---:|
| Device-A | 13 | 41 | 8 | 0 | 0 | 0 |
| Device-B internal | 624 | 902 | 87 | 6 | 2 | 0 |
| Device-B SD card | 13 | 12 | 13 | 1 | 0 | 0 |

| Device | Portrait | Landscape | Square |
|---|---:|---:|---:|
| Device-A | 38 | 24 | 0 |
| Device-B internal | 1202 | 382 | 37 |
| Device-B SD card | 0 | 39 | 0 |

| Device | <15 s | 15–60 s | 1–5 min | 5–30 min | >30 min |
|---|---:|---:|---:|---:|---:|
| Device-A | 3 | 21 | 19 | 20 | 0 |
| Device-B internal | 513 | 788 | 291 | 12 | 12 |
| Device-B SD card | 0 | 3 | 10 | 9 | 17 |

| Device | Median size | p90 size | Max size | Larger than 4 GiB |
|---|---:|---:|---:|---:|
| Device-A | 8.9 MB | 310 MB | 470 MB | 0 |
| Device-B internal | 3.7 MB | 17.4 MB | 3.43 GB | 0 |
| Device-B SD card | 545 MB | 4.46 GB | 10.13 GB | 5 |

## Favourites

Device-A has no `is_favorite` column. Device-B: 369 photos and 112 videos.

## Camera, screenshots and screen recordings

| Device | Camera | Screenshots | Screen recordings | Other folders |
|---|---|---|---|---:|
| Device-A | 0 photos, 42 videos; found by the name Camera; standard `DCIM/Camera`; one folder | 25 photos, 0 videos; found by the name Screenshot, not Screenshots; one folder | 0 photos, 1 video; found by the name ScreenRecord; one folder | 3 folders; 5 photos, 20 videos |
| Device-B | Folders named Camera: 0 photos, 115 videos; two folders, one of them standard `DCIM/Camera`. Camera stills at survey time: 17 photos, 0 videos, in a vendor-specific folder under DCIM. Two further DCIM folders hold 23 photos and 0 videos; their burst use is inferred from the path and was not confirmed by capture. | 1594 photos, 0 videos; two folders; one found by the name Screenshots; one further screenshots folder uses a vendor-specific name | 0 photos, 0 videos; no folder matched the usual screen-recording names | 54 folders; 5711 photos, 1547 videos |

After the survey, the owner took one photo with the built-in camera on
Device-B and confirmed that a new photo is stored in the vendor-specific
folder under DCIM. That later photo is not included in the survey counts.
The two further DCIM folders are described as burst folders only by path
inference.

## Storage and read speed

Capacities are rounded to the nearest GB, with 1 GB = 1,000,000,000 bytes.
Read speed is the first `dd` read of each existing video larger than 200 MB,
to `/dev/null`. Figures are the values printed by `dd`, in MiB/s, because
`dd` uses 1024-byte units. Device-A has no SD card. Each listed storage had
at least three eligible videos.

| Device | Storage | Capacity | Free | Filesystem |
|---|---|---:|---:|---|
| Device-A | Internal | 121 GB | 87 GB | f2fs |
| Device-B | Internal | 113 GB | 15 GB | ext4 |
| Device-B | SD card | 248 GB | 174 GB | exFAT (reported as `texfat`) |

| Device | Storage | Read 1 | Read 2 | Read 3 |
|---|---|---:|---:|---:|
| Device-A | Internal | 489 MiB/s | 501 MiB/s | 495 MiB/s |
| Device-B | Internal | 259 MiB/s | 257 MiB/s | 331 MiB/s |
| Device-B | SD card | 14 MiB/s | 15 MiB/s | 15 MiB/s |

## What this means for later Caps

- Ordering cannot rely on `datetaken` alone: most photos on both phones have no capture time.
- Folder identity needs storage volume plus `bucket_id`: Device-B has same-name folders, including one name on both storages.
- A Screenshots rule that matches only the name Screenshots will miss Device-A.
- Device-A often has no MediaStore width or height for photos, so later Caps cannot assume those fields are present.
- Device-B has an SD card whose sequential read speed is far below internal storage, and that card holds videos larger than 4 GiB.
- Favourites can be counted from MediaStore on Device-B and are unavailable as a column on Device-A.
- Matching only the name Camera misses Device-B camera photos and finds only videos; the owner must decide the rule before sources are built.
- A full read of a 10 GB video from the SD card took about 12 minutes, so a cross-storage move needs progress and cancel.
- The A1 sample plan needs adjustment: Device-B's SD card has only 16 photos, and Device-A has 93 items in total.
- A1 needs to check whether WMV, AVI, MPEG-TS, Matroska and WebM can play; Device-B has all of these.
