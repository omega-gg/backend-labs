# Observations

Measures and findings behind the choices in `implementation.md`, dated.

## YouTube streams, 2026-12-14

References pulled on 2026-12-14: yt-dlp `66f1f42f8`, 117 new commits. The client versions didn't
change. yt-dlp now falls back to `ios_producer` for made-for-kids videos that `visionos` refuses,
and adds `android` for the muxed HLS of live streams, as the backend already does. Its client
notes still mark ANDROID streams as needing a PO token over HTTPS, and `ios_producer` as H.264 and
AAC only, with no token policy.

Method: curl, one player request per client, then 1 MB ranges at 0, 25, 50, 75 and 99% of a
stream, from a home connection with IPv4 only.

- **VISIONOS:** no 403 on 4 videos, and a 54 MB stream read whole in 10 MB ranges like the
  player does.
- **Made for kids:** VISIONOS answers `UNPLAYABLE` on `XqZsoesa55w`, so the backend falls back to
  ANDROID 20.10.38. Those streams answer 403: itag 136 from 50%, itag 140 from 25%, itag 251 from
  the start. IOS_PRODUCER 0.147.945 answers 206 at every offset for both itag 136 and 140.
- **ANDROID on a regular video:** `dQw4w9WgXcQ` answered 206 at every offset, so enforcement is
  selective, as yt-dlp noted for ANDROID_VR before it failed everywhere.
- **Safe mode:** it reads only the muxed `formats` of ANDROID. They were empty on 5 of 6 playable
  videos, only `dQw4w9WgXcQ` had itag 18, so safe mode has no sources for most videos. ANDROID
  21.26.364 is the same. VISIONOS, IOS and IOS_PRODUCER have no muxed formats either.
- **HLS for ordinary videos:** VISIONOS and IOS_PRODUCER return a `hlsManifestUrl`, IOS doesn't.
  Its variants are H.264 from 144p to 720p60, with the AAC audio in separate `EXT-X-MEDIA`
  renditions, so it's not muxed either. Its segments answered 200 at the start, middle and end.
- **VISIONOS experiment:** the occasional 403 on ordinary videos comes with `52227522` in the
  `fexp` parameter of the stream URLs. With it, the first 1 KB still answers 206, and 1 MB ranges
  answer 403 at any offset. On 9 requests with a new `visitorData` each, all 3 that had it
  answered 403 at 25%, and the 6 without answered 206. `52227521` looks like its control.
  Whether it sticks to a `visitorData`, which the backend keeps for the session, is not checked:
  every request had a new one. IOS_PRODUCER answered 206 on 8 requests, one of them with
  `52227522`. `test/youtube.sh stream` caught it on `TRACK 1080`.

## TMDB covers, 2026-12-14

Both covers were broken, and the movie `COVER` case still passed, because it only checked that a
cover was there. It needs an absolute URL now, and `COVER EPISODE` tests the show path.

- **Movie:** the backdrops page now starts with a sort menu whose links also have
  `class="block`, so the cover was the relative link of that menu. The images now link straight to
  `image.tmdb.org/t/p/original/`, and the first one is the cover.
- **Show:** the results of `search/tv` sit in `<div id="tv_results" class="search_results tv">`,
  so a match on `<div class="search_results tv` found nothing.

## Facebook sources, 2026-12-14

The CI failed on facebook `TRACK` from the scheduled run of 2026-12-10 on, with no sources. The
embed page and the watch page now give `dash_manifest`, `dash_manifest_url` and
`dash_manifest_xml_string` as null without a login, locally and on the CI. That manifest held VP9
or AV1 up to 1080p.

- **What's left:** on 6 videos of the test feed, `sd_src` is on all 6, 640 wide in its
  `vencode_tag`, and `hd_src` on 3, 1280 wide. The watch page has MP4 links too, as
  `browser_native_sd_url` and `browser_native_hd_url`.
- **yt-dlp:** its recent Facebook changes are about logged-in users, with browser impersonation for
  the tahoe request, nothing for this.
- **Gone video:** its embed page has neither field, so both are checked before use.

## Internet Archive servers, 2026-12-15

- **CI:** `archive TRACK AUDIO` failed at the stream level with http 000, and locally too. Its
  source was on `ia600405.us.archive.org`, the `d1` of the item, which didn't answer in 20 s. The
  item's `server` and `workable_servers` were `ia800405.us.archive.org`.
- **Wrong folder:** the answer lists `alternate_locations` first, with their own `server` and
  `dir`. So the first `dir` was `/0/items/<item>` of `dn720301.ca.archive.org`, where `d1` uses
  `/2/items/<item>`, and the source mixed both.
- **Half an hour later:** `ia600405` answered again, 206 with `/2/items/<item>` and 502 with
  `/0/items/<item>`, the folder the backend used. Its `workable_servers` still only listed
  `ia800405.us.archive.org`.
- **Redirect cost:** over 6 alternate runs, the first 64 KB took 0.84 to 0.91 s on `d1` with its
  folder, and 1.48 to 1.74 s through `download/<item>/<file>`, once 3.2 s. The redirect alone took
  0.53 to 0.62 s, to `ia800405` or `dn720301.ca`, which answered in about 1.2 s directly.
