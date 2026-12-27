# Scrubbing on Android: problems, fixes and room to improve

Date: 2026-12-26. Covers Cap A3.4, A3.4b, A3.4c and A3.4d.
Decisions: ADR-A006 (release) and ADR-A007 (previews). Shared behaviour:
ADR-040 Decision 13 in [`docs/DECISIONS.md`](../DECISIONS.md).

This report explains what went wrong, what was tried, why the iOS solution was
not enough, how the two platforms differ now, and what could be improved later.
It is background. The rules are in the ADRs.

## Summary

The owner reported one feeling, "the preview is slow and playback starts
somewhere else". It was three separate problems.

| Problem | Cause | Fix |
|---|---|---|
| Playback starts on another second than the one shown | Lifting the finger moves it by a pixel or so. On a 2-hour video one pixel is about 20 seconds | A3.4b: keep the second the finger rested on (`e03f26e`) |
| The second is right, but the picture is another one | On some videos the system frame grabber uses another timeline than the player | A3.4d: take previews from a second player (`7d3762b`) |
| Previews appear late | The system frame grabber starts a new decoder for every frame | A3.4d: the second player keeps one decoder open |

The first two look the same to the user. The logs could tell them apart: the
first changes the second that is committed, the second does not.

## Problem 1: playback starts on another second

**Found:** Device-B, a video of more than two hours, more than 10 seconds off.
Device-A, a video of about 23 minutes (22:38), 1 to 3 seconds off.

**What the logs showed.** The committed second and the second playback started
on were always equal. So the player was right. The finger had moved 0.3 to
3.1 pixels, 2 to 126 ms before the phone reported the lift.

**What was already there.** iOS had the same complaint in Cap 19.8 and fixed it
in shared code (`b94db5f`): commit the last second painted in the bubble, not
the last finger position. Android runs the same code.

**Why that was not enough.** On iOS the last movement had not been painted yet,
so ignoring unpainted movement was enough. On the Android test phones the
jitter was often painted for one or two frames before the lift.

**Fix.** On Android only, a second shown for at least 150 ms counts as a rest.
Release returns to it when the finger left it at most 150 ms earlier and moved
at most 6 pixels.

**Detour.** The first limit was 3 pixels. It came from only five examples, the
largest 1.5 pixels. The next phone check had one jitter of 3.05 pixels, which
put playback 110 seconds away.

## Problem 2 and 3: wrong and slow previews

What happened, in order:

1. **System frame grabber, first version (A3.4).** `MediaMetadataRetriever`
   with `OPTION_CLOSEST`, on its own thread. Device-A p90 1088 ms, Device-B
   282 ms.
2. **Cache.** About half of the decoding on Device-A repeated the second under
   a resting finger. A cache of 64 pictures removed that. New seconds were not
   faster: Device-A p50 432 ms, p90 1002 ms. The owner felt little difference.
3. **An AVI without any preview.** The first guess was a decoder timeout. The
   log disproved it: opening the file failed after about 15 ms, and no decoder
   was created. Android itself ships no AVI parser [1], so the system most
   likely cannot read this file type. Media3 has its own parser [2].
4. **Experiment with a second player (A3.4c), first try.** Frames went to an
   `ImageReader`. Device-A crashed twice. Its hardware decoder writes a private
   format that the CPU cannot read, and the crash is native, so Kotlin cannot
   catch it.
5. **Second try, through the GPU.** The decoder draws into a `SurfaceTexture`,
   the GPU scales it down and the small picture is read back. This is the same
   path as the main picture on Android 10, so any format the phone can play
   works.
6. **The two methods returned different pictures.** The first suspicion fell on
   the new method. It was wrong. Taking the same frame twice, drawing it again,
   opening a new grabber each time and flipping the picture all showed that the
   second player was consistent.
7. **Measuring the offset.** One system picture was compared with player
   pictures every 0.5 seconds, at 15, 50 and 85 percent of the video. The first
   run gave 2.0, 2.0 and 1.5 seconds early. The second run gave 2.5 and 2.5
   seconds; at 85 percent the picture hardly moved and gave no answer.
