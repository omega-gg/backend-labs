# Implementation notes

Technical findings on reaching video bytes quickly from VBML. Numbers are measurements unless marked otherwise, with their date and sample size, because these sites change often.

## VBML engine

### Limits that shape a backend

| Limit | Value | Source |
| --- | --- | --- |
| Statements per routine | 300, the script is rejected above that | `WBackendUniversal.cpp` |
| `FOREACH` nesting | 3 levels | `WBackendUniversal.cpp` |
| Chained requests | 100 | `WControllerMedia.cpp` |
| `reload` retries | 10 | `WControllerMedia.cpp` |
| `JS_CALL` | new engine per call, 5 s limit, string arguments, no `fetch` | `WBackendUniversal.cpp` |

- A routine sets `url`, the engine downloads it, and the script gets the whole body as `data`. A script cannot stream or stop a response early, so response size is a direct cost.
- Source flows follow only the first next query, so a source flow cannot race two clients.
- Scripts see `data`, `url` and `urlRedirect`, but no status or response headers. `skipError` delivers error bodies.
- There is no JSON parser. `JSON_EXTRACT` is a text search and can match a value reading `"name"`.
- A non-empty `body` makes a POST. A non-null empty `header` sends a GET and drops the body.
- `global` lives in memory per backend, so it is lost on every process start. `reload()` does not clear it.
- `DATE` is in seconds. `expiry` is an absolute time in seconds.
- `# VBML x.y.z` on the first line is the effective API version. The `api:` key is never read.

### Quality selection

`medias` and `audios` are hashes keyed by `144` through `2160`. Any other key becomes the default quality. The player picks the exact quality, then the nearest lower, then the nearest higher.

### Version propagation

- **Releasing a backend change:** bump its `version:`, update its row in `index.vbml`, bump the index `version:`, run `dist/generateLite.sh`.
- **Comparison:** rows are compared with equality, not order, so a downgrade propagates too.
- **Testing trap:** a row that differs from the file's `version:`, or from the stored index, downloads the file from GitHub `master` over the local copy, even in dev builds. `--index` skips that update.
- **Index rows:** a row with a space in any field is silently dropped, because it must split into exactly 4 values.

### Where apps load backends

| Build | Behavior |
| --- | --- |
| Dev (`SK_BACKEND_LOCAL`) | Copies `<exe dir>/../../backend` to storage on every start, without an index update. MotionBox, MotionMonkey, tevolution and Sky-runtime also watch that folder and reload |
| Deploy (`SK_DEPLOY`) | Copies the bundled `backend` on first run, then updates from GitHub `master` |

clientVBML and Sky-runtime take `--index=<url>`, an index to load instead, with the backends next to it and no update. The tests pass `build/backend/index.vbml`, so any build tests the lab.

`<exe dir>/../../backend` is the real repo (`omega-gg/backend`), and this one is the lab. A lab change goes there to be tried in an app and released: the file with CRLF endings, and the next index version of the real repo, which can be ahead of the lab.

`sh build.sh <platform> all` makes a deploy build, because it ends with `build.sh <platform> deploy`. So testing local backends in another app needs the separate steps.

### Quitting from a handler

`QCoreApplication::exit()` emits `aboutToQuit` right away in Qt 6.10, and `WControllerApplicationPrivate::onAboutToQuit` then deletes every controller. Calling it from a query signal crashes when the stack unwinds, as `WControllerPlaylistPrivate::onLoaded` goes on to `delete data` after `setQueryDefault()`. Only failed requests reach this path, since success paths have nothing left to do.

clientVBML crashed this way (exit code 139) on failed queries. It now defers the exit to the event loop. Scripts should do the same with `Qt.callLater(sk.quit)`. `test/failure.sh` covers this using a local port, without leaving the machine.

### Testing notes

