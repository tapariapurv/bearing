# Bearing

A free, open source focus and planning app for the Mac. Set goals, block time for them, focus with timers and music, and get coaching from the AI of your choice. It lives in a window and in your menu bar.

Bearing has no subscription, and you don't need an account on a Mac. Your data stays there unless you sign in with Google to sync it. The [privacy policy](PRIVACY.md) says what is uploaded.

Bearing is an independent project inspired by the goal-to-calendar workflow of paid productivity apps. It isn't affiliated with any of them.

## Features

- **Goals:** a personal compass, 12-week seasons, color-coded goals, a weekly trajectory chart with on-track, adjust and off-track bands, and a plan strength score.
- **Menu bar:** your next block and timer, one capture field for tasks, notes and journal entries, today's schedule, tasks and goal progress, plus music and blocking, without opening the window.
- **Week:** drag tasks onto a calendar to time block them. Two-way sync with Apple Calendar and Google Calendar.
- **Tasks:** local tasks, or two-way sync with Todoist using your own API token. Settings also connects 19 other services, including Google Tasks, Microsoft To Do, Planner, Jira, GitHub and Slack. Type tasks the way you'd say them, such as "draft 1 by next Tuesday 5pm for MakerWorks p1" or "review notes every Monday", and Bearing sets the due date, time, class or project, priority and repeat, worked out on your Mac. Repeating tasks move to their next date when you check them off.
- **Calendar goals:** choose what an event counts toward. For a repeating event, apply it to just that event, that event and the ones after it, or all of them.
- **Focus:** stopwatch, countdown and Pomodoro timers, a menu bar timer, a floating timer that stays above other apps, and session quality scores.
- **Sound:** 25 bundled tracks, mixable soundscapes (noise and nature), your own music folder, or Spotify and Apple Music control.
- **Blocking:** closes distracting apps and blocks websites during focus, with a delayed exit so you can't quit on impulse.
- **Coach:** direct but kind AI coaching for goals, planning and reviews.
- **Journal and Capture:** daily prompts, plus voice brain dumps of up to 90 minutes transcribed on your Mac. You can paste or import notes from tools like Wispr Flow.
- **One thing:** choose what would make today count. Bearing adds it to your tasks and holds time for it.
- **Just five minutes:** a five-minute start for when you don't feel like it. The timer keeps counting if you carry on.
- **Weekly review:** wins, things to improve, goal status, and time held for your top three.
- **Life check:** score ten areas of your life from 0 to 10 and see how the shape changes.
- **Siri and Shortcuts:** 33 actions for focus, tasks, planning, goals, reviews, notes and the coach.
- **Insights:** focus time by goal, session quality and recent sessions.

## Connect AI agents

Any MCP client can use Bearing, including Claude, ChatGPT, Codex, Gemini, Cursor and Grok, through a local server or a hosted one. Turn it on in Settings › Agents. Setup for each app is in [MCP.md](MCP.md).

## Install

Bearing runs on macOS 14 or later (Apple Silicon or Intel), iOS and iPadOS 18, watchOS 10, Windows 10 or 11, and Linux (x86-64, Ubuntu 22.04 or newer and similar). macOS and iOS 26 get the Liquid Glass look. Every app comes in English, Spanish, French, German and Hindi, and runs [plugins](PLUGINS.md). A Raycast extension ([raycast/](raycast/README.md)) adds tasks, shows your day and runs focus sessions.

