# EHKOAI user guide

[Install](#install-and-update) · [Dashboard](#dashboard) · [Chrome](#chrome-extension) · [Twitch and Kick](#twitch-and-kick) · [Gaming](#gaming) · [Privacy](#automatic-active-session-count)

## Install and update

[Official website](https://manicformania.com/) · [Setup guide](https://manicformania.com/#setup) · [FAQ](https://manicformania.com/#faq)

[Download EHKOAI for Windows x64 (.exe)](https://github.com/echo0086/EHKOAI/releases/latest/download/EHKOAI-Setup.exe)

[Release notes and checksums](https://github.com/echo0086/EHKOAI/releases/latest) · No GitHub account, access token or GitHub CLI required.

The installer is unsigned. Windows may show a warning. The first installation downloads approximately 2.5 GB of Qwen model data from Hugging Face and verifies its SHA-256. Upgrades reuse the verified model.

On a new Windows x64 PC, run **EHKOAI-Setup.exe**. Choose **Get Discord** in setup or the dashboard to open [Discord’s official download page](https://discord.com/download). Install the desktop client and sign in. EHKOAI includes its public application ID. You do not need a developer account, bot token or API key. If prompted, install the Microsoft Visual C++ x64 runtime for local AI.

Open **EHKOAI.exe** to view the dashboard. It starts the background rotator if needed. Close the window to leave the rotator running. If you run the offline setup, keep the installed folder together. Discord desktop must be open to show activity. EHKOAI retries when Discord is closed.

Other people viewing your shared Discord Rich Presence can use **Download EHKOAI** to open [www.manicformania.com](https://www.manicformania.com/) for downloads and setup instructions. You can also click the website link below the EHKOAI name in the Windows dashboard. This button is part of the activity card.

Select **Update** in the dashboard to check for a stable release. EHKOAI also checks GitHub at launch and every hour while running, including in the tray. A newer stable version opens a prompt. Dismissing it silences reminders for that version until you reopen the app. You can still use **Update** anytime. Choose **Yes** to download, verify, install and restart. Choose **No** to keep your current version. Upgrades preserve preferences and encrypted keys. For versions 2.3.0 and earlier, quit EHKOAI from the tray and run the latest installer.

## Dashboard

**Twitch** uses the game or category instead of title words. Connected channels refresh from Twitch about every 45 seconds. The visible channel category is a fallback. When no category is available, the app keeps the phrase generic. Title-based privacy checks remain active.

**Spot On includes the YouTube channel and a short title excerpt when available.** The extension reads the public video owner locally. EHKOAI adds the channel to the finished joke on your PC and omits the excerpt if space is tight. In Spot On, EHKOAI queries English Wikipedia by public channel name and caches results in memory. Only broad themes from matching YouTube entries can inform AI jokes. Missing matches leave the video and captions in charge. The channel field is never sent to Groq. Reload the unpacked extension at version 1.5.1 and refresh playing tabs. The public video ID stays on your PC and separates queues by video and current Chrome topic. Older extensions use the full title and channel instead. Discord confirmation consumes each joke. For recorded videos the extension reports estimated remaining playback seconds locally, adjusted for speed. EHKOAI budgets new jokes against the update interval and queued jokes, allowing 15 seconds for generation and eight seconds to display the final joke. Live streams keep normal refill behavior. For supported public YouTube videos and streams it picks up to four consecutive words from a local topic vocabulary. For example, a video about restoring a rusty power hammer could show “rusty power hammer” alongside a joke. If no safe snippet is available, it uses the usual topic or activity. Choose Balanced or Vague to avoid deliberately quoting titles.

- **Personality & style** changes the voice of AI jokes independently of the holiday. Choose **Default** for normal phrasing, **Shuffle** for a different voice per batch, or a fixed style such as Deadpan, Pirate or Nature narrator.
- **U.S. holiday theme** adds seasonal wordplay to AI statuses. **Auto** uses the next listed holiday on your PC’s calendar through the end of that day. Choose a specific holiday to keep it year-round or **Off** to disable themes. Changing the theme drops queued jokes. The current activity remains the subject.
- **Specificity** controls how much the phrase reveals on eligible pages. **Vague** sticks to the activity, **Balanced** keeps the original mix, and **Spot on** calls out a recognized topic when available. All three respect excluded pages. The examples in the dashboard are illustrative. Your choice is saved in %LOCALAPPDATA%\EHKOAI\specificity.txt.
- **Minimize to tray on close** is enabled by default. Click the tray icon to reopen the dashboard or right-click for pause, local AI and Quit EHKOAI. Quit stops both the dashboard and the worker. With the option off, closing the dashboard leaves just the worker running. Reopen EHKOAI.exe to access the controls again.
- **Start with Windows** uses a shortcut in your personal Startup folder to launch silently when you sign in. Turning this off affects future sign-ins and leaves the current session running.

- **Activity priority** chooses the first available source, starting with Games, Kick, Twitch, YouTube and Random jokes. Drag a row up or down, or focus it and use the arrow keys. The order saves automatically. A background stream can outrank a foreground game. Move Random jokes to the top for jokes only, or put it below the sources you prefer.
- Open **Settings** for monitor, caption, AI, Discord display and Windows options. Use **Back to dashboard** to return.
- **Monitor** follows the Windows primary display by default. Choose an individual display by number and resolution, or follow the foreground window across all displays. A disconnected selection starts the five-minute timeout. Display numbers may change after reconnecting hardware.
- **Status updates** controls online jokes and AI reactions, including optional Groq. Disable it to stop generating new statuses. Turning it off ends any active batch. The 30-second default can be changed to 15 seconds or 1, 2 or 5 minutes.
- **Pause AI during games** is off by default. Enable it to pause generation while a recognized game runs or a full-screen app is active.
- **Use public page titles** can be turned off to skip browser pages entirely. This leaves the last confirmed activity unchanged.
- **Pause updates** freezes the last activity until you resume. Restore defaults keeps an intentional pause in place.
- Settings save automatically under %LOCALAPPDATA%\EHKOAI\settings.ini. Session statistics and the last confirmed phrase are shared with the dashboard in memory. The counters start over when the background process restarts. The dashboard itself is excluded from activity tracking.
- Run EHKOAI.exe --background for startup without a window. Only one worker runs per Windows session. Installation is optional on the original computer, where the project is already set up.

### Rolling Discord statuses

EHKOAI requests **Watching Twitch**, **Watching Kick** or **Watching YouTube** for detected streams and videos and **Playing** for games and other activity. EHKOAI sends the same start time through text changes. Discord may briefly show zero before displaying elapsed time. Switching sources or clearing the activity starts a new session on the next status.

**Roll long statuses** in Phrase settings is on by default. In Spot On mode, when a status includes a channel name, Discord shows the channel on the first line and the status underneath. For Twitch and Kick, the first line reads **Channel | Game** when a game or category is available. Only the reaction rotates. For text over 26 characters, EHKOAI rotates short sections about every five seconds on the card and in the member list. If Discord rejects a rotation, EHKOAI waits five seconds before retrying and doubles the delay on repeated failures, up to one minute. Without a channel name, the card keeps the full phrase alongside those sections. Each part belongs to the same update and does not request another AI phrase. Discord controls clipping and refresh timing. A short update interval can replace a long phrase before the last part appears. Turn the switch off for a static status.

## Chrome extension

Start EHKOAI once after installation to register its local native messaging host. In Chrome open `chrome://extensions`, enable Developer mode, click Load unpacked and select `%LOCALAPPDATA%\Programs\EHKOAI\YouTube`. Refresh existing YouTube and Kick tabs. Leave this folder in place. The unpacked extension is not installed automatically. On upgrades click Reload in Chrome and refresh YouTube and Kick.

### YouTube playback and matching channels

Keep Use public page titles enabled. The companion watches playback on www.youtube.com only, including inactive tabs. Click its toolbar icon to toggle YouTube reporting. Hover over the toolbar icon for the playback or hold reason. ON indicates an eligible playing video, OFF means reporting is disabled and ! indicates a missing host. EHKOAI uses its current update interval and AI fallback. The dashboard priority order applies to both foreground and background playback. A stopped video is no longer a source, but the previous activity can remain until replaced.

**Matching live channels.** In Balanced or Spot On, EHKOAI matches the public YouTube live channel name to Twitch and Kick logins, ignoring case. Channel names alone cannot prove they belong to the same person. When both recaps are shared, the AI can combine recent topics from the three chats. Keep YouTube live chat open. The extension looks for repeated catalog terms in new public messages over 30 seconds and passes only a topic ID. Closed, inaccessible or quiet chat contributes nothing. Vague mode skips merging.

For YouTube live, a shared Twitch or Kick feed can supply the game. Spot On shows **Channel | Game**. If the two feeds disagree, EHKOAI leaves the game out. Ordinary uploads do not use other platforms’ chats or games.

The extension reports public video titles, channel names, video IDs, remaining time, live flags, display coordinates and matching chat topic IDs to the local app. It does not transmit chat messages, viewer names, subtitle text or audio. Turn off public page titles to disable playback detection. Pause updates for sensitive material.

### Chrome Live Caption

Turn on Live Caption under Chrome → Settings → Accessibility, then enable **Use Chrome Live Caption** under EHKOAI → Activity tracking. This is off by default. Use the English Chrome interface, public page titles, AI and Balanced or Spot on. Keep the public stream selected in a non-minimized Chrome window on the chosen display. You can work in another window. Keep the caption bubble visible and only one Chrome tab playing audio. The dashboard shows the connection state even between recognized topics. Kick and Twitch require recap sharing. YouTube and Kick still need the playback extension. Chrome Live Caption is the only caption source. You can leave player subtitles off.

The Windows reader checks the active URL and reads changing caption lines via Chrome accessibility. It matches English topics locally, without saving the transcript or recording audio. Recognized labels can inform Discord activity and, if enabled, Groq. It skips unidentified sources, multiple detected audio tabs and inaccessible captions. This depends on the Chrome accessibility layout. Turn the EHKOAI switch off to stop reading the bubble.

## Twitch and Kick

Each platform keeps up to ten channels. With auto-add on, watching a new stream when the list is full replaces the first saved channel and adds the new one at the end. Revisiting a saved channel keeps its place. Manual additions never remove channels.

Choose **Stream recaps** to open separate Twitch and Kick tabs. Existing Twitch authorization stays in place. Each platform has its own saved channels, connection, sharing consent and humor preferences.

In **Kick**, enter up to ten public channel slugs separated by commas or enable auto-add. Click **Connect**, sign in at Kick, then paste the one-time pairing code from the EHKOAI connection page into the Kick tab and choose **Finish connection**. Never paste developer credentials here. Add channels while connected or edit the list and save. Disconnect pauses listening. Forget session removes saved Kick preferences and revokes the relay session when online.

The official Kick integration uses an app subscription for public chat, so saved channel recaps can run without open tabs while EHKOAI is connected. The EHKOAI relay processes public chat and temporarily buffers filtered text for the desktop. It does not store chat author IDs. Only recent messages are fetched. The desktop builds rolling ten-minute summaries. Sharing a Kick recap in Discord is optional. Groq, if enabled, can receive selected topics and game clues.

For playback detection, reload **EHKOAI · YouTube and Kick** version 1.5.1 in Chrome, allow access on kick.com, refresh the playing stream and turn on public page titles in EHKOAI. A foreground Kick player can auto-add the channel. Background playback is supported. Spot On includes the channel and game when available. Open your Kick avatar menu during playback to refresh progress toward the next level and the daily reward claim streak. A dash means a value was unavailable. The extension reads these two labels from your own open profile menu. Those numbers stay on the PC.

For Kick, enable **Use Kick recaps for Discord status**. Chrome Live Caption can inform reactions alongside chat and game context. For non-game streams, the local recap adapter can use matching chat and caption pairs. The detailed summary covers ten minutes.

### Live stream dashboard

Kick and Twitch recaps show the public audience, stream uptime, recent mood, filtered messages per minute and the last two detected events. A dash means metrics are unavailable. The title contributes only a recognized topic from a fixed list. Recent topics, reactions and high chat energy can guide AI recap prompts. Vague mode omits specific evidence.

Hype (0–100) compares the last 20 seconds of filtered chat with the preceding 80 seconds and weighs recognizable cheers and laughter, including supported emotes. Counts are estimates, especially for fast or sampled chats. AI confidence describes input coverage, not a calibrated accuracy probability. High means a recurring chat subject and a caption topic are detected, Medium means one, and Low means neither. Filters and sharing settings still control what can be used.

In Balanced or Spot On, chat surges, reaction waves, viewer milestones and category changes can trigger an early AI request for the current shared stream. An event expires in 45 seconds. Early updates wait at least 20 seconds after a status and 90 seconds after another event update. The normal timer remains in effect otherwise.

Kick recaps show the current caption topic and rolling chat topic separately. Hover over the dashboard recap for chat details. When Discord confirms an AI status for the selected stream, the recap shows the caption topic and chat reaction supplied to the model, including the main chat subject when supplied. The trained label appears only for confirmed adapter output. These inputs can differ from live detections. Vague excludes specific topics. The display uses screened labels and never shows raw chat or transcripts.

Top Mentions excludes emote tags, Twitch emote fragments and the words `emote` and `emotes`. Recognized reactions such as KEKW and LUL still contribute to mood.

## Twitch recap

Select **Twitch recap** and enter up to 10 channel names separated by commas. Select **Connect**, then **Authorize** and approve read-only access on Twitch. One sign-in covers the channels. Each has a separate rolling recap of new messages. Closing the recap hides it and leaves listening active. To follow more streams while connected, enter additional names next to **+ Add channels** and press Enter. Each successful addition is saved immediately and shares the current sign-in.

The main dashboard shows a live recap below Last Confirmed Activity when the detected stream matches a connected channel. It refreshes every three seconds, independently of Discord sharing. Pausing detection or disabling public page titles hides the card.

**Auto-add Twitch channels I view** is optional and off by default. In Twitch recap, turn it on and connect if disconnected. You can start with an empty list. With public page titles on, leave a public channel stream in the foreground on the selected display through detection. EHKOAI saves the channel and joins its chat, up to ten channels total. Turning this off stops new additions and keeps existing channels. To remove a channel, disconnect, edit the list, and save. Discord sharing also applies to newly added channels when enabled.

**Use Twitch recaps for Discord status** is off by default. When enabled, EHKOAI uses the chat reaction for a connected Twitch channel open on the selected display. Public page titles must be enabled. Spot on includes the channel login, game and reaction. Balanced omits the login. Vague keeps it general. If no clear theme emerges, the usual game-based phrases continue. The local model uses the leading reaction, mood, humor style and recurring terms from a curated vocabulary. It can suggest a new theme and mood grounded in those terms. It never receives raw chat, viewer names or the channel login. The app adds the game and streamer separately. Only AI-generated jokes can be sent.

When switching streams, Discord keeps the last confirmed phrase until a replacement is ready. The live recap follows the new channel independently. Disabling recap sharing, disconnecting Twitch, pausing, disabling page titles or changing specificity clears a shared recap.

Top mentions include single words and adjacent two- and three-word phrases from the local topic vocabulary. Each mention counts once per message and needs two separate messages. Shorter overlapping mentions are suppressed when a longer phrase wins. Phrase ranking gives pairs a 25% bonus and triples a 50% bonus, with the same time decay as single words.

Laughter (including KEKW, LUL and LMAO) counts at quarter weight for mood and fades by half every 45 seconds. It can headline a recap only when no recurring topic wins and it accounts for at least 60% of weighted chat across at least three messages.

**Twitch player.** Select **Open Twitch player** for embedded playback with chat and game context. For Chrome Live Caption, watch the stream in Chrome instead. The embedded player uses Microsoft Edge WebView2 and a separate browser profile.

**Game context** drives punchlines in Balanced and Spot On. Local AI and Groq use the game name and screened game mechanics as the main subject. The local game adapter is trained on synthetic examples. Chat or captions can add a twist when relevant. A game joke can stand alone without a chat prefix. Matching YouTube live streams can use the game from Twitch or Kick. Common categories and games have local summaries. For other public game names, an English Wikipedia summary lookup runs in the background. Only the game name is queried, never chat, the streamer login or the stream title. Wikipedia sees the connection and requested game. EHKOAI extracts gameplay concepts from matching pages and caches the result in memory. If offline or unmatched, the usual status generation continues. Vague mode skips this lookup.

**Channel humor** adapts to the recent mix of reactions, halving the weight of each comment every two minutes. After a Twitch status appears, open Twitch recap and choose **More like this** or **Less like this**. Your ratings adjust how often dry, playful and dramatic humor is used for that channel. Only preference scores persist with the encrypted channel list. Removing a channel and saving clears its scores. Chat trends stay in memory and reset on disconnect. The Qwen model weights are unchanged.

**Disconnect** pauses listening and keeps the saved sign-in. Remove names from the list and choose **Save channels** to delete individual channels. **Forget session** deletes the local sign-in, list and sharing preference. You can revoke access separately in Twitch Connections.

Windows encrypts the saved authorization and channel preferences for your Windows user. Active sessions resume when the dashboard starts, including tray startup. Twitch may require you to authorize again. Earlier versions did not save sign-ins. The recap can show two recurring discussion details, such as dodge timing and healing advice. There are 63 specific topics with alternate status openings. Questions only count toward a topic when they contain a recognizable subject. Details need at least two matching comments. Statuses use the strongest detail when available. Recaps keep rolling counts of English keywords and reactions in five-second intervals for ten minutes per channel and can miss sarcasm, emotes or unsupported topics. Message text and recaps are not saved.

## Gaming

**Fullscreen games** get priority on the selected monitor when AI generation and Use public page titles are enabled, Pause AI during games is off, and specificity is Balanced or Spot On. Spot On includes the game name. Switching windows or leaving fullscreen restores the usual activity selection. A final foreground check prevents a pending game status from posting after you switch away.

EHKOAI matches the active executable to the installation directory in a local Steam manifest. Steam receives the numeric app ID. A list of recognized game executables also supports games outside Steam. If needed, English Wikipedia receives a recognized public game name. Only screened game mechanics, built-in descriptions and the public game name are used for generation, including when Groq is enabled. Paths, screen contents, and raw window titles are never sent for game lookup. Results are cached for the session. Unsupported or inaccessible games may use generic activity detection.

By default, AI generation is enabled during gameplay, including full-screen games and Revolution Idle. Qwen runs short batches using two cores (preferring efficiency cores) at idle priority. Local-only mode refills at five remaining phrases. With Groq enabled, the shared cache holds three phrases and refills at one, including during local backup. If a new context has no matching jokes, stale phrases can be discarded before generating for that context. Refills append to the remaining queue. Slow browser windows are given a cooldown before another page scan. Switching off AI or explicitly pausing it for games skips the additional wait.

The worker checks load every half second. It pauses generation when CPU usage reaches 55% or available memory falls below 8 GiB. Twitch batches have up to 45 seconds to finish a punchline. Other batches time out after 24 seconds. Balanced and Spot On use the strongest screened Twitch chat topic as a prompt cue. Twitch recap jokes stay queued until Discord confirms them. When a game summary is available, only matching chat and caption words help select the game details. EHKOAI prefers jokes that connect two of those details. Chat and caption topics can stay in use for up to two minutes while the live dashboard keeps updating. The source, game, sharing settings and any required caption connection must still match. The benchmark measured a possible frame-rate cost when Qwen is active.

## Optional Groq Free

Use **Settings → Groq AI** to connect or toggle Groq. Turning it off cancels cloud generation, clears queued phrases and keeps the encrypted key for later. With **Status updates** enabled, Qwen runs locally instead. To replace or remove a key, run Groq-Setup.ps1 with Windows PowerShell. Create a key on a Free organization without billing at https://console.groq.com/keys and enter it only in the masked dialog. The models endpoint checks access, not your billing plan. Do not upgrade this organization or use a paid key. Windows DPAPI protects the saved key under your user account. Choose Use local only in the same dialog to remove it. No key is bundled.

The worker sends screened activity types, game names and topic or mood clues to Groq, without raw chat, full titles, account IDs or screenshots. Groq processes this data under its own policies. Local generation remains the default without a key. The worker requests only enough jokes to fill the three available slots and counts attempts in a rolling 24-hour window (100 maximum on this PC). Groq can enforce lower limits. Local generation takes over during cooldowns, network outages and provider errors. Only request timestamps and backoff time are stored in groq-usage.json.

## Automatic active session count

Starting in 2.5.2, the background worker sends a random session ID to www.manicformania.com over HTTPS every 90 seconds, even when Discord activity is paused. There is no in-app switch. Quit EHKOAI from the tray to stop check-ins. Each worker launch creates a fresh ID in memory. The app ignores the older 2.5.1 opt-in file.

The check-in body contains only the random ID. HTTPS encrypts it in transit. The host receives normal connection metadata such as an IP address. The counter stores a hash and the last check-in time. Sessions stop counting after five minutes and expired entries are removed on the next counter request. Restarting can briefly count two sessions. The total includes check-ins from 2.5.1 users who enabled the feature.

## How EHKOAI selects a status

When no recognized fullscreen game takes priority, an eligible Twitch stream on the selected display takes priority over other apps. If several are open, the focused stream wins, followed by other open Twitch windows and then previously verified background tabs. A hidden tab must have been recognized while visible and must remain identifiable through Windows accessibility. Closed, private and unverifiable tabs are skipped. The app checks for an open stream, not whether audio or video is playing. Disable Use public page titles to stop Twitch detection.

**Random jokes** uses finished jokes up to 60 characters. Set **U.S. holiday theme** and **Personality & style** under **Status style**. EHKOAI looks for both selections together, then the style alone, then the holiday alone. A single matching joke qualifies. It skips the previous line. Default uses the holiday if available, then the general collection. Auto resolves the next holiday on your PC. Shuffle chooses a new style for each confirmed joke. The dashboard shows which selection matched.

EHKOAI searches [icanhazdadjoke](https://icanhazdadjoke.com/api) with preset keywords for your selected holiday and style and checks reviewed entries from the [EHKOAI online collection](https://github.com/echo0086/EHKOAI/tree/v2.5.9/jokes). Keyword results are cached in memory for an hour. Dad jokes also requests a random page. The request contains no activity, chat, captions, or identifying account details. The site sees normal network information including your IP address. EHKOAI keeps results in memory, filters for length and content, then chooses randomly. Only spacing, capitalization and punctuation may change. If no lookup result is available it retries. Neither AI provider writes these jokes.

**Random jokes** is enabled and ranked last by default. Turn it off to clear activity after five minutes without a game, stream or video. The **Status updates** switch controls both online jokes and AI reactions. If there is no usable result for five minutes, the previous activity clears. Manual pause suspends detection and resets the timer. For a window spanning displays, Windows uses the monitor containing its largest area. On the primary display EHKOAI checks the active app and, on the supported public pages, its topic. For shared Twitch and Kick streams running on local AI, EHKOAI can prepare a reaction up to 18 seconds before rotation and rechecks the source before delivery. If no usable AI line is ready, EHKOAI retries and clears the old status after five minutes of waiting. The configured update interval runs from the last published status. Discord may still show the app name on the expanded profile.

- LocalAI.ps1 selects safe topic clues, prompts Qwen, screens the result and caches lines in memory. It keeps at most 20 phrases in local-only mode or three with Groq enabled across all contexts and tracks the last 50 AI jokes to avoid exact repeats. The worker can use the first screened line while generation continues. It targets three usable lines per batch and spaces starts at least 18 seconds apart with five seconds of rest after generation.
- EhkoCpu.cs checks the processor topology and system load. Qwen is restricted to two cores (preferring efficiency cores) with below-normal scheduling. The CPU-only runtime starts for each batch and exits afterward. It does not run a web server.
- DiscordPhrases.ps1 handles topic detection, privacy checks and Discord delivery.
- The model sees the activity type and locally selected vocabulary from approved titles, never an entire page, private messages, credentials or a screenshot. Avoid putting sensitive data in public titles. The output filters are heuristic and can make mistakes. Accepted lines are automatically shared with Discord.
- For privacy, status diagnostics contain timing, source, batch counts and acknowledgment flags, without raw titles or generated text.

## Maintenance

- If statuses stop, check Status updates and the dashboard’s model state.
- To disable startup, switch off **Start with Windows** in the dashboard.