- qmake replaces the word `debug` in `DESTDIR` under `debug_and_release`, so a custom output folder can't have that word in its name.
- A VPN or a filtering network makes blocked sites look like backend failures. All baselines have to come from an unfiltered network. The BitTorrent search comes back empty when one blocks snowfl, which some do as peer-to-peer.
- Odysee can be blocked on the local network these tests run from, then only its CI results count. On 2026-12-21 it answered normally.
- On the CI's `stream` level, TikTok answers 403: its streams need the page's cookies, which Sky sends and curl doesn't, so it's `FAIL` in both baselines and the `play` level checks it.
- The first launch of a freshly built clientVBML is slower, 9.6 s against 4.5 s for the same query, and maybe security software scanning it. After a rebuild, the first run can time out on a few cases and is worth rerunning.
- Not explained yet: on Twitch live channels, clientVBML sometimes leaves the track out of its output while the sources come through, so `TRACK LIVE` can pass on the title of the hub playlist.
- Not explained yet: `sky` logs `ControllerCore::loadData: Failed to load .../bin/bin/skz/run/mport.sky` when running a script that starts with `import`. It looks like `import` gets misread, and playback still works.

## State of the backends

From `sh test/all.sh stream` and `sh test/all.sh play`, 2026-11-04, on backends close to public `master` 984d9f4, with 10 s of playback. The cases come from `clientVBML/test`, and most date from 2025, so a failure can also mean a stale URL. Failures are not diagnosed yet.

| Backend | Queries passing | Failing | Streams and playback |
| --- | --- | --- | --- |
| youtube | 15/15 | | Streams valid. 4K60 and 1080p60 play at 1.00x with no buffering |
| youtubemusic | 8/8 | | Metadata only, tracks play through `youtube` |
| tmdb | 10/10 | | Metadata only |
| twitch | 8/8 | | HLS valid. Plays at 1.00x with no buffering |
| peertube | 6/6 | | Streams valid. Blocked on some filtering networks |
| duckduckgo | 6/6 | | `SEARCH SITE` fails now and then, it may be rate limiting |
| dailymotion | 5/5 | | HLS valid. Plays at 1.01x with no buffering |
| twitter | 1/1 | | Stream valid, title and cover only |
| iptv | 1/1 | | |
| odysee | 3/3 | | Streams valid. Very recent uploads can have no source yet |
| soundcloud | 6/6 | | Streams valid |
| archive | 9/9 | | Streams valid, H.264 or MP3. A track and an album row play at 1.00x with no buffering |
| vimeo | 1/2 | `TRACK`, no sources | Cannot play |
| facebook | 3/3 | | Streams valid, up to 1080p on the videos tried |
| tiktok | 3/3 | | Plays at 1.02x with a Sky that sends its headers. See below |
| opensubtitles | 1/1 | | |

One kind of noise to know about when reading a run: during one stretch of a few minutes every query was slow enough to time out, including a local port. Right after that, 17 parallel runs of the same query were stable at about 5.3 s, so load does not explain it, and the cause is unknown. A surprising result is worth rerunning once.

### On GitHub's servers

First two CI runs, 2026-11-04: `clientVBML` builds in about 6 minutes and the tests take 44 s. A run of 2026-11-05 passes 77 of 86 cases, with Facebook, Odysee, Youtube Music and the Internet Archive all passing. The differences with the table above:

- **youtube:** all 7 `TRACK` cases have no sources in both runs, while feeds, search and related pass. YouTube refuses the player request from GitHub's servers: `sh test/ci.sh measure` from the Actions tab gets `LOGIN_REQUIRED`, "Sign in to confirm you're not a bot", while the watch page still works. So YouTube sources and playback can only be tested from a home connection.

  The watch page it serves there has no `videoDetails`, and `EXTRACT_TRACK` then returns wrong metadata: for `aqz-KE-bpKQ` the title is `"simpleText":"Big Buck Bunny...` and the author is `@randmstrnger176`, which looks like a commenter rather than the channel. The feed is empty, and there is no cover, duration or date. Local runs are clean, so this should only affect networks YouTube flags. Since 1.0.131, `EXTRACT_TRACK` returns no metadata when `channelId` is missing from `videoDetails`.