8. **Cause.** That file has a shorter duration in Media3 than in the system, by
   2543 ms. This fits an edit list that tells players to skip the start. Media3
   applies it [3]. The Android 10 parser limits the skip to the time of the
   first frame and ignores lists with more than one entry [4]. The other five
   videos that both methods could open had nearly equal durations (44 ms apart
   at most) and no offset. The edit list of the file itself was not inspected.
9. **Production (A3.4d).** The second player replaced the system frame grabber.
10. **A rule that was removed in review.** The plan rejected frames more than
    about one frame away from the target. That would have shown grey previews in
    screen recordings, where frames can be seconds apart, and at the start of
    videos whose first frame is not at 0. The player shows exactly that frame
    after release, so it is the right preview.

### Results

Time for a preview that is not in the cache, in ms:

| | Device-A p50 | p90 | Max | Device-B p50 | p90 | Max |
|---|---:|---:|---:|---:|---:|---:|
| A3.4, system frame grabber | 432 | 1002 | 1349 | 137 | 206 | 420 |
| A3.4c, system, 3 videos on each phone | 808 | 2257 | 3091 | 290 | 564 | 653 |
| A3.4c, second player, same videos | 206 | 711 | 1373 | 209 | 529 | 1462 |
| A3.4d, second player, final check | 282 | 572 | 726 | 68 | 194 | 641 |

The rows use different videos, except the two A3.4c rows. Those two are the
fair comparison. The owner confirmed on Device-A that the picture on the video
with the offset now matches and that previews appear quickly.

## Why the iOS solution was not reused

Most of it was. The bubble, the one-second steps, one request at a time, the
short reuse of the previous picture, the request for the last picture, the
rule for release and the behaviour after release are shared Dart code. They
came to Android without work. What could not be shared is the native part, and
that is where the problems were.

1. **The system tools only look alike.** iOS uses `AVAssetImageGenerator` with
   zero tolerance. It returns the time of the picture it really took, and iOS
   uses the same framework for playback. On Android the system frame grabber
   and Media3 are two separate programs with two file parsers.
2. **The iOS safety check was switched off without noticing.** On iOS, Dart
   rejects a preview whose real time is more than one second from the request.
   The Android grabber does not report the real time, so Android returned the
   requested time. The check then always passed, and the logs looked perfect.
   This is the main lesson.
3. **An assumption was not tested.** The A3.4 plan stated that
   `OPTION_CLOSEST` gives the picture shown after release. In the Android 10
   source it does decode up to the target [5], but on the grabber's own
   timeline. Nobody compared the two timelines.
4. **The reason for the iOS release fix was only in a commit message.**
   `b94db5f` was never added to ADR-040. That it depends on the jitter not
   being painted was not visible when Android was planned.
5. **Hardware differs more.** Decoder speed, private picture formats and touch
   reporting vary between Android phones.

## How the two platforms differ now

| | iOS | Android |
|---|---|---|
| Source of previews | `AVAssetImageGenerator`, a new one for each request | A second ExoPlayer that stays open for the current video |
| Exactness | Zero tolerance; the real time is returned | Same exact seek as the main player |
| Check in Dart | Rejects pictures more than 1 second away | Never rejects: the requested time is returned |
| Why the picture matches | One media framework for both | One player library, one timeline |
| Cache | None in the native part | 64 pictures for the current video |
| Leaving the video | A picture in progress is finished | The picture in progress is stopped and the decoder freed |
| Release | Last painted second (ADR-040, `b94db5f`) | The same, plus the rest rule (ADR-A006) |
| Measured time | 14 to 388 ms, 22 pictures from 5 videos (Cap 18.5) | See the results above |
| Cost | Little code | About 570 lines, and a second decoder while scrubbing |

## Room to improve

None of these is planned. Start with a measurement on Device-A.

