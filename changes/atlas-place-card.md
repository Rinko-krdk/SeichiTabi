# Atlas place detail card

Status — awaiting acceptance. Favorites use the unified SavedPlace library.

## Behavior and design

Atlas uses a scrollable native sheet with medium and large detents. A fixed 16:9 reference image anchors the card above the location title, work title and primary actions. The image area keeps its shape while loading, unavailable or failed. Failed images offer Retry. Local artwork has priority over authorized static imagery and the public screenshot endpoint. Attribution remains visible beneath the main actions. Public screenshot metadata can supply the location title.

Navigate opens Apple Maps with the selected coordinate and walking directions. Favorite creates or updates one SavedPlace identified by the composite Anitabi key; the same place is reused by guides and verified check-ins. Check In opens a foreground location sheet governed by [the check-in rules](location-verified-check-in.md). Saved fields include the name, coordinate, work title and source snapshot, so the place remains readable when the catalogue is unavailable. Atlas favorites are no longer stored in UserDefaults. Collection shows favorite places. Anime Favorites Only filters works independently.

Location details include available notes, source links, identifiers and coordinates. Saved locations link to personal details. [Compare Photos](photo-comparison.md) uses the selected reference. Show Work on Map in Anime frames the work.

## Verification and developer acceptance

The current model tests cover saved-place identity, favorite state, multi-guide reuse and the selected navigation coordinate. Atlas screenshot tests remain separate. Generic iOS Debug compilation passed for the app and test targets.

Developer checks remain for the medium/large sheet, scrolling, image crop and placeholders, light/dark appearance, accessibility text sizes, favorite/place relaunch behavior and Apple Maps handoff on iPhone. In particular, check that pin taps and sheet dismissal preserve the map camera.