- **twitch:** `TRACK LIVE` crashed clientVBML once with exit code 139, and passes locally. The cause is not known, and all 8 cases passed on 2026-11-05. That run's `TRACK LIVE` output had no track block, the same gap as locally.
- **2026-11-20:** duckduckgo `SEARCH SITE`, youtube `RELATED` and `SEARCH CHANNELS`, and tiktok `FEED HASHTAGS` failed with no entries, and all passed locally. Only `SEARCH SITE` failed again in the next two runs, even 15 s away from the other DuckDuckGo searches, and it passes locally with the same clientVBML build. DuckDuckGo seems to treat `site:` searches from GitHub's servers differently, so it's `FAIL` in `baseline-ci.tsv`. `SEARCH CHANNELS` was the search layout described under YouTube. `RELATED` failed again on 2026-11-21 and passed 20 of 20 locally.
- **2026-12-06:** two cases failed on the CI and locally. tiktok `FEED HASHTAGS`: `@ciaoambino` is gone, its page has `statusCode` 10221 and no `secUid`, so the test uses `@espn` now, 14 of its 15 videos have hashtags. opensubtitles `SEARCH SUBTITLES`: see OpenSubtitles under Other sites.

## YouTube

### Clients

Client landscape on 2026-11-04, from yt-dlp, NewPipeExtractor and YoutubeExplode.

| Client | Version | JS needed | PO token for streams | Notes |
| --- | --- | --- | --- | --- |
| VISIONOS | 1.04 (NewPipe), 1.02 (others) | no | no | The only no JS, no token client. All three projects rely on it. No made-for-kids videos |
| ANDROID | 21.26.364 | no | yes, except itag 18 | Kids fallback in YoutubeExplode, with one muxed itag 18 |
| IOS | 21.26.4 | no | yes | |
| IOS_PRODUCER | 0.147.945 | no | no | H.264 and AAC only. Kids fallback in yt-dlp since 2026-11-20 |
| ANDROID_VR | 1.65.10 | no | yes | Returning 403 on all formats since 2026-08-17 |
| TVHTML5 (samsung) | 5.20260707 | yes | no | Default in yt-dlp since 2026-10-10 |

VISIONOS is a single point of failure. `android_vr` went from working to 403 in a day. `pull.sh` reports upstream changes to client definitions so that we notice early. The backend asks VISIONOS, and IOS_PRODUCER when VISIONOS answers `UNPLAYABLE`, like made-for-kids videos, and in safe mode, which Sky uses to cast to a Chromecast from VLC builds. Since 1.0.141 safe mode gets separate H.264 video and AAC audio: YouTube rarely lists a muxed format now. Live sources still come from ANDROID, see Live. The stream checks behind this, 2026-12-14, are in `doc/observation.md`.

VISIONOS responses have direct `url` fields with no `signatureCipher` and no `n`, so no JS is needed for ordinary public videos. They have no muxed formats (`formats` was empty in the 17 playable recordings in NewPipeExtractor, and in our 2 samples) and no `microformat`, so no upload date.

### First play cost

From one run of `sh test/measure-youtube.sh`, on `aqz-KE-bpKQ`, 2026-11-04, compressed size.

A track costs 3 requests on first play: `sw.js_data` for `visitorData` (the watch page until 1.0.130), a WEB player request for the metadata (the watch page until 1.0.132), and the VISIONOS player request. In `sh test/youtube.sh` that took tracks from about 2.1 to 2.8 s, to 1.2 to 1.9 s with `sw.js_data`, and to about 0.6 s with the metadata request, in one run each. Builds with `SK_NO_TORRENT`, which are clientVBML and the iOS apps, used to send the metadata request twice because of a bug in `WPlaylistPrivate::applyTrack`, so every backend's track took one more request.

| Step | Before | Now |
| --- | --- | --- |
| `visitorData` | watch page, 319 KB, 0.69 s | `sw.js_data`, 1.5 KB, 0.13 s |
| VISIONOS player POST | 13.4 KB, 0.17 s | Same. `$fields=playabilityStatus,streamingData,videoDetails` would make it 6.9 KB |
| Track metadata | watch page, 319 KB, plus a 1 s spacing delay | WEB player with `$fields`, 571 bytes, 0.18 s |

