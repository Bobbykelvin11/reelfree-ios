# ReelFree

A free movie & TV app for iPhone with a Netflix/MovieBox feel — built **only on legal sources**.

| Source | What you get | How |
|---|---|---|
| **Internet Archive** | Thousands of public-domain and Creative Commons films, classic TV, cartoons, silent films | `advancedsearch` + `metadata` APIs; MP4 (h.264) streams in AVPlayer; offline download over a background `URLSession`. Only items the Archive marks **public domain** (plus a short hand-verified list of open movies: Big Buck Bunny, Sintel, Elephants Dream, Sita Sings the Blues) are listed; generic CC tags and post-1995 "public domain" claims are ignored because they are often put on ripped films. |
| **NASA** | Public-domain space video (Apollo, documentaries) | `images-api.nasa.gov` (no key) |
| **Free ad-supported services** | Tubi, Pluto TV, Plex, The Roku Channel, YouTube Free Movies, JustWatch, Kanopy / Hoopla (library card) | Search links / deep links that open the service's own app or site |
| **Your Jellyfin server** | Your own media | Jellyfin REST API (optional) |

Posters and summaries come from Wikipedia (no key) or TMDB (optional free key in Settings).

No piracy sources, scrapers, torrent/debrid or "embed" providers — a unit test guards the link list.

## Features
Dark UI, home rows (Trending classics, Horror, Sci-Fi, Comedy, Westerns, Cartoons, TV, Noir, …), search, detail pages with episodes, resume playback, Continue watching, My List, custom player (Picture in Picture, AirPlay, captions from the Archive's .srt/.vtt, speed, quality, lock-screen controls), background downloads, Save to Files / Photos.

## Build
Unsigned IPA from GitHub Actions (`macos-15`, XcodeGen + `xcodebuild`, `CODE_SIGNING_ALLOWED=NO`). Sideload with Sideloadly or AltStore.

Tests: `swift test` (parsers, subtitles, stream picking). Live smoke test: `swift run reelfree-probe`.

## Limits
Mainstream new releases are not available legally for free, except through the ad-supported services above. Old-film quality varies; the Archive's auto-captions are machine generated.

MIT licensed.
