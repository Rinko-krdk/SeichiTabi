# Location-verified check-in

Status — awaiting acceptance. Authorized by the developer's Task 2 request. iPhone GPS and installation checks remain developer-run.

## Behavior

- Atlas and personal Place Detail use one check-in rule: a fresh, valid foreground location with horizontal accuracy at most 50 m must be within 100 m of the saved place coordinate. The app requests When In Use permission and never tracks in the background.
- A successful check-in records the actual submission time and a stable Gregorian date identifier in the device's local time zone. The save layer rejects a second check-in for the same place and local date. A later local date may create another visit. Historical visits remain readable; those without a stored date identifier use their timestamp in the current time zone for duplicate comparison.
- Place Detail shows locating, within range, outside range, visited today and location unavailable states, with retry and a Settings route for denied permission. Visit History stays separate. The Collection visited badge still means at least one historical visit.
- Backups retain the date identifier when present and continue decoding version 1 visits that lack it. The optional `VisitLog.localDayID` field preserved an old Visit record in an isolated macOS SwiftData store upgrade; the developer still needs to verify the real iPhone store.

## Verification

Focused host checks passed: 21 tests across VisitCheckIn, VisitLog, SavedPlace and Backup suites, including the radius boundary, location age and accuracy, denied authorization mapping, duplicate and next-day writes, a time-zone change, historical visits and backup round trip. An isolated old-store upgrade retained the historical visit. A generic iOS Debug build for testing passed, and the built app contains only the When In Use location permission description. Real GPS, permission UI and the installed iPhone store await developer verification.