- **`visitorData` is required:** VISIONOS returns `LOGIN_REQUIRED` without it.
- **Fallback:** if the value from `sw.js_data` doesn't work, the player answers `LOGIN_REQUIRED` and the backend gets a new one from the watch page. Tested by pointing it at another URL: it costs 2 more requests, and metadata and sources stay correct.
- **Safe mode:** clientVBML can't reach it, so that path is only tested through the made-for-kids fallback, which asks the same client.
- **Not needed for VISIONOS:** `signatureTimestamp` and `html5Preference`, the script sends neither.
- **In `sw.js_data`:** the value is at `[0][2][0][0][13]`, after stripping the `)]}'` prefix.
- **Client version:** both 1.02, in `youtube.vbml`, and 1.04, in the script, work with the Safari user agent.
- **Track spacing:** `QUERY_TRACK` sets `delay`, which spaces the queries to one host within one process, against the 429 `Too Many Requests`. It went from 1 s to 200 ms in 1.0.135, so a playlist loads its tracks faster. The 429 rate at 200 ms is not measured.
- **Check `videoDetails.videoId`:** yt-dlp and NewPipeExtractor both report YouTube substituting another video when rate limiting an IP.

### Throttling

From one run of `sh test/measure-youtube.sh`, on `aqz-KE-bpKQ`, 2026-11-04. The 10 MB range rates are probably limited by the local connection. `sh test/youtube.sh throttle` checks the streams a backend actually returns.

| Stream | Needs | Open-ended GET, 15 s | 10 MB range |
| --- | --- | --- | --- |
| itag 299 (avc1, 1080p60) | 405 kB/s | 789 kB/s | 10343 kB/s |
| itag 140 (mp4a) | 16 kB/s | 31 kB/s | 10391 kB/s |

Open-ended requests are paced at about 2x playback rate, and 10 MB ranges are not. `WFfmpegPlayer.cpp` already requests 10 MB at a time for this reason. Whether the VLC path chunks too is not verified.

### Visitor experiment

Some visitors get stream URLs with `52227522` in their `fexp` parameter, an experiment that can limit each source to about its first minute: googlevideo then answers 403 to any range past it. The experiment comes with the `visitorData`, so since 1.0.143 a player answer holding `52227522` makes the backend ask `sw.js_data` for a new visitor, with id 6, and the player again. That second answer has id -1 and is kept whatever it holds, and a visitor still in the experiment is replaced at the next source. This only lowers the odds of a 403: the lasting fix is SABR support, which YouTube pushes on these visitors (a FIXME in `youtube.vbml`). The measures are in `doc/observation.md`.

### Format selection

`youtube.vbml` returns AV1 at every quality for regular videos, even where AVC exists at 720p and 1080p, because the last mp4 entry for a quality wins and AV1 comes after AVC. `sh test/youtube.sh stream` shows the codec. Live streams are H.264.

This does not hurt on the test machine: `sh test/youtube.sh play` gives 1.00x with no buffering at 4K60 and 1080p60. Machines without AV1 hardware decoding are not tested.

### Metadata from the player request

The WEB client answers `UNPLAYABLE`, and still returns the title, author, channel, duration, date, live flag and thumbnails, in about 1.2 KB. Three things to know:

- The thumbnails depend on the user agent: a Chrome one gets `.webp`, the Safari one gets `.jpg`.
- The largest thumbnail can have a `?sqp=` parameter that gives a smaller image, so the backend removes it. 6 of 7 test covers stay byte-identical, the 7th is 68.5 KB against 69.7 KB. Since 1.0.138 a localized thumbnail keeps it: `vi_lc/<id>/maxresdefault_en-US.jpg` answers 404 without its `?sqp=` (2026-12-02, `1vXLh1HwrYA` and `RKZCLwix8Wg`), which left a loaded track with no cover.
- A live video now gets `type: live`. It got `track` from the watch page, because the check for `hlsManifestUrl` no longer matched there.

On a network YouTube flags the request is refused, and there is no metadata, which is also what the watch page gives since 1.0.131.

### Playlists and Topic channels

