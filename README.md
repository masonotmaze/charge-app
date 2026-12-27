# Charge

A day planner for iPhone (iOS 26) that follows your energy. Drag the battery between 15% and 100% and the day changes with it.

School hours follow the Toronto District School Board's 2026-27 secondary calendar, in `School.swift`. Font: Fredoka, SIL Open Font License.

Photos: Double Mountain, Denali (NPS Photo) and Kobuk Valley (NPS Photo / Julia Schock), both public domain.

To build: Actions, Build IPA, Run workflow. The result is unsigned, sign it with your own certificate.

Apple Health needs a signature that includes HealthKit. If your profile has it and the toggle in Settings still says it's missing, sign Charge-with-Apple-Health-unsigned-ipa instead. Google Calendar and Google Health come in through the iPhone's own Calendar and Apple Health.
