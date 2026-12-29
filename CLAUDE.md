# Charge

## App identifier: never change it
Mason's installed app is signed as `com.bhoupjl.lxowshbsia`. Every update must be signed with this exact identifier and the same certificate, then installed over the old app. With any other identifier, iOS installs a second, empty app and the saved data stays behind in the old one.

`Info.plist` carries it, and the workflow and the log in `Connect.swift` use the same one. Builds up to 27 December 2026 may still say `com.masonotmaze.charge`; set the identifier by hand when signing one of those. Don't tell Mason to delete the old app before an update: that erases the data.

## Saved data
New fields in `SavedData`, and in anything stored inside it, must be optional. Otherwise data from older versions won't open.

## Tests
Run the "Build IPA" workflow with `buttons=true`: it presses the app's buttons in the simulator (`Tests/Buttons`) and checks the planning rules (`Tests/Rules`). Results and pictures are on the run's "Buttons" check. Mac minutes are limited, so don't run it for every small change.

## Plan first
Every update Mason asks for goes into `plan.txt` in the project's shared folder (`/mnt/project-files/plan.txt`) before anything else. Build only what they say to build, and don't merge unless they ask.