Most playlist pages moved from `playlistVideoRenderer` to `lockupViewModel`, 9 of the 10 tried, and those came back with a title and no tracks until 1.0.133. Both layouts are in use, so the backend reads both. A new row runs from `"lockupViewModel":{` to `"contentType"`, with `contentId` and the title inside. A page gives its first 100 rows, and there is no paging for now: a playlist of 358 videos stops at 100. A Topic channel, like `Coldplay - Topic`, has no `Videos` tab: `/videos` serves its home with albums, so an empty feed goes on to its uploads playlist, `UU` instead of `UC` in the channel id, which takes a second request.

By 2026-11-20 that playlist was gone, "La playlist n'existe pas", for all 11 Topic channels tried without a `Videos` tab, and so were `UULF`, `UUMO` and `UUSH`. Their feed has a title, a cover and no tracks. Most of their album tracks now belong to the official artist channel, and their page only lists albums, which a feed of tracks can't show. yt-dlp tries the same playlist and gives an empty one too, so we keep that behavior. The Topic channels that still had a `Videos` tab were small ones, and `Adele - Topic`, which `FEED TOPIC` used, was closed for copyright claims by 2026-12-03, so the test is gone.

Searches are moving the same way. On 2026-11-21, about 1 search in 15 to 20 listed its videos or channels as `lockupViewModel` rows, `LOCKUP_CONTENT_TYPE_VIDEO` or `LOCKUP_CONTENT_TYPE_CHANNEL`, and came back empty until 1.0.134, locally and on the CI. curl never got that layout, the engine did. A row holds an earlier `"contentType"` in its metadata, so a search row ends at `"contentType":"LOCKUP`.

### Live

Live sources come from a second request with the ANDROID client. `sh test/measure-youtube-live.sh` shows why: the VISIONOS manifest is `demuxed/1`, with video only and separate audio tracks, and the ANDROID one has both together. Skipping that request would save about 0.15 s, for parsing and syncing separate audio, so the backend keeps it. A live video plays 60 s at 1.00x with no buffering.

### Captions

The backend lists the `captionTracks` of the player answer, with their `baseUrl` as is. In yt-dlp a track needs a PO token when its `baseUrl` has `exp=xpe` or `exp=xpv`, an experiment YouTube is rolling out, or always for Premium accounts. The `pot`, `potc=1` and `c` parameters carry it, and `tlang` gives a translated track. Whether our tracks still load is not tested.

### Account

Since 1.0.136 the account uses the YouTube TV sign-in, the OAuth device flow: `login` gets a code that the user enters on the link page, `poll` waits at the given interval, plus 5 s on `slow_down`, then `name` reads the account name once. `refresh` keeps the same refresh token, and `logout` revokes it with the token in the body, so it stays out of the logs. History and Subscriptions are feeds and Recommendations a playlist, all `view` queries to `browse`, which only answers them for the TVHTML5 client with the bearer token. They read the `tileRenderer` videos and shorts, skip channels and duplicates, and load 5 pages. Subscriptions skips its `Most relevant` shelf. A video watched in part gets `#t=` to resume. None of this is in the tests, they have no account.

### Known issues in youtube.vbml

- The comment above the `UNPLAYABLE` fallback mentions `ANDROID_VR`, and the code uses ANDROID.

## Other sites

