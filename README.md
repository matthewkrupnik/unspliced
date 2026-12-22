<img src="OpenCast/Resources/Assets.xcassets/AppIconPreviews/AppIconPreview-Ember.imageset/AppIconPreview-Ember-light@3x.png" alt="Unspliced app icon" width="96">

# Unspliced

**Unspliced** is a native iPhone and iPad podcast app that skips the ads. Your phone transcribes an episode, Unspliced finds the ad breaks in the transcript and skips them, and one tap undoes a skip. It works with any RSS feed.

No account. No tracking. No ads of our own.

Unspliced is a fork of [opencast](https://github.com/connlark/opencast) by Connor Larkin. Internal names (targets, modules, bundle IDs `mk.lan.opencast*`, the `opencast://` URL scheme) keep the opencast name so upstream changes still merge cleanly.

## Why Unspliced

| skips the ads | yours |
| :--- | :--- |
| **Transcribed on your phone.** Download an episode and Unspliced transcribes it on device with Apple Speech, the built-in Whisper model, or NVIDIA Parakeet (an optional, more accurate download), then marks every promo and sponsor read on the timeline and in the transcript. | **No account, no tracking.** No login, no analytics SDK, no ads of our own. Subscriptions and progress sync through your private iCloud when you turn it on. |
| **Skipped, with an undo.** High-confidence breaks skip automatically and a small red pill says "Skipped promo. Tap to undo." Borderline sponsor reads are marked, never skipped. | **Any RSS feed.** Find a show in the directory or paste its feed URL. Nothing between you and your subscriptions rearranges them. |
| **Reads the episode.** Tap-to-seek transcripts with follow-along highlighting, full-text search across everything ever said in your library, generated chapters and summaries with your own AI key (optional), and Voice Boost. | **Native throughout.** SwiftUI on iOS 27, CarPlay and Siri, Up Next, smart playlists, sleep timer, per-show intro and outro skip, OPML, downloads, app icons. MIT-licensed. |

![Four app screens: Now Playing with a skipped promo, the Sound Lab, a transcript with a flagged sponsor read, and the Library](Screenshots/readme-showcase.png)

## Privacy, plainly

Unspliced has no ads, tracking SDKs, or account sign-in. Subscriptions, listening progress, and playlists can sync through your private iCloud database; caches and downloads remain on your device.

Audio never leaves your device, but finding ads sends the episode's transcript text, with the episode and podcast titles, to an AI service:

- **Without a key**, it goes to Unspliced's ad detection server, which passes it to OpenAI or Google Gemini and deletes the job within 24 hours. A daily limit applies.
- **With your own Google Gemini or OpenAI key** (Settings › AI Services), it goes straight from your device to that provider. Chapters & Summary works only this way.

Read the [privacy policy](https://unspliced.mkcs.dev/privacy) for more.

## Build from source

You will need macOS, Xcode 27 or later, Swift 6.4, and an iOS 27.1 or later simulator.

```zsh
git clone https://github.com/matthewkrupnik/unspliced.git
cd unspliced
open opencast.xcodeproj
```

Select the `OpenCast` scheme, choose an iPhone or iPad running iOS 27.1 or later, and press Run. A simulator build does **not** require a Cloudflare deployment: RSS, the local library, playback, downloads, Voice Boost, and local persistence are all part of the app checkout.

To connect the optional services, copy `Config/Secrets.xcconfig.example` to `Config/Secrets.xcconfig` (git-ignored) and set the hosts, without `https://`:

- **Ad detection without a listener key**: `AD_ANALYSIS_WORKER` is your own deployment of [`Server/AdAnalysisWorker`](Server/AdAnalysisWorker/README.md). Release builds authenticate with App Attest, which needs a physical device; Debug builds and simulators use the worker's bearer token in `AD_ANALYSIS_CLIENT_TOKEN[config=Debug]`. Left blank, ad detection asks for a key in Settings › AI Services.
- **New-episode notifications**: `NOTIFICATIONS_WORKER` is your own deployment of [`Server/NotificationsWorker`](Server/NotificationsWorker/README.md) and [`Server/FeedPollingWorker`](Server/FeedPollingWorker/README.md). The app registers with App Attest and APNs, which needs a physical device.

The Parakeet model downloads from Hugging Face at a pinned revision and is checked against pinned hashes.

<details>
<summary><strong>Running on a physical device</strong></summary>

Use your own Apple development team and unique bundle identifiers for the app, both notification extensions, and the `OpenCastWidgets` extension. Update the iCloud container to one your team controls and enable Siri for the App ID and provisioning profile. Create an App Group owned by your team and enable it for both the app and widget. Replace `group.mk.lan.opencast` in the three app entitlement files under `OpenCast/Resources/`, in `OpenCastWidgets/OpenCastWidgets.entitlements`, and in `ResumeWidgetSnapshot.appGroup` (`OpenCast/Widgets/ResumeWidgetSnapshot.swift`) with the same group identifier. CarPlay audio is granted by Apple per team; remove `com.apple.developer.carplay-audio` from the selected entitlements file if your team does not have it. Private Cloud Compute is granted per team the same way and backs transcript Recap and Ask. The entitlement files leave `com.apple.developer.private-cloud-compute` out and `OpenCastPrivateCloudCompute` in `OpenCast/Resources/Info.plist` is `false`; if your team has the capability, add the entitlement and set the key to `true` together. Without the entitlement, iOS still reports the model as available and a request crashes inside Foundation Models, so the key must never be `true` without it. While it is `false`, Recap and Ask are hidden.

</details>

## Project map

| Area | What lives there |
| --- | --- |
| [`OpenCast/`](OpenCast/) | SwiftUI app, SwiftData stores, playback and feature UI, resources, and platform integrations |
| [`OpenCastNotificationService/`](OpenCastNotificationService/) and [`OpenCastNotificationContent/`](OpenCastNotificationContent/) | Rich new-episode notification extensions |
| [`OpenCastWidgets/`](OpenCastWidgets/) | Resume-playback Home Screen widget, sharing a local snapshot with the app |
| [`OpenCastCore`](Packages/OpenCastCore/) | Podcast domain types, RSS parsing, feed identity, and directory search |
| [`OpenCastAnalysis`](Packages/OpenCastAnalysis/) | Ad detection and Chapters & Summary pipelines, and the Gemini and OpenAI transports for listener keys |
| [`OpenCastPlayback`](Packages/OpenCastPlayback/) | AVFoundation playback, remote commands, and Voice Boost integration |
| [`OpenCastTranscription`](Packages/OpenCastTranscription/) | Apple Speech, vendored WhisperKit, and Parakeet (through FluidAudio) transcription |
| [`OpenCastVoiceBoost`](Packages/OpenCastVoiceBoost/) | Native Swift/C voice-processing library and lab tools |
| [`Server/`](Server/) | Optional Cloudflare Workers, and upstream's opencast website |
| [`CloudflarePages/`](CloudflarePages/) | Unspliced's privacy and support pages, served from `unspliced.mkcs.dev` |

The app is intentionally native-first: SwiftUI, Observation, SwiftData, AVFoundation, MediaPlayer, CloudKit, and first-party DSP. The Swift code uses Swift 6 strict concurrency.

## Optional services

The app can use these self-hosted Workers. The others in `Server/` come from upstream and the app does not call them.

| Capability | Setup guide |
| --- | --- |
| Ad detection without a listener key | [`AdAnalysisWorker`](Server/AdAnalysisWorker/README.md) |
| New-episode notifications | [`NotificationsWorker`](Server/NotificationsWorker/README.md) and [`FeedPollingWorker`](Server/FeedPollingWorker/README.md) |

## Support

Need help using the app? See [unspliced.mkcs.dev/support](https://unspliced.mkcs.dev/support) or email support@mkcs.dev.

## License

Unspliced and opencast are both available under the [MIT License](LICENSE); the fork keeps opencast's copyright notice and adds its own. Licenses for third-party code and models bundled in or downloaded by the app are shown under Settings › About › Acknowledgements and kept in [`OpenCast/Resources/Acknowledgements/`](OpenCast/Resources/Acknowledgements/). _Vendored components retain their own attribution and license files._
