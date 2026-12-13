# Atlas place detail card

Status — awaiting acceptance. The developer approved this card design, independent Atlas favorites and a weather placeholder in the planning brief.

## Behavior and design

Atlas uses a scrollable native sheet with medium and large detents. A fixed 16:9 reference image anchors the card above the location title, work title, weather line and two primary actions. The image area keeps its shape while loading, unavailable or failed. Failed images offer Retry. Local artwork has priority over authorized static imagery and the public screenshot endpoint. Attribution remains visible beneath the main actions. Public screenshot metadata can supply the location title.

Navigate opens Apple Maps with the selected coordinate and walking directions. Favorite toggles an independent local Atlas record. The app stores the composite source key, coordinate and display titles in UserDefaults, allowing a saved location to be reopened even when the catalogue changes. A malformed favorites payload is reported and preserved. These favorites are separate from plan-owned SwiftData spots and are outside the existing personal-plan backup format. Browse Atlas provides Favorites Only filtering.

Supporting content includes the existing nearest five same-work locations within five kilometres, location notes and expandable identifiers and coordinates. Opening the detail or another nearby point does not set the map camera. Explicit Show on Map still requests camera movement.

Weather has loading, unavailable and available presentation states. The current card displays Weather unavailable until a weather service is connected.

## Verification and developer acceptance

Seven focused macOS tests passed, covering favorite save/reopen/cancel, composite identities, corrupt-payload preservation, the selected navigation coordinate and public screenshot matching. Generic iOS Debug compilation passed for the app and test targets.

Developer checks remain for the medium/large sheet, scrolling, image crop and placeholders, light/dark appearance, accessibility text sizes, favorite relaunch behavior and Apple Maps handoff on iPhone. In particular, check that pin taps and nearby detail navigation preserve the map camera.
