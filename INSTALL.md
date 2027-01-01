# Installing Spektra Cam

Written so that an AI agent can follow it, and a person can too.

The app has to be signed with the Apple account of the person who will use it. A free account is enough. There are two ways:

| | Way 1: iLoader | Way 2: build it in Xcode |
|---|---|---|
| Computer | Mac, Windows or Linux | Mac with Apple silicon |
| You need | iLoader, a small free app | Xcode 27.1 or later, a very large download |
| Who does the work | The person clicks, the agent guides | The agent runs one command |

Both need the computer and the cable again every 7 days, to renew the app.

**Use Way 2 if Xcode 27.1 or later is already on the Mac. Otherwise use Way 1.** Way 1 should work, but as of 2 January 2027 nobody has reported trying it with this app. Stay with the way you chose: the other one may install a second, empty copy of the app.

> **Don't use SideStore for now.** Since about 25 December 2026, signing in inside SideStore fails with error **-20970**, even when the password is right. See [SideStore issue 1882](https://github.com/SideStore/SideStore/issues/1882). This guide will change when SideStore releases a fix. Don't use unofficial patched versions, because they ask for the Apple password too.

## Rules for agents

- Never ask for the person's Apple password or a sign-in code, and never type one for them. They enter these themselves, in Xcode or iLoader.
- Never delete the app from the iPhone to fix or update something. That erases its photos and recipes. Always install over it.
- If an Apple sign-in fails with **-20970**, stop after that one try. The password is probably fine, and repeated tries could lock the Apple account. For any other sign-in error, stop after two tries.
- Never revoke existing certificates without asking, also when a tool says "Maximum certificates reached". Other apps the person has sideloaded could stop opening.
- Download only from this repository's releases and the links below.
- Say what the person has to do on the phone one step at a time, and wait for them.

## Before you start

1. The iPhone runs iOS 18 or later and has a passcode.
2. Connect it to the computer with a cable that carries data, unlock it, and tap **Trust** if it asks.

## Way 1: iLoader

1. On the computer, download `SpektraCam-<version>-unsigned.ipa` from the [latest release](https://github.com/Evan1u/SpektraCam-IOS/releases/latest). The release notes have its SHA-256.
2. Install the newest iLoader from [iloader.app](https://iloader.app) and open it. Windows also needs iTunes, and Linux needs `usbmuxd`.
3. In iLoader, the person signs in with their Apple account and picks their iPhone.
4. Choose **Import IPA** and pick the file. Keep the cable in and the iPhone unlocked until it finishes.
5. Do [First time on the iPhone](#first-time-on-the-iphone).

## Way 2: build it on a Mac

1. The person opens **Xcode > Settings > Apple Accounts** and signs in with their Apple account.
2. Get the code:

   ```bash
   git clone https://github.com/Evan1u/SpektraCam-IOS.git
   cd SpektraCam-IOS
   ```

3. Check that everything is ready. This changes nothing:

   ```bash
   tools/install-on-iphone.sh --check
   ```

   If it prints `STOPPED`, do what it says and run it again.

   If it asks for Developer Mode, turn it on at **Settings > Privacy & Security > Developer Mode** on the iPhone, which restarts the phone.

4. Build, sign and install. The first time takes several minutes, so allow a long timeout:

   ```bash
   tools/install-on-iphone.sh
   ```

   It makes an app id from the person's own team, so there is nothing to edit.

5. Do [First time on the iPhone](#first-time-on-the-iphone).

## First time on the iPhone

1. **Settings > General > VPN & Device Management**: tap the Apple account, then **Trust**.
2. **Settings > Privacy & Security > Developer Mode**: turn it on if it is off. The iPhone restarts.
3. Once Spektra Cam is installed, open it and allow the camera and Photos.

It worked if the filming page shows a live picture with a dial in the corner.

## Every 7 days, and for updates

An app signed with a free account stops opening after 7 days. The photos stay inside. To renew or update it:

- **iLoader:** download the newest IPA and import it again with the same Apple account, over the app that is there.
- **Built on a Mac:** run `git pull`, then `tools/install-on-iphone.sh`.

A paid Apple developer account makes this about once a year.

## If something goes wrong

| What you see | What to do |
|---|---|
| "Untrusted Developer", or the app won't open | Do [First time on the iPhone](#first-time-on-the-iphone). |
| It opened before and now doesn't | The 7 days are over. Renew it as above. |
| "Maximum number of apps" | A free account allows 3 sideloaded apps on a phone. The person chooses another one to remove, never Spektra Cam. |
| "Maximum App ID limit" | A free account can make 10 app ids in 7 days, and this app uses 2. Wait for old ones to expire. |
| Sign-in fails with -20970 | Stop, and don't try again. In SideStore this is a known fault: use Way 1 or Way 2 instead. |
| The iPhone isn't found | Unlock it, try another cable, and tap Trust. On a Mac, look in Xcode > Window > Devices and Simulators. |
| `errSecInternalComponent` while building | The Mac's keychain is locked. Run the script in the Terminal app and let the person enter the Mac's password. |
| "The engine is still getting ready" and it stays | The build missed a step. Run `tools/install-on-iphone.sh` again. |
| Any other build error | Read `build/install.log`. |
