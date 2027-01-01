# Installing Spektra Cam

Written so that an AI agent can follow it, and a person can too.

The app has to be signed with the Apple account of the person who will use it. A free account is enough. There are two ways:

| | Way 1: SideStore (recommended) | Way 2: build it in Xcode |
|---|---|---|
| Computer | Mac, Windows or Linux, for the first setup | Mac with Apple silicon, every time |
| You need | Free apps: iLoader, SideStore, WireGuard | Xcode 27.1 or later, a very large download |
| Renewing every 7 days | On the iPhone | On the Mac, with the phone plugged in |
| Who does the work | The person clicks, the agent guides | The agent runs one command |

**Use Way 1, unless the person wants Way 2 and already has Xcode.** Stay with the way you chose: the other one may install a second, empty copy of the app.

## Rules for agents

- Never ask for the person's Apple password or a sign-in code, and never type one for them. They enter these themselves, in Xcode or iLoader.
- Never delete the app from the iPhone to fix or update something. That erases its photos and recipes. Always install over it.
- Never revoke existing certificates without asking. Other apps the person has sideloaded could stop opening.
- Download only from this repository's releases and the links below.
- Say what the person has to do on the phone one step at a time, and wait for them.

## Before you start

1. The iPhone runs iOS 18 or later and has a passcode.
2. Connect it to the computer with a cable that carries data, unlock it, and tap **Trust** if it asks.

## Way 1: SideStore

SideStore is a free app that signs other apps on the iPhone with the person's own Apple account. If a screen looks different from these steps, follow the [SideStore guide](https://docs.sidestore.io/docs/installation/prerequisites).

**Set up SideStore, once:**

1. On the iPhone, install [WireGuard](https://apps.apple.com/app/wireguard/id1441195209) from the App Store. SideStore uses it to reach the phone itself. If the person already has LocalDevVPN or StosVPN, use that and skip steps 2 and 7. WireGuard may be missing from some countries' App Stores; see the shortcut below.
2. On the iPhone, download [SideStore.conf](https://github.com/SideStore/SideStore/releases/download/0.3.1/SideStore.conf), open it with WireGuard and allow the VPN configuration.
3. On the computer, install iLoader from [iloader.app](https://iloader.app) and open it. Windows also needs iTunes, and Linux needs `usbmuxd`.
4. In iLoader, the person signs in with their Apple account and picks their iPhone. Then choose **Install SideStore (Stable)**.
5. Do [First time on the iPhone](#first-time-on-the-iphone).
6. Connect the iPhone to Wi-Fi and turn on the SideStore tunnel in WireGuard. Other VPNs turn off while it is on.
7. Open SideStore. In **Settings > User Customizations**, turn on the **EMProxy (WireGuard)** server, then reopen SideStore.
8. In SideStore, the person signs in with the same Apple account. In **My Apps**, tap **7 DAYS** next to SideStore to refresh it once. If that works, the computer is no longer needed.

**Install Spektra Cam:**

1. In SideStore, open **Sources**, tap **+** and add this address:

   ```
   https://raw.githubusercontent.com/Evan1u/SpektraCam-IOS/main/source.json
   ```

2. Open the source and tap **FREE** next to Spektra Cam. Stay on Wi-Fi with the tunnel on until it finishes.

If the source does not load, download `SpektraCam-<version>-unsigned.ipa` from the [latest release](https://github.com/Evan1u/SpektraCam-IOS/releases/latest) into the Files app, then tap **+** in **My Apps** and pick it.

**Shortcut without SideStore or a VPN:** after steps 3 and 4 of the setup, choose **Import IPA** in iLoader instead of SideStore, and pick the IPA from the latest release. It then has to be renewed from the computer every 7 days.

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

- **SideStore:** on Wi-Fi with the tunnel on, open **My Apps** and tap **Refresh All**, or **Update** when there is one. Do it before SideStore's own 7 days run out. If it is too late, install SideStore again with iLoader over the old one.
- **iLoader only:** download the newest IPA and import it again with the same Apple account.
- **Built on a Mac:** run `git pull`, then `tools/install-on-iphone.sh`.

A paid Apple developer account makes this about once a year.

## If something goes wrong

| What you see | What to do |
|---|---|
| "Untrusted Developer", or the app won't open | Do [First time on the iPhone](#first-time-on-the-iphone). |
| It opened before and now doesn't | The 7 days are over. Renew it as above. |
| "Maximum number of apps" | A free account allows 3 sideloaded apps on a phone. The person chooses another one to remove, never Spektra Cam. |
| "Maximum App ID limit" | A free account can make 10 app ids in 7 days, and this app uses 2. Wait for old ones to expire. |
| SideStore says there is no Wi-Fi or VPN | Check both are on, and turn off other VPN, proxy or DNS apps. |
| The iPhone isn't found | Unlock it, try another cable, and tap Trust. On a Mac, look in Xcode > Window > Devices and Simulators. |
| `errSecInternalComponent` while building | The Mac's keychain is locked. Run the script in the Terminal app and let the person enter the Mac's password. |
| "The engine is still getting ready" and it stays | The build missed a step. Run `tools/install-on-iphone.sh` again. |
| Any other build error | Read `build/install.log`. |
