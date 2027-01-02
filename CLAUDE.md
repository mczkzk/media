# CLAUDE.md

Rewrite of `~/github/media-viewer` (Tauri, "Media Viewer") as a native Swift app called "Media", for the owner's own use.
Guiding rule: effort does not count. If Swift makes something even a little better, use Swift.

## Iron rule

**The original photos and videos are read-only.** Never edit, move, rename or delete them.
All app data goes below Application Support and nowhere else. That is why nothing is kept in UserDefaults.

## Commands

```sh
swift test
./build-app.sh                                 # .build/Media Dev.app
".build/Media Dev.app/Contents/MacOS/Media"    # start it from the terminal, see "External disk"
compare/folders.sh                             # files that come, go and change, on made-up photos with data of their own
compare/look.sh <folder>                       # checks places, draws screens (private photos: never into the repository)
compare/run.sh 2                               # speed against Media Viewer
MEASURE=scroll (or turns)                      # only half of the app's own measurement, for a quick check
LARGE=1 MEASURE=scroll                         # the same with the photos at their largest
ONLY=years compare/look.sh <folder>            # only the years at the right edge
compare/lantern.sh                             # whether the lantern keeps up; with a folder, pictures of it
INFO=1 MEASURE=turns                           # the same with the information panel open
```

Never build while `compare/run.sh` runs: it would swap the app being measured.

## Decisions

