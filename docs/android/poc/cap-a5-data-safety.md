# Cap A5.0: data-safety test for moving and deleting

Date: 2026-12-30. Experiment: `360fa3e` on branch `android-poc-a5`, not merged.
Decision: ADR-A011.

## Question
Can WakeTok move files and delete them permanently on Android 10 and 11 without
losing anything?

**Answer: yes, in every case that was tested.** No content was lost on the
emulators or on the two phones, and no file that existed before the test
changed.

## Method
- A native test page in a debug build. It uses its own Kotlin code for moving,
  copying and deleting; no production code was changed.
- Emulators first (Android 10; Android 11 with a virtual SD card), with
  generated files. Then Device-B, then Device-A, with photos and videos that
  the owner took for the test and a few generated files.
- On the phones the owner tapped every move, copy, delete and system dialog.
- **A lock in the code protected everything else.** When the page is opened for
  the first time it records what is in the media library. After that a file can
  be changed only if it is newer than the lock and its size matches no locked
  file, or if it is in a folder named `WakeTokTest`. The check runs again right
  before each write.
- Each operation was compared before and after: SHA-256, size, modified time,
  capture time, location and favourite mark.

## The lock

| | Device-B | Device-A |
|---|---:|---:|
| Items locked | 10,982 | 105 |
| Items that could be changed right after locking | 0 | 0 |
| Items still locked at the end | 10,982 | 105 |

Trying to move, copy or delete a locked file was refused each time, without a
system dialog. The files taken before the lock had the same SHA-256 at the end.
On Device-B the log kept only four of the nine planned refusals, because the log
was cleared or overwritten; the owner saw the others on the screen.

## Where a file can go

| Way | Photo | Video | Checked on |
|---|---|---|---|
| Android 11, move within one storage | Folders under `DCIM`, `Pictures` | Folders under `DCIM`, `Movies`, `Pictures` | Emulator, Device-B |
| Android 11, copy and delete the original | The same, and any folder that already holds a photo | The same, and any folder that already holds a video | Emulator; on Device-B between storages only |
| Android 10, change the path | Any existing folder | Any existing folder | Emulator, Device-A |

Agreeing in the system dialog does not lift the folder limits.

## Phone results

| Test | Device-B | Device-A |
|---|---|---|
| Move a photo within one storage | Passed, 1 system dialog | Passed, to `Download`, no system dialog |
| Move a video within one storage | Passed | Not run |
| Move a photo to a folder that Android 11 does not allow | Refused, file unchanged | Does not apply |
| Move to a folder with a file of the same name | Renamed, both files kept | Renamed, both files kept |
| Name ends in `.avi`, content is MP4 | Name kept | Not run |
| Copy a favourite photo to `Movies` on the SD card and back | Passed; location, capture time and favourite kept | Does not apply |
| Copy a video to the SD card | Passed; location and capture time kept | Does not apply |
| Permanent delete | Deny kept the file; Allow removed file and entry | Removed file and entry, no system dialog |

The modified time was one second later after a copy to the SD card. The card
appears to store even seconds only.

## Emulator only
These passed on the emulators and were not repeated on a phone:
- Force stop during the copy, before publishing, after publishing and after
  deleting the original. At least one complete file was left each time, and
  only unpublished temporary files were removed.
- Android 10: force stop after the path changed but before the media library was
  updated. The file was found again with the same identifier.
- SD card removed during a copy and while the delete dialog was open; not enough
  space before and during a copy. The original was kept.
- Original changed or missing after the copy was published. Both files, or the
  copy that was left, were kept.

## Findings for the production code
- The system can report success although nothing changed. The file and the
  media library entry must be checked again.
- After a copy the modified time and the favourite mark have to be written back.
- Without the type that belongs to the extension, Android 11 renames `x.avi`
  with MP4 content to `x.avi.mp4`.
- On Android 10, changing a path can replace a file of the same name. The name
  has to be reserved first.
- When an installed version starts to ask for legacy storage, the system can
  take back the storage permission once. This happened on the Android 11
  emulator and not on the Android 10 one. New installs are not affected.
- A new entry can have no size or modified time for a few seconds.

## Not tested
- A video over 4 GB (owner's decision). The original is deleted only after the
  whole copy has been read back and matches.
- A force stop on a phone. The production code is checked there in A5.2 and
  A5.4.
- An error while the original is being deleted. This was checked by reading the
  code only; A5.4 adds unit tests.
- FAT32 on a real SD card (the format of the virtual card was not recorded),
  power loss, and Android 12 and later.

Android unit tests on the experiment branch: 249 passed, 0 failed.