1. **Open earlier.** Opening takes 0.2 to 0.6 seconds. Opening when the finger
   touches the bar would hide part of it. It needs a new shared call. iOS debt
   442 lists the same idea.
2. **Media3 scrubbing mode.** Version 1.11.2 has `setScrubbingModeEnabled`.
   Assessed from its source on 2026-12-26 and not tried, because the gain looks
   small here [6]:
   - It avoids going back to the key frame only when the finger moves forward
     within the same group of pictures. In the final check on Device-A, at most
     8 of 25 steps were forward by 5 seconds or less.
   - It avoids flushing the decoder only for videos without reordered frames.
   - It asks the decoder to run faster. The Device-A decoder logs that it does
     not support that setting. On Device-B, where previews are already fast,
     only the MPEG-4 decoder used for the AVI logs this.
   - It can hold back a seek until the previous frame is shown, so the handling
     of old frames in `PreviewPlayer` would have to be checked again.

   It becomes interesting if slow forward drags on short videos feel slow.
3. **Decode ahead.** Prepare the next second in the direction of the drag while
   the decoder is idle.
4. **Free the second decoder after some idle time.** Today it stays until the
   video changes. This matters if a later Cap prepares the next video in
   advance or a phone allows few decoders.
5. **Report the real picture time.** The contract could carry the real time and
   a mark for "exact seek result". Then the logs and Dart would see a wrong
   picture, and screen recordings would still work.
6. **Release limits.** The three values in ADR-A006 are fixed. They could depend
   on the seconds per pixel. Read the logs after longer use first.
7. **Fine control on long videos.** On both platforms one pixel can be 20 to 36
   seconds, so many seconds cannot be selected. A slower mode, for example when
   the finger moves up, would be a new product decision.
8. **Sharper small pictures.** Large videos are scaled down in one step, which
   can look rough. Not reported so far.

## Known limits
- The AVI on Device-B has previews only up to 87:43, where playback also stops.
- Videos with rotation data and HDR were not tested. The owner waived a separate
  check in A3.5.
- The way the last picture is found when the end has no frame is covered by unit
  tests only.
- Whether Android 11 has the same offset was not tested. Its parser handles more
  kinds of edit lists [7].

## Correction
The message of commit `7d3762b` says that the system started a software decoder
for every frame. That is wrong. The A3.4b logs show a new hardware decoder for
every preview: 115 of 115 on Device-A and 99 of 99 on Device-B. The cost is
starting a decoder each time, not decoding in software. The measurements and the
decision are not affected.

## Lessons
- When a system tool cannot report a value that a safety check needs, treat the
  check as missing. Do not fill in the expected value without saying so.
- Before replacing an iOS system call, compare its result with the player on
  real files, including edited ones.
- Write the reason for a fix into the ADR, not only into the commit.
- When two methods disagree, suspect both.
- Set a limit from more than a handful of examples, or say that it is a guess.
- Check a cause in the logs even when the fix works. The software decoder was
  assumed from source code and stood in the plan for most of a day.

## Sources
Android source was read in public mirrors, not on the phones. Manufacturers can
change it.

1. Android extractor list:
   <https://source.android.com/docs/core/media/updatable-media>
2. Media3 1.11.2, `AviExtractor`. It reads the first `movi` list and then
   reports the end of the file, which fits the stop of the AVI at 87:43.
3. Media3 1.11.2, `BoxParser`, edit lists.
4. Android 10, `MPEG4Extractor.cpp`: `elst` parsing and `MPEG4Source::init`
   (LineageOS 17.1 mirror).
5. Android 10, `FrameDecoder.cpp`: `VideoFrameDecoder::onOutputReceived`
   (LineageOS 17.1 mirror).
6. Media3 1.11.2, `ScrubbingModeParameters`,
   `ExoPlayerImplInternal.shouldSkipKeyFrameReset` and
   `MediaCodecVideoRenderer`.
7. Android 11, `MPEG4Extractor.cpp`: `elst` parsing (LineageOS 18.1 mirror).
