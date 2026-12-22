# Living Dex App Privacy label

Answers for App Store Connect, App Privacy section. Apple does not expose this section through the API; `store/app-privacy.json` holds the same rows and is applied with `asc web privacy plan`, `apply` and `publish` (ops/runbooks/submissions-and-review.md). It matches `Resources/PrivacyInfo.xcprivacy` and the policy at https://midgarcorp.cc/legal/living-dex/privacy/ (source: `web/midgarcorp/src/content/legal/living-dex/privacy.html`, last updated 23 October 2026). The Privacy Policy URL on the app info (`store/metadata/ios/app-info/en-US.json`) and the policy and terms links in the description (`store/metadata/ios/version/1.0/en-US.json`) move from the `mako.midgarcorp.cc` addresses to the midgarcorp.cc ones with this release; `midgar listing` pushes them and, under the `metadata_edit` policy, only with the founder at a terminal. The old addresses redirect to the new ones, because mako answers them with a 301. The support URL stays on mako, because the Midgar site has no support page for the app.

## Top-level answers

- Do you or your third-party partners collect data from this app: Yes.
- Data used to track you: none. No data type is used for tracking. The app asks for no tracking permission and `NSPrivacyTracking` is false with no tracking domains.
- Privacy policy URL: https://midgarcorp.cc/legal/living-dex/privacy/

## Data types collected

| Data type (Apple) | Linked to the user | Used to track | Purpose | What it is in Living Dex |
| --- | --- | --- | --- | --- |
| Photos or Videos | Yes | No | App Functionality | The photo of a capture, shrunk to 1,536 pixels, sent to mako and on to Google (Gemini) to name the organism after the person allows cloud identification. mako keeps no copy; it is declared as linked because it travels with the anonymous account key. New with the bug board: also the pictures a person attaches to a report, up to four at a time, without their metadata, linked to the Midgar ID and deleted after 180 days at the latest. |
| Location, Coarse Location | No | No | App Functionality | The sighting's coordinates rounded to about 11 km, and the centre of a 55 km grid cell for the Nearby list, sent to the Living Dex worker, which stores nothing. No account key or Midgar ID goes with them. |
| Contact Info, Email Address | Yes | No | App Functionality | Only when the person links Sign in with Apple: the address Apple provides, possibly a private relay. |
| Identifiers, User ID | Yes | No | App Functionality | The anonymous account key mako issues for the credit balance and Pro status, and the random Midgar ID, kept in iCloud Keychain and shared with Midgar's other apps on the person's devices. The Midgar ID goes to `api.midgarcorp.cc` (the identity service), rides on mako calls so mako can link it to the account, and authorizes the portal's "Your Midgar" panel. (New with this release.) |
| Identifiers, Device ID | Yes | No | App Functionality | The app reads no advertising identifier and no vendor identifier. The first mako account is created with a DeviceCheck token that mako checks with Apple, which answers only yes or no; the app also keeps a random per-install id in the Keychain. MidgarKit's App Attest key id, per app and per device, stored with the Midgar ID when the ID is created or joined. App Store and TestFlight builds use App Attest's production environment whether or not the app has the App Attest entitlement (Apple, App Attest Environment entitlement), so released builds create it. |
| Purchases, Purchase History | Yes | No | App Functionality | The App Store transactions of Living Dex Pro and credit packs, verified by mako from the signed App Store transaction and recorded against the account and the Midgar ID, so the purchase history stays linked, and the credit ledger of identifications and field entries. |
| Usage Data, Product Interaction | No | No | Analytics | The anonymous More Apps card events (opened, shown, tapped) that the portal sends to `api.midgarcorp.cc/v1/signals` through MidgarKit's anonymous signals client, with no Midgar ID, device identifier or `Authorization` header. Reading "Your Midgar" sends no event. (New with this release.) Through the same anonymous client the app also counts which of its features are used in a week, whether the install is free, on a trial, paying or lapsed, how soon after installing its main use was first reached and which version of a screen under test was shown, and, held back for six to forty-eight hours and counted one fact at a time, what led up to a purchase or to a renewal being turned off. Each is a word from a fixed list; none carries an identifier. |
| Diagnostics, Crash Data | No | No | App Functionality | When the app crashes or freezes, MidgarKit sends one crash card to `api.midgarcorp.cc/v1/signals/diagnostics`: the kind of fault, the code addresses on the stack, the app build, the OS version and the device model, at most five a day. It holds no memory, no message text, no file path, no Midgar ID and no device identifier, and the request carries no `Authorization` header. A TestFlight or development build sends none, and turning Usage Counts off in the app's settings stops it. |
| Diagnostics, Performance Data | No | No | App Functionality | Daily numbers from MetricKit, sent as anonymous counts through the same signals client: how long the app takes to start, how long it stopped responding, the memory it used and how often the system ended it. Usage Counts turns them off too. |
| User Content, Customer Support | Yes | No | App Functionality | New with the bug board (MidgarKit 4.28.0, decision D70): what a person writes in Report a Problem, the answers they get, and whether they pressed Me Too on a known problem, sent to `api.midgarcorp.cc/v1/board` with the Midgar ID and only when the person sends it. Kept until the person deletes it, or a year after the last thing that happened in it. A copy goes to a private GitHub repository under an id of its own, without the Midgar ID, and to Anthropic's Claude only after the person said yes to that on the board. Publish it before the first version that has the board goes on sale. |
| Diagnostics, Other Diagnostic Data | Yes | No | App Functionality | New with the bug board: the facts that go along with a report, shown to the person before they send it: the app's version and build, how it was installed, the system version, the device model, the language, the text size, the accessibility features in use, the kind of connection, Low Power Mode, what was bought in the app, how the person came to the page and, when they came from a crash's message, that crash's fingerprint. |