- **Dailymotion:** 2 source requests. `"380"` is not a known quality key, so it becomes the default quality. No `expiry`.
- **Vimeo:** sources are blocked from VBML for now, metadata and feeds work. With `sh test/measure-vimeo.sh`, 2026-11-04: the API `download` field was empty on all 5 public videos tried that exist, and `play`, `files` and `config_url` are empty for the viewer token. `player.vimeo.com` answers 403 from Cloudflare to curl and to the engine, and the video page has no `config_url`. yt-dlp gets through with TLS impersonation, which scripts can't do, or with saved login tokens: its app client can't fetch new ones. It required a login in 2025 and removed its `ios` and `macos` clients in 2026, so this keeps getting tighter.
- **Internet Archive:** a public API, with no login. `metadata/<item>` lists the files, and can reach 300 KB on an item of 695 files, so search rows have no `state default`: they hold their title and author, and a list shows no duration. Since 1.0.4 sources are `download/<item>/<file>`, which redirects to a server that works: the `d1` server of the answer can be down, and its first `dir` can belong to an alternate location. On the searches tried, 7 of 8 film items hold one video, and 7 or 8 of 8 music and radio items hold several files, up to 1647. So `Tracks` searches `movies`, and `Albums` searches `audio` and opens `download/<item>` as a playlist in one request. An album row points at its MP3 there, with no backend and no request of its own beyond the engine's text probe. FFmpeg follows the redirect. A video item with several videos only plays its first one, and so does an audio item opened through `details/<item>`. An item can hold nothing we can play, like a single RAR file, so both searches ask for the formats we use. On the 5 searches tried, that removed only items with no such file. Original MPEG-2 files stay out, their heights aren't sizes Sky knows. `services/img/<item>` is 180 pixels wide, and an audio waveform when an item has no artwork, which we keep over no cover at all. No larger image exists for films, whose thumbnails are 160x110, but an album uses its `JPEG` file when it has one, 331x325 and 563x537 on two albums. Some items answer 403. A track's feed is a creator search, `search?query=creator:"<name>"`, on the name before the first comma. In a feed, an album row still plays its first file. A generic name like `Various` gives unrelated items. See `sh test/measure-archive.sh`.
- **Odysee:** a video has HLS, its file, or neither for now. Recent uploads answer 404 `transcoding is in progress` for HLS and 401 for the file. A referer doesn't clear that: the file then answers 429 `Try again later`, which still held after 45 s on one video. A file in the CDN's cache plays without one, so a video can work after being refused. The file can be refused when HLS works, so since 1.0.10 it's only a fallback, at `v6/streams/<id>/<hash6>.mp4`, the URL of the API's `get`. The old `api/v3/streams/free` URL was refused where that one works. A video can also answer 200 with an empty HLS playlist and 401 for its file, so it has no source: the hubs of vox did on 2026-12-21 (`netflix:453`, `disney:f2`, `apple:e6b`, `max:78f`), when the HLS of the two CI videos worked from the same PC. See `sh test/measure-odysee.sh`.
- **TMDB:** since 2026-12, `www.themoviedb.org` answers 403 with a `Just a moment...` challenge page to any user agent starting with `Mozilla`, Sky's default included, and serves the page to others (`curl`, `Lavf`, `VBML`). `api.themoviedb.org` isn't challenged. Since 1.0.38 every page request sends `"User-Agent" "VBML"`. The `header true` it used before was a no-op: the engine only applies `key: value` lines or quoted pairs. The challenge comes and goes: on 2026-12-02 `sh test/tmdb.sh` passed TRACK MOVIE on the 1.0.36 copy, and the same page answered 403 to clientVBML a minute later, so a green TRACK run proves little here. COVER failed, its search page was challenged.
- **Twitch:** 2 source requests, GQL playback token then usher m3u8. No `expiry`. Video metadata comes from GQL since 1.0.31: `sh test/measure-twitch.sh` gets 437 bytes and 0 of 10 failures where the page was 80 KB and came back empty 1 time in 10, which made the backend retry up to 10 times. Channels use GQL too since 1.0.33: their page lists clips as `VideoObject`, so the backend took any channel with clips as live, with the clip description in the title and a broken feed. Related sent persisted queries, a hash of a query Twitch stores, and on 2026-12-04 `BrowsePage_Popular` answered `PersistedQueryNotFound`, so it listed only the hub. `RELATED` still passed, because the hub counts as an entry. Since 1.0.35 it sends the query text like the other requests. Search lists 3 channels with a matching name from `searchUsers`, live or not, then up to 37 live ones from `searchStreams`, since 1.0.37. `searchFor`, the search of the Twitch site, needs an integrity token. No open query searches the videos by title, so `videos` lists the latest ones of 3 matching channels and 3 matching categories.

