# Media

A native macOS viewer for local photo and video libraries, laid out like Apple's Photos. It is being written in Swift to take the place of [Media Viewer](https://github.com/mczkzk/media-viewer), which is made with Tauri.

**Your photos and videos are only ever read.** Nothing in the media folder is edited, moved, renamed or deleted. What the app makes itself is kept in Application Support.

## What works so far

- **Library** - Every photo and video in one grid, newest first, under its year
- **Sidebar** - All, videos only, a year, or one event folder
- **Photo sizes** - Cmd++ and Cmd+-, or the buttons at the top right
- **Opening** - Click a photo. Left and right arrows go to the next one, Esc goes back. Wheel, pinch or double click magnifies up to 8 times, dragging moves it
- **Formats** - HEIC is shown directly, without making a JPEG first. Videos play in the same place

Not there yet: choosing the folder, looking for new files, search, tags, folder covers, and the information panel. Until they are, keep using Media Viewer.

## Setup

**Requirements**: macOS 26 or later, and Xcode with Swift 6

```sh
./build-app.sh
".build/Media Dev.app/Contents/MacOS/Media"
```

Started this way, it uses the terminal's permission to read an external disk. Opened from the Finder, macOS asks for that permission again after every build.

The first start copies the folder setting, file list, tags, covers and thumbnails of Media Viewer, which has to have been used on this Mac before. The two apps share nothing after that.

Media folders are `YEAR/EVENT/files`. Deeper folders are fine.

## Development

```sh
swift test                  # ordering, data copy, decoding, zoom
compare/look.sh <folder>    # checks the sidebar places and draws each screen into <folder>
compare/run.sh 2            # speed against Media Viewer, about 2 minutes a round
```

Decisions and measurements are in [CLAUDE.md](CLAUDE.md).
