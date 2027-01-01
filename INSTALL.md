# Installing Spektra Cam

Written so that an AI agent can follow it, and a person can too.

The app has to be signed with the Apple account of the person who will use it. A free account is enough. There are two ways:

| | Way 1: the ready-made app | Way 2: build it |
|---|---|---|
| Computer | Mac, Windows or Linux | Mac with Apple silicon |
| You need | [iLoader](https://iloader.app), a small free app | Xcode 27.2 or later, a very large download |
| Who does the work | The person clicks, the agent guides | The agent runs one command |

**Use Way 2 if Xcode 27.2 or later is already on the Mac. Otherwise use Way 1.** Stay with the way you chose: the other one may install a second, empty copy of the app.

## Rules for agents

- Never ask for the person's Apple password or a sign-in code, and never type one for them. They enter these themselves, in Xcode or iLoader.
- Never delete the app from the iPhone to fix or update something. That erases its photos and recipes. Always install over it.
- Never revoke existing certificates without asking. Other apps the person has sideloaded could stop opening.
- Download only from this repository's releases, iloader.app and the links below.
- Say what the person has to do on the phone one step at a time, and wait for them.

## Before you start

1. The iPhone runs iOS 18 or later and has a passcode.
2. Connect it to the computer with a cable that carries data, unlock it, and tap **Trust** if it asks.

## Way 1: the ready-made app

1. Download `SpektraCam-<version>-unsigned.ipa` from the [latest release](https://github.com/Evan1u/SpektraCam-IOS/releases/latest). You can check it against the SHA-256 in the release notes.
2. Install iLoader from [iloader.app](https://iloader.app) and open it. Windows also needs iTunes, and Linux needs `usbmuxd`.
3. In iLoader, the person signs in with their Apple account and picks their iPhone.
4. Choose **Import IPA** and select the file. Keep the cable in until it finishes.
5. Do [First time on the iPhone](#first-time-on-the-iphone).

**To renew every 7 days without a computer,** choose **Install SideStore (Stable)** in step 4 instead, and set it up with the [SideStore guide](https://docs.sidestore.io). Then, in SideStore under **Sources**, add this address and install Spektra Cam from there:

```
https://raw.githubusercontent.com/Evan1u/SpektraCam-IOS/main/source.json
```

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
3. Open Spektra Cam and allow the camera and Photos.

It worked if the filming page shows a live picture with a dial in the corner.

## Every 7 days, and for updates

An app signed with a free account stops opening after 7 days. The photos stay inside. To renew or update it:

- **iLoader:** download the newest IPA and import it again with the same Apple account.
- **SideStore:** tap **Refresh All**, or **Update** when there is one. SideStore needs to be refreshed before its own 7 days run out.
- **Built on a Mac:** run `git pull`, then `tools/install-on-iphone.sh`.

A paid Apple developer account makes this about once a year.

## If something goes wrong

| What you see | What to do |
|---|---|
| "Untrusted Developer", or the app won't open | Do [First time on the iPhone](#first-time-on-the-iphone). |
| It opened before and now doesn't | The 7 days are over. Renew it as above. |
| "Maximum number of apps" | A free account allows 3 sideloaded apps on a phone. The person chooses another one to remove, never Spektra Cam. |
| "Maximum App ID limit" | A free account can make 10 app ids in 7 days, and this app uses 2. Wait for old ones to expire. |
| The iPhone isn't found | Unlock it, try another cable, and tap Trust. On a Mac, look in Xcode > Window > Devices and Simulators. |
| `errSecInternalComponent` while building | The Mac's keychain is locked. Run the script in the Terminal app and let the person enter the Mac's password. |
| "The engine is still getting ready" and it stays | The build missed a step. Run `tools/install-on-iphone.sh` again. |
| Any other build error | Read `build/install.log`. |