- **SoundCloud:** the user `uri` now holds `soundcloud%3Ausers%3A<id>`, and the API answers an error for that form. The backend removes the prefix since 1.0.12.
- **Facebook:** `dash_mpd_debug.mpd` answers HTTP 500 and `video.php` and the mobile site go to a login, see `sh test/measure-facebook.sh`. Sources come from the page websites embed, `video/embed?video_id=`. Without a login its `dash_manifest` is null, so since 1.0.13 they are its MP4 files in one piece: `hd_src` at 720p, on about half the videos, and `sd_src` at 360p. See doc/observation.md. A video that is gone gets a generic page with no `og:image`, and since 1.0.12 no metadata. Some videos have an empty related list, and 1 of the 9 tried exists but has no sources on the embed page.
- **Last.fm:** removed in index 1.0.299. Every page answered a 3 KB challenge page, and its API needs a key. Youtube Music replaces it, for music search and audio covers.
- **Youtube Music:** InnerTube `search` and `browse` on `music.youtube.com` with `WEB_REMIX`, no key needed. The `params` of a search pick songs, albums or artists. Tracks point at `www.youtube.com/watch?v=`, so playback, metadata and related stay with `youtube`. An album takes 1 request, and its tracks have no thumbnail of their own, so they get the album cover. An artist takes 2, because its page only lists the top songs, with a `VL` playlist for the rest when there is one. Thumbnails hold their size, so `w60-h60` can become `w544-h544`. Links to `music.youtube.com/watch` are not handled. From `sh test/youtubemusic.sh`, 2026-11-04: 0.6 to 1.2 s per query.
- **IPTV:** iptv-org moved the logos out of `channels.json` to `logos.json`, 846 KB, so a search takes a third request since 1.0.10. About 1.4% of the logos are SVG, which may not display. A search matches channel ids, so `cnn` also finds `RCNNovelas`.
- **MonkeyPlus:** the history our apps push to a Supabase project, for a signed-in account. `view` lists the tracks of `all`, `motionbox` or `motionmonkey`, and `remove` posts a json list of keys, for one app or all. Both are `type account` queries, fetched with the headers of the account, so there is no test.
- **OpenSubtitles:** by 2026-12-06 the search on `www.opensubtitles.org` redirects to an Anubis challenge, `.within.website/?redir=`, so it has no entries. Unlike TMDB it challenges any user agent, `VBML` and `curl` included, and passing it takes a SHA-256 proof of work. VBML has no SHA-256 instruction, but `JS_CALL` runs a script in `QJSEngine` for up to 5 s, so it could run one in JavaScript. Bazarr dropped its `.org` provider for the `.com` API, declining a scraper because of an agreement with the operator. The XML-RPC API that VLSub uses, `api.opensubtitles.org/xml-rpc`, still searches with an anonymous `LogIn` as `VBML v1`, but its zips hold a 102-byte placeholder, "Become OpenSubtitles.org VIP member to get subtitles", so a port to it was reverted on 2026-12-07. VLC users have reported that placeholder since January 2024, while VideoLAN says VLC is exempted. What's left, from the docs and untested: the `opensubtitles.com` REST API takes a key, with limits per IP, 5 requests a second and 5 downloads a day without a login, and its staff ask apps that ship a key to contact them first. SubDL has a JSON search with a key that gives zips like ours, but counts per account, 50 downloads a day for all users on the free plan. No source found on 2026-12-07 is free without a quota: SubSource has an API with a key, 7,200 requests a day per account on the free plan, and Wyzie Subs, which gathers 15 sources, 1,000 a day. Podnapisi closed in March 2026, its domain doesn't resolve. YIFY Subtitles has no stated quota, but only films and pages by IMDb id, its search found nothing. yt-dlp, NewPipeExtractor and YoutubeExplode only read the subtitles a site provides. Generating them on the device with whisper.cpp has no quota, but writes the spoken language and only translates to English, and it would live in Sky.

  On 2026-12-07, the French search for `Modern Times` returned HTTP 401 at the Anubis challenge. The same search on the `.com` REST API returned HTTP 403 without an application key.

  `test/anubis-webview` passes it with a browser, 2026-12-07: a hidden `QWebEnginePage` with its own user agent loads the search, clears Anubis and a Cloudflare check (`techaro.lol-anubis-auth` and `cf_clearance` cookies) in about 7 s, then a plain `QNetworkAccessManager` with those cookies and that user agent gets the search, the subtitle page and the zip from `dl.opensubtitles.org/en/download/sub/<id>`, with real subtitles and no VIP placeholder. WebEngine and the WebView2 backend of Qt WebView only come with MSVC Qt on Windows, the MinGW Qt has no WebView backend, Android has a native one. Sky builds that backend for MinGW, in `Sky/src/3rdparty/qtwebview2`.

  Since 1.0.12 the search and the subtitle pages are `type web` queries on `www.opensubtitles.org`, fetched by Sky's `WLoaderWeb` (see `Sky/doc/plan/loader-web.md`). The zip stays a default query on `dl.opensubtitles.org`, which serves it without a challenge. The `dl.` pages redirect to `www.`, so the sources moved there, and `QUERY_ITEM`, `validate` and the index row only accept `opensubtitles.org`, so an old `dl.` source no longer matches. From `Sky-runtime/test/sky-subtitle.sky "Modern Times" label=french`, 2026-12-08, one run on a cold profile: 15 results in 3.8 s, challenges included, then the subtitle page and the zip in 0.9 s, with real French subtitles. clientVBML registers `WLoaderWeb` too, so `test/opensubtitles.sh` passes, locally in 3.2 to 4 s and on the CI on 2026-12-10, whose runner has WebView2. The Azure build that the CI downloads ships WebView and its `webview` folder.
