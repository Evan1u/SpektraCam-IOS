<p align="center"><img src="docs/icon.png" width="120" alt="Spektra Cam icon"></p>

<h1 align="center">Spektra Cam, dial edition</h1>

<p align="center">A film camera for iPhone that you work with dials.<br><a href="README.zh.md">中文</a> · <a href="../../releases/latest">Download</a> · <a href="INSTALL.md">Install</a></p>

Take a photo and it is developed like real film: pick the film, pick the paper it is printed on, and see the color live before you press the shutter. Everything happens on your phone. Nothing is uploaded.

- **Dials in the corners.** Film and paper in one, camera settings in another, focal length under your thumb. They shrink when you don't need them.
- **41 films in the camera, all 121 when you edit,** described in plain words, so you don't have to know what Portra 400 means.
- **Edit afterwards.** Tap a photo and change its film, light, warmth, contrast, color or grain. The original is never changed.
- **Light by default,** with a dark theme in Settings. English and Chinese.

<p align="center"><img src="docs/screenshots/demo.png" width="100%" alt="Four pages of the app: shooting, picking film and paper, setting the camera, editing"><br><sub>Version 1.0.0. Real screens from the simulator, which has no camera, so the scene in them was added afterwards. The scene is from the original app's readme.</sub></p>

## Install it

It is not on the App Store. You sign it with your own Apple account, and a free one is fine. You need an iPhone on iOS 18 or later, a computer and a cable.

**The easy way is to ask your AI agent.** Open an agent that can run commands on your computer, such as Claude Code, plug in your iPhone and paste this:

> Install Spektra Cam on my iPhone. Read https://github.com/Evan1u/SpektraCam-IOS/blob/main/INSTALL.md and follow it. Ask me when you need me to tap or type something.

To do it yourself, follow [INSTALL.md](INSTALL.md). **Don't use SideStore for now:** its Apple sign-in has been broken since late December 2026.

Two things to know:

- **With a free Apple account the app stops opening after 7 days.** That is Apple's rule. Install it again the same way and it continues where it was.
- **Don't delete the app to update or fix it.** Deleting it erases the photos and recipes inside.

Used so far on an iPhone 17 Pro Max. Other iPhones should work, but nobody has tried them yet. Something broken? Open an [issue](../../issues) with your iPhone model and iOS version.

## Credits and license

This is an unofficial, modified version of [Spektra Cam](https://github.com/HLyu3/SpektraCam) 2.2.5 by HLyu3, changed from January 2027 on: a new interface and icon, and smoother lens changes ([what changed](CHANGELOG.md)). Please report problems with this version here, not to HLyu3.

- The film engine is [SpektraLab](https://github.com/JamesQiu2005/SpektraLab) 2.5.0 by JamesQiu2005, GPL-3.0-or-later, fetched and patched by `tools/prepare-engine.sh`.
- Film and paper profiles come from [spektrafilm](https://github.com/andreavolpato/spektrafilm) by Andrea Volpato, CC BY-SA 4.0.
- RAW decoding falls back on [LibRaw](https://github.com/LibRaw/LibRaw) 0.22.2, LGPL-2.1 or CDDL-1.0. The engine uses Apple's [metal-cpp](https://developer.apple.com/metal/cpp/), Apache-2.0. The typeface is EB Garamond, SIL Open Font License.

The code here is [GPL-3.0-or-later](LICENSE): you may use, change and share it, with the source, under the same license. It is not affiliated with or endorsed by SpektraLab, spektrafilm or HLyu3. SpektraLab™ belongs to its owners, and film and paper names are their makers' trademarks.