- **yt-dlp:** in `reference/yt-dlp/yt_dlp/extractor/archiveorg.py`, its formats and thumbnails
  are `https://archive.org/download/<item>/<file>` too, from the `files` of `metadata/<item>`, and
  it never reads `d1`, `server` or `dir`.

## YouTube account Shorts, 2026-12-17

The first page of each account feed, with the TV client and a signed-in account:

- **History:** 15 tiles, all `TILE_CONTENT_TYPE_VIDEO`. 5 of them are Shorts, which only shows in
  their `reelWatchEndpoint`, so they were already listed.
- **Subscriptions:** 30 video tiles, 15 of them in the `Most relevant` shelf we skip, then a shelf
  of 15 `TILE_CONTENT_TYPE_SHORTS` tiles with the same `contentId` and title fields. They were
  skipped until 1.0.142, so the page gave 15 tracks instead of 30.
- **Recommendations:** 20 video tiles and no Shorts.
- **Covers:** the 6 Shorts tried all have a `maxresdefault.jpg`.

## YouTube visitor experiment, 2026-12-18

MotionMonkey on Android played some YouTube videos without sound, with FFmpeg's
`HTTP error 403 Forbidden` on the audio, more often after switching between videos. The 403 is
for the whole URL: FFmpeg retried it for 11 s and kept getting it.

- **The experiment:** every failing URL had `52227522` in `fexp`, and the working ones
  `52227521` or neither. One visitor kept the same `fexp` on 4 player requests, and about 4 in 10
  new visitors were in it, on the phone and from a PC.
- **The limit:** for `aqz-KE-bpKQ` in the experiment, the largest range that worked from byte 0 was
  64.5 s of itag 251 and 140, about 1.04 MB, and 69.4 s of itag 399, 14.9 MB. On 4 videos it was
  33 to 69 s depending on the format. A 256 KB range past it, at a quarter, half or the end of the
  file, also got 403, and 512 KB chunks from the start stopped after 1 MB of audio. So smaller
  requests don't help, only another visitor does.
- **Why the audio:** FFmpeg asks 10 MB at a time, which covers the whole 10 MB audio file of
  `aqz-KE-bpKQ` and only the first 10 MB of its 136 MB video. The video played alone, and would
  have stopped after about a minute.
- **Not every video:** `dQw4w9WgXcQ` served its whole audio in the experiment, from the PC and on
  the phone. The ID only shows in the stream URLs of the answer.
- **Not the format:** the opus and AAC audio, with or without `xtags=drc=1`, failed alike.
- **With 1.0.143:** 14 cold starts of `aqz-KE-bpKQ` on the phone, 5 of them got a visitor in the
  experiment and asked for another one, and all 14 played with sound.
- **The retry is luck:** the new visitor can be in the experiment too. Out of 6 retries by hand,
  1 was, and `sh test/youtube.sh stream` got 2 audio 403 out of 27 tracks.
- **Other sources, from `sh test/measure-youtube-experiment.sh`:** with a visitor in the
  experiment, IOS_PRODUCER served whole files on 3 tries, but only H.264 and AAC up to 1080p. The
  HLS segments of the VISIONOS `hlsManifestUrl` served whole, first, middle and last, on 3 videos,
  up to 2160p60 VP9 with separate AAC audio.
- **PO tokens don't help, from `node --use-system-ca test/potoken/test.mjs`:** tokens minted with
  BotGuard, from the visitor for the URL and from the video for the player request, left the
  VISIONOS ranges at 403. For a visitor in the experiment ANDROID, IOS and MWEB only return a
  `serverAbrStreamingUrl`, SABR, with no stream URL, and yt-dlp warns of a "SABR-only streaming
  experiment". Only itag 18, 360p, keeps a URL, and it serves whole with or without a token, so
  it can't tell whether a token is valid.
- **NewPipe:** NewPipeExtractor also uses VISIONOS with a new visitor and no token, and has the
  same 403 after about a minute, its pinned issue #13824 since 2026-10. Its PO token provider does
  nothing until it supports SABR.

## Twitch search, 2026-12-21

- **The failure:** `searchFor` answered `failed integrity check`, code `IntegrityCheckFailed`, with
  `"searchFor":null`, for `mobile_web` and `web`. Both searches listed only the hub, and the tests
  still passed because it counted as an entry. They now fail with "only the hub".
- **What still answers:** `searchUsers` and `searchCategories`, with the same client id. There is
  no `searchVideos`.
- **With 1.0.36:** `starcraft` and `dark souls` got 40 channels each. For videos, `starcraft` got
  51, `zerator` 25, `pokémon red` 23 and `dark souls` 21, without duplicates.
- **With 1.0.37:** the 40 channels of `searchUsers` were nearly all offline, 0 live for `starcraft`
  and 1 for `gta 6`, `zerator` and `dark souls`. `searchStreams` answers too and only lists live
  channels, 40 of them for `starcraft`, `gta 6` and `dark souls`, 12 for `zerator`. `searchUsers`
  puts the exact channel first, so its first 3 are kept.
- **curl is not a valid check:** its requests to `gql.twitch.tv` got `"data":{}` for every query,
  even an unknown field, while clientVBML got real answers at the same time.