**Windows:** download `Bearing-Windows.exe` from [Releases](https://github.com/tapariapurv/bearing/releases). **Linux:** download `Bearing-Linux.AppImage`, make it executable and open it, or install `Bearing-Linux.deb`. **Android 8 or later:** download `Bearing.apk` and allow installs from your browser. **Anything else:** open the [web app](https://bearing-planner.vercel.app/app/). They connect with a sign-in key from Settings › Agents › Windows and the web on your Mac or iPhone.

### Browser extension

Bearing Focus blocks distracting sites and YouTube Shorts while you focus, on a schedule or always. It works in Chrome, Edge, Brave, Arc, Opera, Vivaldi and other Chromium browsers: open `chrome://extensions`, turn on Developer mode, choose **Load unpacked** and pick the `extension/` folder. For Safari, run `extension/safari.sh`. It follows focus sessions from the Mac, Windows, Linux and web apps, and has its own timer.

### iPhone, iPad and Apple Watch

Bearing isn't in the App Store yet. With a Mac and Xcode, run `cd iOS && xcodegen`, open `Bearing.xcodeproj`, choose your own team under Signing & Capabilities, and run it on your phone. The Watch app installs with it. With a free Apple account, repeat this every 7 days.

### Mac

Download `Bearing.dmg` from [Releases](https://github.com/tapariapurv/bearing/releases) and drag Bearing to Applications. The app isn't notarized, so the first time you open it, go to System Settings > Privacy & Security and choose **Open Anyway**.

Bearing updates itself from 2.5.0 on. It checks for new releases in the background and installs them once their signature matches, and **Check for Updates…** is in the Bearing menu and in Settings > System. Versions before 2.5.0 need one manual download.

## Build from source

You only need the Xcode command line tools, not a paid developer account.

```bash
./build.sh --open   # build, install to /Applications, and launch
./build.sh --test   # run the tests
./build.sh --dmg    # build a disk image
android/build.sh    # build the Android app (needs the Android SDK)
```

## Set up the coach

The coach is free and built in. Choose what it runs on in Settings:

- **Bearing AI (the default):** runs on Claude through Bearing's server. It needs a Google sign-in, but no key, and costs nothing.
- **Local:** [Ollama](https://ollama.com), LM Studio, or any OpenAI-compatible server URL. Free, and a model on your Mac works offline.
- **Your own API key:** Anthropic, OpenAI, Google Gemini, xAI, Meta Llama, Mistral, DeepSeek, Groq or OpenRouter. Keys are stored in your Keychain. Providers charge for or limit API use on their own terms, and a chat subscription such as Claude or ChatGPT doesn't include an API key.

## Connect Google Calendar

In Settings > Connections, click **Sign in with Google**. Events go directly between your Mac and Google. Signing in also syncs your Bearing data to your other devices. See the [privacy policy](PRIVACY.md).

Google shows an "unverified app" warning until it has reviewed Bearing. Click **Advanced**, then **Go to Bearing**. Sign-ins are limited to 100 people until then.

Building from source? Create a free Desktop app OAuth client in the [Google Cloud console](https://console.cloud.google.com), then put it in `google-client.local` next to `build.sh`:

```
GOOGLE_ID=your-client-id
GOOGLE_SECRET=your-client-secret
```

## Limits

- Website blocking edits `/etc/hosts` through a small helper, which needs your admin password once. A browser using DNS over HTTPS can get around it.
- Because the app is ad-hoc signed, macOS may ask for permissions again after you rebuild it.

## Music credits

Thank you to the artists. The same list, with source links, is in Settings > Music Credits. Tracks were re-encoded to AAC, and CC BY 4.0 tracks are used under the [Creative Commons Attribution 4.0 license](https://creativecommons.org/licenses/by/4.0/).

| Track | Artist | License | Source |
|---|---|---|---|
| Ascending the Vale | Kevin MacLeod (incompetech.com) | CC BY 4.0 | [link](https://incompetech.com) |
| At Rest | Kevin MacLeod (incompetech.com) | CC BY 4.0 | [link](https://incompetech.com) |
| Clean Soul | Kevin MacLeod (incompetech.com) | CC BY 4.0 | [link](https://incompetech.com) |
| Dreamer | Kevin MacLeod (incompetech.com) | CC BY 4.0 | [link](https://incompetech.com) |
| Heartbreaking | Kevin MacLeod (incompetech.com) | CC BY 4.0 | [link](https://incompetech.com) |
| Long Note Four | Kevin MacLeod (incompetech.com) | CC BY 4.0 | [link](https://incompetech.com) |
| Long Note Three | Kevin MacLeod (incompetech.com) | CC BY 4.0 | [link](https://incompetech.com) |
| Lost Frontier | Kevin MacLeod (incompetech.com) | CC BY 4.0 | [link](https://incompetech.com) |
| Meditation Impromptu 01 | Kevin MacLeod (incompetech.com) | CC BY 4.0 | [link](https://incompetech.com) |
| Rising Tide | Kevin MacLeod (incompetech.com) | CC BY 4.0 | [link](https://incompetech.com) |
| Sovereign Quarter | Kevin MacLeod (incompetech.com) | CC BY 4.0 | [link](https://incompetech.com) |
| Touching Moments Two - Higher | Kevin MacLeod (incompetech.com) | CC BY 4.0 | [link](https://incompetech.com) |
| 2 Hour Delay | HoliznaCC0 | CC0 1.0 | [link](https://freemusicarchive.org/music/holiznacc0/winter-lofi/2-hour-delay-1/) |
| Anxiety | HoliznaCC0 | CC0 1.0 | [link](https://freemusicarchive.org/music/holiznacc0/only-in-the-milky-way-part-1/anxiety/) |
| April Showers | HoliznaCC0 | CC0 1.0 | [link](https://freemusicarchive.org/music/holiznacc0/spring-at-last-lofi-tape/april-showers/) |
| Boredom | HoliznaCC0 | CC0 1.0 | [link](https://freemusicarchive.org/music/holiznacc0/only-in-the-milky-way-part-1/boredom/) |
| Deja Vu | HoliznaCC0 | CC0 1.0 | [link](https://freemusicarchive.org/music/holiznacc0/only-in-the-milky-way-part-1/deja-vu/) |
| Fire Place | HoliznaCC0 | CC0 1.0 | [link](https://freemusicarchive.org/music/holiznacc0/winter-lofi/fire-place/) |
| First Snow.mp3 | HoliznaCC0 | CC0 1.0 | [link](https://freemusicarchive.org/music/holiznacc0/winter-lofi/first-snowmp3/) |
| Kids | HoliznaCC0 | CC0 1.0 | [link](https://freemusicarchive.org/music/holiznacc0/spring-at-last-lofi-tape/kids/) |
| Love | HoliznaCC0 | CC0 1.0 | [link](https://freemusicarchive.org/music/holiznacc0/only-in-the-milky-way-part-1/love-1/) |
| Sense Of Purpose | HoliznaCC0 | CC0 1.0 | [link](https://freemusicarchive.org/music/holiznacc0/spring-at-last-lofi-tape/sense-of-purpose/) |
| Snow Drift | HoliznaCC0 | CC0 1.0 | [link](https://freemusicarchive.org/music/holiznacc0/winter-lofi/snow-drift/) |
| Spring At Last | HoliznaCC0 | CC0 1.0 | [link](https://freemusicarchive.org/music/holiznacc0/spring-at-last-lofi-tape/spring-at-last/) |
| Winter Blues | HoliznaCC0 | CC0 1.0 | [link](https://freemusicarchive.org/music/holiznacc0/winter-lofi/winter-blues/) |

## License

The code is under the [MIT License](LICENSE). The bundled music keeps the licenses listed above.
