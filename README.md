<p align="center">
  <img src="Resources/icon.png" alt="Media" width="128">
</p>

# Media

A native macOS viewer for local photo and video libraries, laid out like Apple's Photos. It is being written in Swift to take the place of [Media Viewer](https://github.com/mczkzk/media-viewer), which is made with Tauri.

**Your photos and videos are only ever read.** Nothing in the media folder is edited, moved, renamed or deleted. What the app makes itself is kept in Application Support.

## What works so far

- **Library** - Every photo and video under its year and month, newest first. Shown whole, in rows that fill the width
- **Sidebar** - All, videos only, a year, or one event folder
- **Years at the right edge** - Point there to see the years and months. Click or drag to move through the whole list, which stays complete, unlike with a year from the sidebar
- **Your folder** - Chosen with Cmd+O. New, changed and deleted files are noticed at the start, whenever you come back to the app, when a disk is connected, and with Cmd+R
- **Search** - Cmd+F. By what is in the photo, the place, text in the picture, and folder or file name. 桜, さくら, サクラ and "sakura" find the same. Several words narrow it down, and so does the place chosen in the sidebar
- **Recognizing** - What is in new photos and the text in them is recognized in the background, on your Mac. The bottom of the sidebar shows how far it is
- **Place names** - In Japanese and English, for photos and videos that know where they were taken. **This and the map in the information panel are the only things that leave your Mac**: the coordinates go to Apple's maps, the photos do not
- **Folders** - All folders as cards under their year, also folders within folders
- **Covers** - Choose the photo on a folder's card with a right click in the grid or the button above an open photo. Otherwise it is the newest one
- **Lantern** - Cmd+L or the flame button. Like a revolving lantern (走馬灯), the screen fills with photos of one day or journey, which dissolve into sparks and become those of another. What comes next is linked by what is in the photos, the place or the season, and is different each time. Photos with several people come first. Click one to bring it near, Return opens it in its folder, Esc ends
- **Slow scrolling** - The space key or the double arrow button lets the grid move down by itself, at one of three speeds from the View menu. It rests while a photo is open, and the screen stays on meanwhile
- **Order** - Newest or oldest first, from the toolbar or the View menu. Kept for the next start
- **Information** - Camera, settings, size, map, place and tags beside the open photo (Cmd+I). Click a tag to search for it, or the folder beside the name to show the file in the Finder
- **Sizes** - photos and folder cards together, with Cmd++ and Cmd+-, or the buttons at the top right
- **Opening** - Click a photo. Left and right arrows go to the next one, Esc goes back. Wheel, pinch or double click magnifies up to 8 times, dragging moves it
- **Formats** - HEIC is shown directly, without making a JPEG first. Videos play in the same place

What Media Viewer does is there, except that MKV videos are untested. Keep it until this app has proven itself in daily use.

## Setup

**Requirements**: macOS 26 or later, and Xcode with Swift 6

```sh
./build-app.sh
".build/Media Dev.app/Contents/MacOS/Media"
```

Started this way, it uses the terminal's permission to read an external disk. Opened from the Finder, macOS asks for that permission again after every build.

For daily use, `./install.sh` puts `Media.app` into /Applications. It needs an Apple Development certificate (free, made in Xcode's settings), so that macOS asks for the disk only once. Media Dev and Media keep their data apart; the first installation copies what Media Dev has learned.

If Media Viewer has been used on this Mac, the first start copies its folder setting, file list, tags and covers. The two apps share nothing after that.

Media folders are `YEAR/EVENT/files`. Deeper folders are fine.

## Development

```sh
swift test                  # ordering, scanning, search, recognizing, lantern, data copy, decoding, zoom
compare/folders.sh          # files that come, go and change while the app is open, on made-up photos
compare/look.sh <folder>    # checks the sidebar places and draws each screen into <folder>
compare/lantern.sh          # whether the lantern keeps up with the screen, in a small window
compare/run.sh 2            # speed against Media Viewer, about 2 minutes a round
```

## Icon

Two mountains and the sun, the usual sign for a picture. The source is [`Resources/icon.svg`](Resources/icon.svg).

Decisions and measurements are in [CLAUDE.md](CLAUDE.md).

## License

[MIT](LICENSE)