- **TikTok:** see below.

### TikTok

Since 1.0.10 the backend uses the web page, which requires Sky with the two changes below. All of this comes from `sh test/measure-tiktok.sh` and `sh test/tiktok.sh play`.

| Route | Result |
|---|---|
| App API (`api16`), the old route | HTTP 429 on 3 of 5 tries. It can also answer a generic feed of 300 to 600 KB without the requested video |
| Web page | Metadata and `playAddr` in 86 KB compressed, 406 KB of text, with the plain engine user agent |
| `oembed` | 543 bytes, title and author, no stream |
| `player/v1`, `embed/v2` | No `playAddr` |

A stream from the web page depends on how it's requested:

| Request | Result |
|---|---|
| Alone, or with a `Referer` | HTTP 403 |
| ffprobe with `-cookies` | HTTP 403 |
| curl with the page's cookies | HTTP 206 |
| ffprobe with `-headers` holding `Cookie` and `Referer` | Opens, `h264 aac` |

What it takes in Sky:

1. A query with `cookies` gets the cookies of its response, and `EXTRACT_SOURCE` reads them as `cookie`. Only sources have it.
2. `WFfmpegPlayer` sends the `header=<name>: <value>` entries of `options` as FFmpeg's `headers`. Anything else in `options` is still for VLC.

A channel takes 2 requests: its page gives the name, the avatar and `secUid`, then `api/creator/item_list` gives 15 videos, with no cookies or signature. It refuses a higher `count`, and the next page would be `cursor` at the `createTime` of the last video, in milliseconds. A feed stays at 15 for now. The keys of a row are sorted, so its author and hashtags come first with their own `id` and `desc`: the ones of the video come after `createTime`.

An older Sky gets no cookies and doesn't send the headers, so its stream answers 403. So does the VLC engine for now, which has not been checked with these options.

A track plays at 1.02x with no buffering, seek works, and metadata and sources take 1.2 s and 2 requests. Open questions: how long the cookies last, so `expiry` is half an hour for now, and whether some networks get a challenge page instead. yt-dlp has code to solve one and we got none, on 9 requests from one network. We don't solve them, such a play gets no source.

### Twitch live ads

Twitch stitches ads into the live playlist, and they depend on the `playerType` of the token request. Measured 2026-11-04 with `sh test/measure-twitch-ads.sh`: `site` had ad markers on 5 of 6 channels, with 3 segments in the playlist. `embed`, `popout` and `frontpage` had none on all 6, with 15 segments and the same qualities.

The backend uses `embed` since 1.0.32. `sh test/twitch-live.sh` got 0 markers on 9 live channels, and 5 of them played 15 s at 1.00x with no buffering, and `esl_sc2` played 60 s. This is a snapshot near the start of a stream, ad breaks later in a stream are not tested, and Twitch can change this at any time.

## Engine proposals

Suggestions only.

- Persist `global` across process starts, to remove the first play `visitorData` request.
- Allow parallel requests in source flows, to race clients.
- Expose response status and headers to scripts.
- Expose download speed on the player, for playback tests.
