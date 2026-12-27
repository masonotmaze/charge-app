# Charge

## App identifier: never change it
Mason's installed app is signed as `com.bhoupjl.lxowshbsia`. Every update must be signed with this exact identifier and the same certificate, then installed over the old app. With any other identifier, iOS installs a second, empty app and the saved data stays behind in the old one.

`Info.plist` still says `com.masonotmaze.charge`, so the identifier has to be set when signing. Don't tell Mason to delete the old app before an update: that erases the data.

## Saved data
New fields in `SavedData`, and in anything stored inside it, must be optional. Otherwise data from older versions won't open.
