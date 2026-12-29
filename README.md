<div align="center">

<img src="docs/icon.png" width="120" alt="Charge icon: a lightning bolt over green mountains">

# Charge

**A day planner for iPhone that follows your energy.**

![iOS 26](https://img.shields.io/badge/iOS-26-38523c)
![Swift](https://img.shields.io/badge/Swift-SwiftUI-66835f)
![Version 1.6](https://img.shields.io/badge/version-1.6-eac775)

Slide the battery to how you feel, from 15% to 100%, and your day changes to match.

<img src="docs/today.png" width="24%" alt="Today, with the battery at 59%"> <img src="docs/week.png" width="24%" alt="Week, with to-dos and events"> <img src="docs/health.png" width="24%" alt="Health, with activity rings"> <img src="docs/progress.png" width="24%" alt="Progress, with the streak and habits">

</div>

## What it does

| Tab | |
| --- | --- |
| 🔋 **Today** | Set your battery and get a plan that fits it. Type "dentist tue 4pm" to add something, or tap **Catch up** when you're behind. |
| 📅 **Week** | To-dos, homework, events and school hours. Add things by voice, or move the day back 30 minutes. |
| ⛰️ **Better** | Habits, goals and a journal. |
| 📊 **Progress** | Your streak, and what you kept up this week. |
| ❤️ **Health** | Activity rings, steps, heart rate and more from Apple Health. |
| 🏆 **XP** | Earn XP and level up. |

It also has guided workouts, reminders, and calendars from your iPhone.

## Widgets

A mountain that fills up with your battery, on the Home Screen and Lock Screen. Pick from five themes: Mountains, Winter, Beach, Mall and Home.

<p align="center">
<img src="docs/widget.png" width="30%" alt="Charge widget on the Home Screen"> <img src="docs/themes.png" width="39%" alt="The five widget themes in two sizes">
</p>

## Build and install

1. Start a build: **Charge app files** on Codemagic, or **Actions > Build IPA** here.
2. Pick a file. They're all unsigned.

   | File | What's in it |
   | --- | --- |
   | `Charge.ipa` | The app |
   | `Charge-health.ipa` | The app, for a certificate with Apple Health |
   | `Charge-widgets.ipa` | Apple Health and widgets. The certificate must also sign `com.bhoupjl.lxowshbsia.widgets`. Codemagic only. |

3. Sign it as `com.bhoupjl.lxowshbsia` with the same certificate as last time.
4. Install it over the old app.

> [!WARNING]
> Don't delete the old app or change the identifier. Either one loses your saved data.

On a Mac with Xcode 26, `./build-ipa.sh` makes all three files.

## What's where

| Folder | |
| --- | --- |
| [`App/`](App) | The app's code |
| [`Widget/`](Widget) | The widgets and their themes |
| [`Assets/`](Assets) | Icon, photos and font |
| [`Tests/`](Tests) | Button and planning tests |
| [`docs/`](docs) | Pictures for this page |

## Credits

Photos: Double Mountain, Denali (NPS Photo) and Kobuk Valley (NPS Photo / Julia Schock), both public domain. Font: [Outfit](Assets/Outfit-LICENSE.txt), SIL Open Font License. School days follow the Toronto District School Board's 2026-27 secondary calendar.
