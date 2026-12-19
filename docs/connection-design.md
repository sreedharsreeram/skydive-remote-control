# Sign in once, reach your Mac

**Proposal for review.** The running app still uses a temporary pairing key. This design would replace copying keys with account sign-in and a single approval on the Mac.

## What you would see

1. Open Remote on the Mac, sign in through the browser and choose **Make this Mac available**.
2. Open a stable HTTPS address on the iPhone, sign in with the same account and tap the Mac’s name.
3. Approve the phone on the Mac once. Compare the short code on both screens. Nothing to type or paste.
4. Return to the same address to reconnect. The phone shows **Offline** when the Mac sleeps. Remove a lost phone from **Devices** on the Mac to end its sessions.

## Connection design

```mermaid
flowchart TB
  subgraph account["Sign-in and device discovery"]
    direction LR
    ID["Identity provider<br/>Clerk or approved ChatGPT client"] -->|Verified identity| Broker["Connection service<br/>Accounts · Macs · Device approvals"]
    Broker --- Store[("Device public keys<br/>Host IDs and routes")]
  end
  Phone["iPhone web app<br/>Device key in browser"] <-->|Sign in · Select Mac| Broker
  Mac["Mac companion<br/>Host key in Keychain"] <-->|Register · Approve phone| Broker
  Phone -->|Redeem single-use grant| Mac
  subgraph traffic["Live session • Choose one verified route"]
    Local["Private HTTPS<br/>LAN or Tailscale"]
    Tunnel["Managed HTTPS tunnel<br/>Stable hostname"]
  end
  Phone <--> Local <--> Mac
  Phone <--> Tunnel <--> Mac
  Mac -->|Voice via BlackHole| Sky["Skydive"]
  Mac -->|Start voice · Mute · Stop| Sky
  Mac -->|Capture when shared| Screen["Mac display"]
```

The account service handles sign-in and discovery. Live commands, audio and frames use the selected route without passing through that service. A managed tunnel still crosses its provider’s network. TLS termination at a proxy gives it access to traffic. Prefer a private route for sensitive sessions.

## Which identity can we use?

On September 29, 2026, [T3 Code announced it was a Sign in with ChatGPT launch partner](https://x.com/t3dotcodes/status/2105014171012313129) ([archived post](https://teapawt.net/t3dotcodes/status/2105014171012313129)). The announcement describes signing in and sending prompts. It leaves open whether T3 has separate approval for identity-only login.

[T3 Connect uses Clerk](https://github.com/pingdotgg/t3code/blob/29fd5c7892f8c268ff016396c035216652230806/docs/internals/06_t3-connect.md). Its [ChatGPT provider](https://github.com/pingdotgg/t3code/blob/29fd5c7892f8c268ff016396c035216652230806/apps/server/src/provider/CodexChatGptAuth.ts#L620-L645) separately requests permission to run eligible AI requests against a user’s plan. This project controls an existing Mac app and only needs identity. It should never request plan usage just to sign in or read credentials from ChatGPT or Codex.

**Preferred if available.** Use [Continue with ChatGPT](https://developers.openai.com/siwc/website) through a registered website client. OpenAI currently limits [identity-only registration](https://developers.openai.com/siwc/request-client-id) to selected partners. Verify eligibility before building this path. The [open-source plan integration](https://developers.openai.com/cookbook/articles/sign-in-with-chatgpt) is a different authorization.

**Alternative for a first release.** Use Clerk for Remote accounts, with a passkey or a supported social provider. Keep Skydive signed into ChatGPT separately on the Mac. Ask for product approval before choosing the provider. Do not merge identities just because email addresses match.

## First connection

```mermaid
sequenceDiagram
    participant P as iPhone
    participant B as Account service
    participant M as Mac
    M->>B: Browser sign-in, register stable host ID and public key
    P->>B: Same account, register a device public key
    B->>M: Request this phone’s approval
    M-->>B: Owner approves the matching short code
    B-->>P: Verified Mac identity, candidate URLs, one-use grant
    P->>M: Verify host, redeem grant with proof of device key
    M-->>P: Short-lived scoped session
    P->>M: Open authenticated idle WebSocket
    Note over P,M: No microphone capture while idle
    P->>M: Tap microphone and request voice
    M-->>P: Ready only when Skydive reads BlackHole
    P->>M: Send live audio until muted
    M-->>P: Confirm received duration
```

- Use authorization code with PKCE, state and nonce. Bind each account to verified issuer, client and subject. Keep provider tokens and confidential client secrets on the backend. Bind a Mac sign-in transaction to the initiating app through a single-use browser handoff.
- Use a stable app origin, a secure HTTP-only app session cookie, an exact origin allowlist and a non-exportable device key. A private browser window or cleared browser storage may require another approval.
- Bind each one-time grant to the host, device key, expiry, audience and scopes. The Mac checks the approval and replay state before issuing a session. Separate scopes for display, voice and Stop. Keep screen sharing off until the Mac owner enables it.
- Verify the host before sending credentials, including after a network change. Use only trusted HTTPS routes reachable from Safari. Probe in parallel, prefer private connections, then fall back to a managed hostname. Avoid switching mid-utterance. Never replay audio or commands on reconnect.
- Revoke sessions and end active streams on device removal or local pause. Distinguish a sleeping Mac, expired sign-in, missing permissions and a broken public endpoint. Verify actual endpoint health, not only the tunnel process. [T3’s connectivity checks](https://github.com/pingdotgg/t3code/blob/29fd5c7892f8c268ff016396c035216652230806/apps/server/src/cloud/ConnectReachability.ts#L153-L185) distinguish DNS failures from connector outages.

## Permissions and first run

| Moment | User action | What Remote checks |
| --- | --- | --- |
| First launch | Open the Mac setup window | Existing grants, correct app copy, Skydive running and current input |
| Preview | Choose Share on the Mac | Screen Recording permission, then explicit sharing for this session |
| Voice | Set up BlackHole, open Skydive | Input route, Skydive’s own mic permission and active listener |
| Automatic voice and Stop | Approve Remote once in Accessibility or Device Control | Only needed for actions that manipulate Skydive’s UI |
| First microphone tap | Allow the site to use the phone microphone | A warm connection never captures before this tap |

Use a single signed Mac app with a consistent signing identity and bundle identifier across releases. Minimize permission prompts by requesting them only for chosen features. A browser account cannot grant macOS permissions. Do not change the Mac’s default input silently. Leave a clear way to restore the built-in mic.

## Performance checks before launch

Measure median and p95 for tap to ready, time to first audio on the Mac, first visible frame and frame age. Test same Wi-Fi, cellular, waking the Mac and switching networks. Compare cold and warm sessions. Use timing and error counters only. Keep audio, screen contents, tokens and raw request bodies out of logs.
