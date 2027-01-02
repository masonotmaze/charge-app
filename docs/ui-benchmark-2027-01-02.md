# Charge UI benchmark — January 2, 2027

**Goal:** make Charge as easy to use at 15% energy as it is at 100%. Keep the landscape, adaptive battery, six existing tabs, mascot, and widget themes distinctively Charge.

## Sample and method

The [Apple Canada top-free-apps feed](https://rss.marketingtools.apple.com/api/v2/ca/apps/top-free/100/apps.json) returned the following first 25 apps at **04:28 UTC on Jan 2 (11:28 p.m. Toronto time on Jan 1)**. Rankings change during the day; this is a frozen snapshot, not a popularity or quality judgment. Reviewed three publicly listed iPhone screenshots per app (generally screenshots 1, 3, and 5; for Netflix, 1, 3, and 4) via Apple's iTunes software lookup. Also reviewed Locket and Duolingo as separate references and compared Charge 1.6's repository screenshots and read the latest `codex/charge-16-ui` implementation. The screenshots predate its Jan 1 visual improvements.

**Rating rubric:** five-point scores for each of clarity (C: is the main purpose obvious?), hierarchy (H: what gets visual emphasis?), affordances (A: are next actions and controls legible?), and visual consistency (V: spacing, colour, typography, and controls). Sum divided by two gives a score out of 10. These are subjective **visual UI estimates** for the shown screens, not App Store ratings, live usability tests, accessibility audits, or claims about implementation quality. Some screenshots show marketing compositions rather than the full app; their scores are provisional. A higher score does not mean the app's underlying product is better or its engagement methods are appropriate for Charge.

## Ranked by App Store position, with UI ratings

| Rank | App | C/H/A/V | UI /10 | Visible strength and Charge takeaway |
|---:|---|:---:|---:|---|
| 1 | [Netflix Game Controller](https://apps.apple.com/ca/app/id6447582581) | 4/4/4/4 | 8.0 | Simple directional pad and colourful action buttons; prioritize one obvious interaction rather than more controls. Controller screenshots are tightly cropped. |
| 2 | [Muse from Meta](https://apps.apple.com/ca/app/id6760173601) | 5/4/4/5 | 9.0 | White space and task cards make suggested actions scannable; surface a single useful next step instead of a list of competing suggestions. |
| 3 | [frenzy – friends only](https://apps.apple.com/ca/app/id6753807741) | 3/4/4/4 | 7.5 | Character rewards and big visual cues create personality; keep Charge's mountain mascot, avoid busy or socially pressuring overlays. |
| 4 | [Claude](https://apps.apple.com/ca/app/id6473753684) | 4/5/4/4 | 8.5 | The shown flashcard overlay uses focussed typography and a segment progress indicator. Separate the task at hand from surrounding details. Limited in-app views in sampled assets. |
| 5 | [ChatGPT](https://apps.apple.com/ca/app/id6448311069) | 5/5/4/4 | 9.0 | Quiet reading surface and one persistent input make a complex feature set approachable. Preserve Charge's natural-language input and reduce competing actions. |
| 6 | [CapCut](https://apps.apple.com/ca/app/id1500855883) | 4/4/4/4 | 8.0 | Contextual bottom tools and media previews group complexity; don't show every option until it is relevant. |
| 7 | [Edits](https://apps.apple.com/ca/app/id6738967378) | 4/5/4/4 | 8.5 | Dark editing canvas keeps content dominant; task controls sit near the content they affect. |
| 8 | [SCRL](https://apps.apple.com/ca/app/id1289057196) | 4/5/4/4 | 8.5 | Large canvas and central add button communicate the main action; apply the same clarity to energy and today's plan. |
| 9 | [ICI TOU.TV](https://apps.apple.com/ca/app/id411538137) | 4/4/3/4 | 7.5 | Strong featured content and selected filter; separate featured next task from secondary items. |
| 10 | [Lyft](https://apps.apple.com/ca/app/id529379082) | 5/4/5/4 | 9.0 | Clearly distinct selected ride, time and cost; put timing and duration beside the next action. |
| 11 | [DoorDash](https://apps.apple.com/ca/app/id719972451) | 4/3/4/4 | 7.5 | Clear category groupings; dense shopping cards are a reminder not to overwhelm a planner. |
| 12 | [Google Gemini](https://apps.apple.com/ca/app/id6477489729) | 4/4/4/5 | 8.5 | Dark mode, grouped suggestion cards and contextual input; keep suggestions compact and optional. |
| 13 | [Aura Frames](https://apps.apple.com/ca/app/id990062908) | 4/4/4/4 | 8.0 | A large photo preview provides immediate visual confirmation when changing a frame. Keep Charge's theme previews, with legible information. |
| 14 | [Uber](https://apps.apple.com/ca/app/id368677368) | 5/5/5/4 | 9.5 | Clear sequential decisions with useful secondary details (time, price, vehicle). Best overall transfer: one next step, concise context, no guessing. |
| 15 | [BlinkDrama](https://apps.apple.com/ca/app/id6768593043) | 3/3/3/4 | 6.5 | Full-bleed media and settings sheet are coherent; crowded artwork competes for attention. Preserve only the useful visual focus. |
| 16 | [Shop](https://apps.apple.com/ca/app/id1223471316) | 4/5/4/5 | 9.0 | Delivery status bars and concise ETA cards make progress obvious. Show actual completed tasks and a progress bar in Charge. |
| 17 | [Cineplex](https://apps.apple.com/ca/app/id404011384) | 4/4/5/4 | 8.5 | Date chips and a clearly selected time turn a schedule into a visual choice; keep time information readable and distinguish selected state. |
| 18 | [Crave](https://apps.apple.com/ca/app/id942568279) | 4/4/4/4 | 8.0 | Large featured card plus quieter secondary content; use this hierarchy without autoplay or endless scrolling. |
| 19 | [Amazon](https://apps.apple.com/ca/app/id297606951) | 3/3/4/3 | 6.5 | Search remains findable despite a busy promotional home screen. Keep Charge's add field discoverable, but avoid promotional density. |
| 20 | [BitePal](https://apps.apple.com/ca/app/id6479529917) | 4/4/3/4 | 7.5 | Friendly illustrations and discrete status markers make information approachable. Only borrow visual feedback, not dietary, body-image, or weight features. |
| 21 | [Untraced](https://apps.apple.com/ca/app/id6817187484) | 4/4/3/4 | 7.5 | Cards and a foreground clue give the game a clear focal point. Put the most relevant planner information in the foreground. |
| 22 | [Playout](https://apps.apple.com/ca/app/id6839538233) | 3/3/3/3 | 6.0 | Large status figures are visible but colourful reward prompts compete. Avoid monetary reward loops, pressure, or gamified retention tricks. |
| 23 | [Pixa – Year in Pixels](https://apps.apple.com/ca/app/id6480351200) | 4/4/4/5 | 8.5 | Small colour-coded days compactly reveal patterns. Show Charge's recent energy check-ins, with actual numbers and explicit missing-day states rather than colour alone. |
| 24 | [DealSeek](https://apps.apple.com/ca/app/id6745274862) | 3/3/4/3 | 6.5 | Clear action cards inside a visually loud feed. Make the next step useful, not attention-grabbing. |
| 25 | [Google](https://apps.apple.com/ca/app/id284815942) | 4/4/5/4 | 8.5 | One dominant entry/search control and consistent action icons. Keep adding a task as straightforward as typing a sentence. |

### Bonus references (outside the chart)

| App | UI /10 | Lesson |
|---|---:|---|
| [Locket](https://apps.apple.com/ca/app/id1600525061) | 9.0 (5/5/4/4) | One piece of meaningful information per home-screen glance. Charge can make its own scenic widgets less cramped without copying photos or social features. |
| [Duolingo](https://apps.apple.com/ca/app/id570060128) | 9.5 (5/5/5/4) | One next action and clear progress. Make completion visible without guilt, streak-loss pressure, or unnecessary rewards. |
| Charge 1.6 (repository screenshots) | 7.5 (4/3/3/5) | The battery, original mascot, and landscape feel cohesive. The dashboard has less hierarchy: task actions are below the battery and the large widget crams in several lines. Preserve identity; improve glanceability. |

## First implementation pass

1. **Today:** the latest branch already added a next-item shortcut and completion meter. Keep those, add timing context and a fallback to untimed tasks if nothing timed remains, make the focus card more legible, and label completion clearly. Preserve the existing tap-to-scroll shortcut, editable timeline and natural-language input.
2. **Progress:** add a two-week energy check-in view with daily percentages and explicit unlogged days. Retain the existing activity chart and habits; no new data collection or punitive score.
3. **Home Screen and Lock Screen:** retain the five theme backgrounds, mascot, app group/Keychain transport, sizes, and existing widgets. Improve hierarchy of the next item, use readable labels, clarify empty/stale states, and clamp completion progress. No custom widget builder or friends sharing.
4. **Do not touch** the app identifier, signing, entitlement settings, data format, planning algorithm, or other existing branches. This is production-app review, separate from any student contest submission.

### Validation limits

The cloud environment is Linux, not Xcode. Check the proposed Swift syntax and repository diff here; run the existing `Build IPA` workflow with `buttons=true` on a compatible Mac/CI to verify real layouts, controls, and widget extension installation. Do not delete the installed app or change bundle IDs to install over it. The separate branch is based on commit `957c2e6` (Jan 1 UI polish), including the existing accessibility changes. It is an experimental design pass, not a verified IPA release.
