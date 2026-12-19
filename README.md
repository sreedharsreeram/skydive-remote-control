# Skydive Remote

Control [Skydive on your Mac](https://help.openai.com/en/articles/20001745-using-skydive-on-mac-and-windows) from an iPhone. Type or dictate an instruction, watch your main display, and tap **Stop** to interrupt Skydive. Add the web app to your Home Screen from Safari. No App Store account, Xcode project, or hosted backend is needed on the phone.

**Experimental, independent project.** The Mac companion drives the English Skydive UI through Accessibility. A Skydive update can change those controls. Test with a harmless task while you are at your Mac before relying on it remotely.

<p>
  <img src="docs/pair.png" width="280" alt="Pair your Mac in Safari">
  <img src="docs/remote.png" width="280" alt="Remote with a simulated display and command controls">
</p>

## Try a simulated Mac

On macOS 26 or later with Swift 6.2+ and Apple Command Line Tools, run

```sh
git clone https://github.com/sreedharsreeram/skydive-remote-control.git
cd skydive-remote-control
scripts/build-mac.sh
"out/Skydive Remote.app/Contents/MacOS/Remote" --demo
```

The terminal prints a local port and the word `demo`. Visit `http://127.0.0.1:PORT` on the Mac using that port. Enter **demo** as the pairing key. Try Show screen, Send, Expand, and Stop. Demo mode serves a color chart and simulated responses. It never reads your display or sends input to Skydive. Press Control-C to exit.

To try the demo on iPhone, follow the private connection instructions below using the printed port in place of 8787.

## Connect your iPhone

1. Open ChatGPT on your Mac and finish Skydive setup. Open its launcher, switch to typing mode, and leave the **Instructions** field empty. Keep the Mac awake and unlocked in a safe location.
2. After building, run `open "out/Skydive Remote.app"`. The app appears as **Remote** in the menu bar. Choose **Allow Accessibility** and grant access to the companion in System Settings. Skydive needs its own permissions too. Rebuilding an ad-hoc signed app may require granting access again.
3. For previews, choose **Remote → Share Main Display**. Approve Screen Recording if prompted. If macOS asks for a restart, reopen the app, re-enable sharing and copy a new key. The preview includes everything visible on the main display, including notifications.
4. Connect both devices to your own private [Tailscale network](https://tailscale.com/download). Restrict network access to trusted devices. On the Mac run [Tailscale Serve](https://tailscale.com/docs/features/tailscale-serve) in a terminal and leave it running.

```sh
tailscale serve 8787
```

5. On the iPhone open the printed HTTPS URL in Safari. Choose **Share → Add to Home Screen**, enable **Open as Web App**, and tap **Add**. [Apple's instructions](https://support.apple.com/guide/iphone/iphea86e5236/ios) show where to find the action.
6. Open the Home Screen app. Choose **Remote → Copy Pairing Key** on your Mac and paste it on your iPhone using Universal Clipboard if available. The companion clears its clipboard entry after 90 seconds. Pair inside the installed app because the browser and Home Screen app may have separate sessions.
7. Tap **Show screen**. Try “Tell me which app is visible. Don’t change anything.” Check the Mac before sending another request. **Connected** indicates the last successful connection. Tap it to refresh the launcher status.

Use **Hide screen** to stop viewing. **Stop** requests a stop in Skydive. Hiding the preview, closing Safari, unpairing or losing the connection does not stop an ongoing task. If Stop fails, use the Stop button on the Mac. A network timeout can leave the outcome uncertain. Check the screen before retrying.

## Voice and Siri

For voice input, tap the instruction field, use iPhone keyboard dictation, review the text, then tap **Send**.

For hands-free use, make a personal [Apple Shortcut](https://support.apple.com/guide/shortcuts/run-shortcuts-with-siri-apd07c25bb38/ios) called **Ask Skydive**.

1. Add **Ask for Input** with type Text and the prompt “What should Skydive do?”
2. Add **Get Contents of URL** with your private HTTPS URL followed by `/command`. Select POST. Add the header `Authorization` with the value `Bearer YOUR_PAIRING_KEY`.
3. Select JSON as the request body. Add the text field `instruction` and insert **Provided Input** as its value.
4. Add **Get Dictionary Value** for the key `message`, then **Speak Text** with that result.

Say “Siri, Ask Skydive” and give your instruction when prompted. Make a second shortcut named **Stop Skydive** with POST `/stop` and an empty JSON object. Keep shortcuts containing the key private. If they sync, your other devices may receive the key. Update both shortcuts whenever the Mac companion restarts.

Siri speaks a submission acknowledgement. There is no verified task completion signal or automatic spoken result. Free-form commands in the invocation phrase are not supported.

## Limits and privacy

- The server listens on `127.0.0.1` only. Serve it privately over HTTPS. Never use public port forwarding, Tailscale Funnel, or a public tunnel. Anyone who has network access and the session key can issue instructions and view the display when sharing is enabled.
- The web app stores the key in session storage. There is no offline queue. The server does not log instructions or save frames. Skydive itself is subject to OpenAI's data handling practices.
- **Pause Remote** blocks new commands and turns off screen sharing. **Quit and Revoke Key** invalidates the key. Neither cancels work already submitted to Skydive.
- The screen is a read-only JPEG preview, refreshed up to four times a second. **Expand** works in the web app. Picture in Picture is experimental and shown only on compatible browsers. iOS may suspend background updates. Dynamic Island requires a native app extension.
- The companion expects a visible English launcher in typing mode. It refuses to overwrite a draft or submit mismatched text. It targets the Skydive process. If a partial draft remains, clear it on the Mac before retrying. A successful send means Return was posted to Skydive.
- Keep secrets and consequential actions out of tests. There is no automatic approval or lock-screen bypass.

## Development

The Swift package lives in `Mac/`. The static web app is in `Mac/Sources/Remote/Web/`. Rebuild after editing assets. To sign with a local identity, set `MAC_SIGNING_IDENTITY` before running the build script.

| Request | Purpose |
| --- | --- |
| GET `/status` | Read launcher availability |
| POST `/command` | Submit `{"instruction":"Open Notes"}` as one line of up to 1,000 UTF-16 units |
| POST `/stop` | Press Stop in Skydive |
| GET `/frame` | Read a JPEG when screen sharing is enabled |

All four routes require an Authorization bearer token. The web shell itself is public to anyone who can reach the listener.

```sh
CONFIG=debug scripts/build-mac.sh
python3 scripts/test-mac.py
npm install --prefix .build/browser playwright@1.66.1
.build/browser/node_modules/.bin/playwright install chromium webkit
export NODE_PATH=.build/browser/node_modules
node scripts/test-web.cjs
WEBKIT=1 node scripts/test-web.cjs
```

Tests run against demo mode. They cover authentication, request validation, mobile layouts, pairing, preview, submission, stop and unpairing. They do not verify an actual Skydive task or a physical iPhone.

[MIT license](LICENSE)