Everything else is "Data Not Collected".

## Data types answered "not collected", and why

- Contacts, Browsing History, Search History, Sensitive Info, Health & Fitness, Financial Info: none.
- Precise Location: the app reads it on the device to tag a sighting, but only coordinates rounded to 11 km leave the device.
- Gameplay Content and Game Center data: reported to Apple's Game Center under Apple's policy, not collected by us.
- Other Diagnostic Data beyond what goes along with a report (row above): none. Only that, the crash cards and the daily performance numbers in the table leave the device; MetricKit's full reports never do. The log (`Library/Logs/livingdex.log`) stays on the device and is never uploaded unless the person exports it.
- Other Data: none.

## Check before the label is entered

- Every call to mako and to the Living Dex worker now goes through `api.midgarcorp.cc`; the legacy `mako.midgarcorp.cc` and `livingdex-worker.guitaripod.workers.dev` addresses are no longer used by this build, so the data collected is unchanged apart from the Midgar ID and the portal counts.
- The gateway forwards no credential to the worker: the worker is keyless and the calls carry only `X-App-ID` `livingdex`.
- Delete Account in the app deletes the mako account (`DELETE /v1/intelligence/v1/identity`) and then the local data. It does not erase the Midgar ID, which Midgar's other apps share; the policy gives the support address for that.
- Living Dex Pro and the credit packs are sold through MidgarStore and MidgarCredits: each purchase carries the Midgar ID as the App Store `appAccountToken` and is reported to the Midgar ledger, and mako verifies a pack's signed transaction before it credits the wallet. RevenueCat is no longer in the app; Purchase History stays linked to the account, as it was.

## Third-party SDK notes

- MidgarKit 4.3.1: `MidgarPortal` ships a manifest that declares Product Interaction for Analytics, not linked, matching the row above. `MidgarCore` (identity, HTTP, logging, signals) ships none and uses no required-reason API beyond the ones listed below. Anonymous signals send nothing else: MetricKit collection is not started.
- Cloudflare: hosts the gateway (`api.midgarcorp.cc`) and the services behind it, mako and the Living Dex worker, and may keep standard request logs (IP address) for a limited time; IP address is not a data type in the label.

## Required-reason APIs (in the manifest, not in the label)

- App: UserDefaults `CA92.1` (own settings), file timestamp `C617.1` (documents the person opens or exports).