- **Repository**: `mczkzk/media`, public since 2027-01-01, under MIT. So no real folder or file names, and no numbers about the owner's library, here or in pull requests. media-viewer is archived on GitHub
- **Name**: "Media", to sit naturally beside macOS's Photos
- **Design**: close to Apple Photos (owner's request, 2027-01-01). Sidebar, title with the period below it, round glass buttons, photos edge to edge without captions, an open photo in place of the grid. Do not add Photos buttons that have nothing behind them, or that would change files (favorite, rotate, delete)
- **UI**: SwiftUI. Only the grid is AppKit (`NSCollectionView`), which copes with thousands of photos
- **HEIC**: decoded directly with ImageIO, never converted to JPEG. First at the size of the view, in full size once magnified
- **Reading ahead**: two photos in the direction of travel and one behind (`ViewerBox.show`). In the grid, one to four screens depending on speed (`GridController.scrolled`)
- **Search** (`SearchIndex`, `Japanese`): kanji are read with `CFStringTokenizer`, which Media Viewer could not do. The readings take about 1.5 s to work out and are kept in `readings.json`; building the index from them takes 0.1 to 0.2 s, in the background. Readings match only from the start of a word, as きょうと is also inside とうきょうと (東京都)
- **Data taken over**: tags (`cache/tags.json`), covers (`covers.json`), chosen folder (`settings.json`). Copied once at the first start, along with the index. Its thumbnails are cut to squares and not used
- **Data layout**: `settings.json` and `covers.json` at the top, and `libraries/<MD5 of the media folder's path>/` with `index.json`, `tags.json`, `places.json`, `faces.json`, `readings.json` and `previews/`. `thumbnails/` holds the squares from before version 2, unused, and goes with the cache. Apart for each media folder, because two folders can hold different photos under the same relative path
- **New files**: looked for at the start, on coming to the front, when a disk is mounted and with Cmd+R. Only new and changed files are opened (by size and date). Listing thousands takes 0.07 s, reading them all 3 to 4 s
- **Tags** (`Knowledge`, `Recognizer`): `tags.json` keeps Media Viewer's format. New and changed photos are looked at after each scan, newest first, about 0.5 s each. Results are saved every 40, so quitting loses little. "写真の中身を調べ直す…" goes through all of them, about an hour, and the old tags serve meanwhile
- **Place names** (`PlaceNames`, `places.json`): asked of Apple in Japanese and English, so Media Viewer's `geo_dict.rs` is not needed. One question for all photos within about 100 m. Apple allows about 50 questions a minute, which is about 25 places, so a large library takes a good while, once. Media Viewer dropped a place for good when it was told to wait, and never read the place of a video
- **Folders** (`Folder`, `FolderCards`): a folder shows all photos below it, with its subfolders as a row of cards above them, as few folders have any. Cards and grid share one `Thumbnails`. Order and size are one setting for both (owner's choice, 2027-01-01). Slow scrolling is for looking at photos, so the cards have none
- **Rows** (`Row.fill`, `GridLayout`): photos whole, in rows of about the same height that fill the width, as in Google Photos (owner's choice, 2027-01-01). Squares cut off a quarter of a 4:3 photo, and Photos' own way leaves much empty space. Folder cards stay square, as their names stand in line then. Shapes beyond 1:2 and 3:1 are cut. The shape is in the index (`ratio`), as the places are needed before any photo is read
- **Thumbnails**: the whole photo, 300 px on its shorter side. All that are missing are made after a scan, in the background
- **Finer pictures** (`Thumbnails.fine`): a place whose shorter side is over 300 px gets a 600 or 900 px picture read from the photo itself, once it has been in sight for 150 ms. Only in memory: on disk they would take several times the room
- **Headings for months** (`Timeline.months`): in the library, in one year, and in a folder that holds two months or more (owner's wish, 2027-01-02). Not among videos or search results, where a month holds so few that the rows would be mostly empty. Photos whose date does not fit their year stand together as 月不明, at the newest end of the year. December before and January after do fit, as a journey over New Year is kept in one folder, and a year of nothing else has no such headings. A folder has no heading for its year, as the title says the same
- **Years at the right edge** (`Scrubber`, `Timeline`): as in Google Photos (owner's choice, 2027-01-02), over the photos and only while the pointer is there. A column that was always there looked clumsy to the owner. The years in the sidebar narrow the list down and cannot take its place, as the years before and after are gone then. Years stand where their photos are, so short ones have no room for a name and are found by the label at the pointer. Among the cards the places are counted in rows, as cards not drawn yet have none. AppKit, as SwiftUI would keep the wheel from the photos below
- **Staying in place** (`FolderCards`): when the size changes, the folder in the middle stays. `scrollPosition(id:)` stayed empty here, so the folders in sight are noted instead
- **Covers**: `covers.json` keeps Media Viewer's format. They are chosen by hand, so a file that cannot be read is an error and never written over. A chosen photo that is gone gives way to the newest one
- **Information panel** (`InfoPanel`): inside the open photo and not an `inspector`, which would change the width of the grid below each time. It follows the photo 150 ms later, as making the map held up each turn by about 20 ms
- **Slow scrolling** (`GridController.moveOn`): moves by the same whole number of pixels at every frame, so the real speed differs a little with the screen (50 and not 60 points a second at 50 Hz). Uneven steps would tremble
- **Lantern** (`Lantern`, 走馬灯, owner's wish, 2027-01-03): covers the screen with photos that float and dissolve into sparks. What the owner found while trying it, which should not be undone:
  - No photo in the middle. With one in front, a single dull one broke the spell. So five to eight of one occasion float at once, by the shape of the screen, and only a click brings one near
  - Linking photos by things alone brought meals and hotel rooms. People count most (`Walk.heart`), several together more than one alone, and a larger face is no better, or selfies would win. No more views than people
  - Blurred photos on the wall are not noticed. Whatever should be seen has to be sharp
  - A journey shows several of its days, within two weeks, as a folder can gather months
- **Choosing days** (`Walk`): first a link (thing, place, season), weighted by rarity, and then a photo that has it, by lottery. Were all photos drawn at once, the thousands with little in common would win
- **Placing them** (`Scatter`): all of a day at once, the most even of 60 tries. Placed one by one they left a hole in the middle
- **Drawing it** (`LanternRenderer`, `LanternShaders`): Metal, compiled at the start from a string, as `swift build` does not compile Metal files
- **Faces** (`faces.json`): sizes only, no recognition of who it is. Found on the thumbnails, as good as on the photos here and five times as fast, about 20 s for the whole library, once
- **Clearing the cache** deletes only the thumbnails and reads all files again. Tags, place names and covers stay, as they take long or were chosen by hand. It refuses when the disk is not there
- **Index version**: raise `Index.current` in `DataFolder.swift` when the scanner learns to read more from a file. Everything is then read once more, in 3 to 4 s
- **A folder that cannot be read stops the whole scan**, and the old index stays. Otherwise a disconnected disk or a refused permission would look like deleted photos
- **Icon**: two mountains and the sun (owner's choice, 2027-01-01, `Resources/icon.svg`). The ground, nearly white and gray with a pale yellow corner at the top right, is the same in all of the owner's apps, so keep it (the `icon` skill makes it). The large mountain is green, as red stood too close to Page Reader and Shadow Asset. Media Dev has no icon, to be told apart

Settled while making the prototype. The owner may still change them:

- **Build**: Swift Package and `build-app.sh`, as in `~/github/page-reader`. xcodegen is not installed
- **Oldest macOS**: 26, needed by `MKReverseGeocodingRequest`
- **Bundle ID**: `io.github.mczkzk.media.dev` for development, `io.github.mczkzk.media` for daily use. The data folder has the same name. Media Viewer's is `com.mediaviewer.app`
- **ffmpeg**: not needed for AVI. AVFoundation decoded every frame of all AVI files in the library (Motion JPEG). No MKV file is in the library, so MKV is untested

## Steps

1. Done: prototype of the grid and the open photo
2. Done: compared with Media Viewer, and better (below). Had it not been, the work was to stop and the owner to be asked
3. The rest of `SPEC.md`. Done: choosing the folder, scanning, search, tags, folder cards with subfolders, covers, information panel, sort order, clearing the cache. Also the icon and `install.sh`. **Next**: the owner uses it for a while
4. Replace Media Viewer when everything is there. Until then never delete `/Applications/Media Viewer.app`

## External disk

The library is on an external SSD, and macOS asks for permission per app, telling apps apart by their signature. `build-app.sh` signs without a certificate, so every build counts as a new app and is asked about again when opened from the Finder. Started from the terminal, the terminal's permission counts and nothing is asked.
The version for daily use (`./install.sh`, `/Applications/Media.app`) is signed with the Apple Development certificate. The owner runs it, as it asks for the keychain password.

## Traps

- The dates of Media Viewer's index are the camera's clock stored as if UTC. Scanned photos only have the date their file was made, so a date is shown only when it fits the folder's year (`Timeline.month`)
- `NSCollectionViewPrefetching` asks too late when scrolling fast: 3% to 51% of the photos were still gray. That is why the grid reads ahead itself
- The layout is not asked again when only the width changes, so it is invalidated by hand (`GridController.widened`)
- Pictures from `compare/look.sh` leave glass, the sidebar and video black. That is the way they are drawn, not a fault of the app

- Vision needs some of Swift's own threads. Sixteen requests at once in a task group took them all and waited forever, so faces are looked for from a dispatch queue, four at a time
- A `Menu` in the toolbar keeps its first check mark when the choice changes, so it gets an `.id` of the choice
- The button for slow scrolling is a double chevron, the usual sign for scrolling down. A play mark looked like a slide show of memories to the owner, a single arrow like a download. No menu arrow stands beside a symbol that has arrows itself, so the speeds are only in the View menu
- `NSCollectionView.indexPathsForVisibleItems` also holds items above the visible area. Use `GridController.topPath` for the first one in sight
- Against Media Viewer's index, some dates differ. Its dates there are when the file was made, although the files do hold the time they were taken. The bundled ffprobe was found without permission to run, which may be why for the videos
- ImageIO leaves out Exif dates with milliseconds (Microsoft Pix), so `Scanner.rawTime` reads those as text

## Measurements (2027-01-01)

Apple M4, 24 GB, macOS 27.3, Xcode 27.3, Swift 6.4.4. Screen at 50 Hz, window 1600 x 1000.
Library: several thousand files, mostly JPEG and HEIC with some videos, on an external SSD.

`compare/run.sh 2`, before the Photos design. Ranges are over both rounds and both places in the library:

| | Media | Media Viewer |
|---|---|---|
| Next photo, HEIC never opened before (median) | 10 to 11 ms | 209 to 250 ms |
| Next photo, HEIC already converted (median) | same | 78 to 119 ms |
| Next photo, JPEG (median) | 27 to 29 ms | 42 to 146 ms |
| First photo opened, HEIC | 70 to 111 ms | 288 to 338 ms, converted 80 to 97 ms |
| First photo opened, JPEG | 59 to 76 ms | 52 to 135 ms |
| Jump until all photos are there (median) | 37 to 46 ms | 86 to 96 ms |
| Scrolling at 2,000 and 8,000 px/s, late frames | 0 to 1 of 200 | 0 of 200 |
| Scrolling at 30,000 px/s, late frames | 0 to 3 of 200 | 2 to 4 of 200 |

With the Photos design, one round of Media alone: next photo 17 to 30 ms, jump 41 ms, late frames 0 to 1, no photo missing.

With the folder cards and the information panel: next photo 35 to 46 ms, the commit before 35 to 41 ms in the same minutes, so the Mac was slower than in the runs above and not the app. Compare only numbers taken one right after the other.

- Right after clearing the cache a jump takes about 0.6 s until all photos are there, and fast scrolling shows mostly gray places, without stuttering. About 2,500 thumbnails were made in the half minute of that run
- Scrolling is a draw at 50 Hz, since both keep up with the screen. A faster screen might tell them apart
- Each photo was left open for 350 ms, so the next had time to be read ahead. Turning faster is not measured
- Media Viewer was not measured as the installed app: its own screen code ran in a WKWebView with a Node server in place of the Rust one. Scrolling was driven by script, not by a hand
- "Shown" means ready at the next frame, not seen on the glass

Search on the real library against Media Viewer's own code: 2 to 3 ms (Media Viewer about 21 ms). Of 27 words tried, words typed in Latin letters such as "kodomo", "umi" and "tabemono" find many times more, as kanji are read. The few photos lost were chance matches of letters, as umi in あかくみ.

Earlier numbers for Media Viewer and ImageIO:

| | |
|---|---|
| HEIC to JPEG with sips | median 131 ms, longest 198 ms |
| Converted JPEG shown in WKWebView, until decoded | median about 60 ms |
| The same, shrunk to 3000 px | median 30 ms (original size 57 ms in that run) |
| ImageIO, HEIC in full size | median 41 ms, longest 129 ms |
| ImageIO, HEIC at 3000 px | median 39 ms, longest 42 ms |
| HEIC given directly to WKWebView | median 920 to 960 ms, too slow to use |
| Kana conversion at start (Node) | about 1 s |
| One search, "tokyo" (Node) | about 21 ms |

- 20 HEIC files were sampled. ImageIO was measured with `CGImageSourceCreateThumbnailAtIndex` (FromImageAlways, WithTransform, ShouldCacheImmediately), decoding only
- sips ran first, so its numbers may include the first read from the SSD
- Kana conversion was never measured in the real web view
- Media Viewer's cache of converted HEIC files is large, about 3.6 MB for each

## Where to look

- Specification: `~/github/media-viewer/docs/SPEC.md`. It is not complete (showing a file in the Finder was missing), so check the code too. Notes on its workings: `~/github/media-viewer/CLAUDE.md`
- Earlier decisions: `~/github/media-viewer/.claude/tasks/*/plan.md` (all-years folder view, covers, zoom)
- Already carried over: the helpers, `label_dict.rs` (now `LabelNames.swift`), `scanner.rs`, `kana-converter.js`
- The owner's other Swift app, as a model for structure and building: `~/github/page-reader`
- Media Viewer's data: `~/Library/Application Support/com.mediaviewer.app/`
