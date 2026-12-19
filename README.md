# Skydive Remote

Control [Skydive on your Mac](https://help.openai.com/en/articles/20001745-using-skydive-on-mac-and-windows) from an iPhone. Tap to talk, watch your main display and tap **Stop Skydive** to interrupt Skydive. Add the web app to your Home Screen from Safari. No App Store account, Xcode project, or hosted backend is needed on the phone.

**Experimental, independent project.** The Mac companion drives the English Skydive UI through Accessibility. A Skydive update can change those controls. Test with a harmless task while you are at your Mac before relying on it remotely.

<p>
  <img src="docs/pair.png" width="280" alt="Pair your Mac in Safari">
  <img src="docs/remote.png" width="280" alt="Remote with a simulated display and microphone">
</p>

## Try a simulated Mac

On macOS 26 or later with Swift 6.2+ and Apple Command Line Tools, run

```sh
git clone https://github.com/sreedharsreeram/skydive-remote-control.git
cd skydive-remote-control
scripts/build-mac.sh
"out/Skydive Remote.app/Contents/MacOS/Remote" --demo
```

The terminal prints a local port and the word `demo`. Visit `http://127.0.0.1:PORT` on the Mac using that port. Enter **demo** as the pairing key. Try Show screen, Rotate, Full screen and Stop Skydive. Demo mode serves a color chart and simulated responses. It never reads your display or sends input to Skydive. Tap to talk still sends audio to the demo server, which counts and discards the packets. Press Control-C to exit.

To try the demo on iPhone, follow the private connection instructions below using the printed port in place of 8787.

## Connect your iPhone

<img src="docs/setup.png" width="510" alt="Mac setup window with optional display, control and microphone settings">

You can use the display alone. Remote checks the current permissions when you return from Settings. macOS handles each privacy approval separately. The phone requests mic access only when you tap the mic.

1. Open ChatGPT on your Mac and finish Skydive setup. Leave the launcher open with an empty draft. For voice, follow the audio setup below. Keep the Mac awake and unlocked in a safe location.
2. After building, run `open "out/Skydive Remote.app"`. The setup window opens on first launch. Return to **Remote → Set Up Remote…** next to the clock any time. For automatic voice and Stop, choose **Allow access** and approve Skydive Remote in System Settings. Skydive needs its own permissions too. Rebuilding an ad-hoc signed app may require granting access again.
3. For previews, choose **Allow & share** or **Share display** in setup. Approve Screen Recording if prompted. If macOS asks for a restart, reopen the app, re-enable sharing and copy a new key. The preview includes everything visible on the main display, including notifications.
4. Connect both devices to your own private [Tailscale network](https://tailscale.com/download). Restrict network access to trusted devices. On the Mac run [Tailscale Serve](https://tailscale.com/docs/features/tailscale-serve) in a terminal and leave it running.

```sh
tailscale serve 8787
```

5. On the iPhone open the printed HTTPS URL in Safari. Choose **Share → Add to Home Screen**, enable **Open as Web App**, and tap **Add**. [Apple's instructions](https://support.apple.com/guide/iphone/iphea86e5236/ios) show where to find the action.
6. Open the Home Screen app. Choose **Remote → Copy Pairing Key** on your Mac and paste it on your iPhone using Universal Clipboard if available. The companion clears its clipboard entry after 90 seconds. Pair inside the installed app because the browser and Home Screen app may have separate sessions.
7. Tap **Show screen**. After voice setup, tap the mic, wait for green and try “Tell me which app is visible. Don’t change anything.” Check the Mac before sending another request. **Connected** indicates the last successful connection. Tap it to refresh the launcher status.

Turn your phone sideways to fill the screen, or tap **Rotate display** to turn the picture manually. Tap the picture to reveal the controls. **Full screen** fills the available viewport when the browser cannot hide its own toolbar. **Hide screen** (pause icon) closes the preview. **Stop Skydive** requests a stop in Skydive. Hiding the preview, closing Safari, unpairing or losing the connection does not stop an ongoing task. If Stop fails, use the Stop button on the Mac. A network timeout can leave the outcome uncertain. Check the screen before retrying.

### Avoid a repeating preview

When you view the shared desktop on the same Mac, Remote excludes the live preview window from capture. Switching tabs or hiding the player restores the window. You may see content behind an excluded window, so move private material off the shared display first.

If a floating panel hides the page title, choose **Remote → Hide Window from Preview** while sharing. Select the browser panel by name or size. This hides just that window, even across tab changes. Choose **Automatic only** to undo it. Stopping sharing clears the selection.

### If the phone can’t connect

- **Tunnel unavailable** or **Cloudflare error 1033** means the link cannot reach the Mac. A pairing page can stay open after a temporary tunnel stops. Check that Remote is running, then open the current HTTPS link in a fresh tab. If you restarted a Quick Tunnel, update any Home Screen bookmark that points to the old address.
- **Check the pairing key** means Remote answered. Each Mac app restart creates a new key, including a restart to apply permissions. Choose **Remote → Copy Pairing Key** after the restart. Restarting just the tunnel keeps the same key.
- For a local check, run `curl -i http://127.0.0.1:8787/status` on your Mac. A running companion returns HTTP 401 with a JSON message when no key is supplied. Keep the key out of URLs and terminal history.

## Tap to talk

**Tap to talk** streams live microphone audio from your iPhone to Skydive on the Mac. No transcription service is required. This is one-way audio. The phone can show the Mac display, but it doesn’t play the Mac’s sound.

1. Install [BlackHole 2ch](https://existential.audio/blackhole/) on your Mac, or use `brew install --cask blackhole-2ch`. Restart when prompted.
2. In **Remote → Set Up Remote… → Choose input**, select **BlackHole 2ch**. Keep **Output** set to your normal speakers or headphones. Other apps using the default input may also receive the streamed audio. Close calls and recording apps before testing.
3. Open Skydive in ChatGPT and allow it to use the microphone. Leave its launcher open with an empty draft. If you just changed input devices, reopen Skydive. With Accessibility access, Remote can press **Unmute microphone** or switch the empty typing field to Voice with ⌘D. If you prefer to leave Accessibility off, start Voice yourself.
4. In Safari, select **Tap to talk** and allow microphone access. Remote waits for macOS to report that Skydive is listening through BlackHole before streaming. Tap **Cancel** to stop connecting. When the button turns green and says **Tap to mute**, speak normally. You can lift your finger and watch the preview, even in expanded view.
5. Select **Tap to mute** to shut off the phone mic immediately. The level meter shows your phone signal and the receipt confirms delivery to the Mac. Use the preview to see how Skydive responds. **Stop** also interrupts the task.
6. When you mute or disconnect, Remote tries to mute Skydive if it turned listening on. It leaves an existing listener alone. Check the Mac if the link drops or you see a mute warning. [Background listening counts toward usage](https://help.openai.com/en/articles/20001745-using-skydive-on-mac-and-windows). When finished, mute or quit Skydive, then restore your original input device using **Choose input** in setup.

If the permission switch is already on but Remote reports an access error after a rebuild, remove the old **Skydive Remote** entry and add the current app from `out/` in the affected privacy pane. A restart changes the pairing key.

Capture stops on the second tap, page hide, focus loss, unpairing, disconnect or after 60 seconds. The companion sends 16 kHz mono PCM to the BlackHole output queue only. No audio is saved by the companion. Only use trusted HTTPS connections. A TLS-terminating proxy can access audio, screen contents and credentials. Anyone with the key and network access can supply audio while BlackHole is selected.

## Siri

For Shortcuts, switch Skydive to typing mode with its Instructions field empty.

For hands-free use, make a personal [Apple Shortcut](https://support.apple.com/guide/shortcuts/run-shortcuts-with-siri-apd07c25bb38/ios) called **Ask Skydive**.

1. Add **Ask for Input** with type Text and the prompt “What should Skydive do?”
2. Add **Get Contents of URL** with your private HTTPS URL followed by `/command`. Select POST. Add the header `Authorization` with the value `Bearer YOUR_PAIRING_KEY`.
3. Select JSON as the request body. Add the text field `instruction` and insert **Provided Input** as its value.
4. Add **Get Dictionary Value** for the key `message`, then **Speak Text** with that result.

Say “Siri, Ask Skydive” and give your instruction when prompted. Make a second shortcut named **Stop Skydive** with POST `/stop` and an empty JSON object. Keep shortcuts containing the key private. If they sync, your other devices may receive the key. Update both shortcuts whenever the Mac companion restarts.

Siri speaks a submission acknowledgement. There is no verified task completion signal or automatic spoken result. Free-form commands in the invocation phrase are not supported.

## Limits and privacy

- The server listens on `127.0.0.1` only. Serve it privately over HTTPS. Public tunnels expose the pairing page to the internet. Use a private network for regular use and avoid public port forwarding. Anyone who has network access and the session key can issue instructions and view the display when sharing is enabled.
- The web app stores the key in session storage. There is no offline queue. The server does not log instructions or save frames. Skydive itself is subject to OpenAI's data handling practices.
- **Pause Remote** blocks new commands and turns off screen sharing. **Quit and Revoke Key** invalidates the key. Neither cancels work already submitted to Skydive.
- The screen is a read-only JPEG preview, updated one frame at a time. Refresh speed depends on capture time and network latency. Picture in Picture is experimental and shown only on compatible browsers. iOS may suspend background updates. Dynamic Island requires a native app extension.
- For text commands the companion expects a visible English launcher in typing mode. It refuses to overwrite a draft or submit mismatched text. It targets the Skydive process. If a partial draft remains, clear it on the Mac before retrying. A successful send means Return was posted to Skydive.
- Keep secrets and consequential actions out of tests. There is no automatic approval or lock-screen bypass.

## Development

The Swift package lives in `Mac/`. The static web app is in `Mac/Sources/Remote/Web/`. Rebuild after editing assets. To sign with a local identity, set `MAC_SIGNING_IDENTITY` before running the build script.

| Request | Purpose |
| --- | --- |
| GET `/status` | Read launcher availability |
| POST `/command` | Submit `{"instruction":"Open Notes"}` as one line of up to 1,000 UTF-16 units |
| POST `/stop` | Press Stop in Skydive |
| GET `/frame` | Read a JPEG when screen sharing is enabled |
| POST `/voice-standby` | Get a one-use ticket for an idle voice connection |
| POST `/voice-ticket` | Legacy one-use ticket that starts Voice on upgrade |

All HTTP API routes require an Authorization bearer token. Connect to `/voice` with the ticket as the WebSocket subprotocol. Both ticket types expire in 12 seconds. The phone opens an idle socket after pairing and after a completed turn. This prepares the connection and audio worklet without requesting the mic or activating Skydive. An idle socket requires a `start` text message after the user taps and expires unused after five minutes. Wait for `ready`, then send 640-byte binary messages (20 ms, 16 kHz, signed 16-bit little-endian mono). Send the text `end` when muting. The server acknowledges with `ended` and a frame count. Only one stream can be active at once. The web shell itself is public to anyone who can reach the listener.

```sh
CONFIG=debug scripts/build-mac.sh
scripts/test-listener.sh
swiftc -parse-as-library Mac/Sources/Remote/PreviewWindow.swift scripts/test-preview.swift -o .build/test-preview
.build/test-preview
python3 scripts/test-mac.py
npm install --prefix .build/browser playwright@1.66.1
.build/browser/node_modules/.bin/playwright install chromium webkit
export NODE_PATH=.build/browser/node_modules
node scripts/test-web.cjs
WEBKIT=1 node scripts/test-web.cjs
```

The listener tests use a simulated audio route to check activation, cancellation, and mute ownership. HTTP and browser tests run against demo mode. They cover authentication, request validation, mobile layouts, pairing, preview, rotation, full screen, submission, stop and unpairing. They also exercise the voice stream, tap-to-mute, cancellation during startup, interruption and ticket replay with a synthetic oscillator. They do not verify the BlackHole driver, an actual Skydive task or a physical iPhone.

[MIT license](LICENSE)
