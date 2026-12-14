# Map-first atlas prototype

Status — awaiting acceptance. The user approved the local prototype, the cache-first network upgrade and automatic coordinate display from a personal Debug sample. Live checks remain pending authorization.

## Behavior and design

- Atlas opens full-screen with Anime, Collection and Settings available in the tab bar. Atlas reads cached coordinates first in every build configuration and falls back to the personal Debug sample if the cache is absent or unreadable; the sample seeds or repairs the shared cache. It starts an authorized update when opened or brought to the foreground after a successful check has aged 24 hours. The first authorized launch with no cache fetches the index. Search and map rendering start as soon as the index is ready. Detail shards download afterward. **Refresh Catalogue** requests an immediate update.
- Browse searches original and localized work titles. A work opens all of its coordinate rows. Selecting a point displays its coordinates, composite Anitabi identity and any available local details and attribution. Missing or unreadable details keep the coordinate view usable. The incomplete curated Series filter has been removed.
- Atlas uses the visible MapKit rectangle after the camera settles. It keeps one marker per occupied viewport cell, with caps of 12, 35 and 96 from wide to close zoom. Higher-priority points win within a cell. **Show on Map** gives its specific point precedence so a dense cell cannot hide it. Pin selection changes only the detail presentation. Anitabi's coordinate rows leave geographic precision unspecified.
- Cache and filter operations are independent of personal SwiftData. Collaboration event research and acquisition remain separate from Atlas rendering.

## Data and permissions

The upstream samples stay outside Git. A personal Debug build may bundle the coordinate sample and separately supplied, permitted local artwork. Release excludes both. The public API documents attribution and CC BY-NC-SA 4.0 for its published endpoint. Static access, third-party caching, redistribution and screenshots have separate permission scopes. This change leaves static downloads disabled by default and excludes the live Atlas configuration from Release. [Anitabi API](https://navi.anitabi.cn/docs/api/) · [Swift reference loader](https://github.com/anitabi/anitabi-swift-app/blob/main/anitabi/Home/AnitabiDataLoader.swift)

The original [SeichiTabiData M1 fixture](fixtures/atlas-m1) is retained as historical evidence outside app targets. It retains its source credits and reuse terms, including reduced work metadata from bangumi-data 0.3.132 under CC BY 4.0. SeichiTabiData has no app build or runtime role. [bangumi-data](https://github.com/bangumi-data/bangumi-data) · [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)

## Personal Debug setup

Copy the developer-owned `~/anitabi-index.json` to `SeichiTabi/Resources/atlas-local-index.json` before building. Xcode includes that local resource in Debug and excludes it from Release. Atlas reads the bundle when the coordinate cache is unavailable and writes the validated sample into the shared cache. Existing valid coordinate caches take precedence. Release can read a retained cache after installation over Debug, but cannot populate an empty catalogue itself or automatically fetch saved reference image URLs.

## Local artwork and nearby locations

Place approved images and a `manifest.json` in `SeichiTabi/Resources/AtlasLocalMedia.bundle`. Keep each image filename relative to the bundle root. The Git ignore rule and Release resource exclusions cover the entire bundle. Use the IDs shown in a location's Source section. Each asset entry supplies the file, its credit and its source. Both top-level arrays are required and either may be empty.

```json
{
  "icons": [
    {
      "bangumiID": 22759,
      "asset": {
        "file": "work-22759.png",
        "credit": "Icon creator",
        "source": "Permitted local artwork"
      }
    }
  ],
  "screenshots": [
    {
      "bangumiID": 22759,
      "pointID": "replace-with-the-point-id",
      "asset": {
        "file": "scene.jpg",
        "credit": "Photo creator",
        "source": "Permitted local archive"
      }
    }
  ]
}
```

Atlas reads local screenshots when their location is opened and shares the decoded artwork for each visible work ID. Point details display the picture credit and source. When a map marker has no local icon, Debug requests a small Bangumi cover for that work. Visible markers share one image per work ID. Missing or unavailable covers fall back to a film symbol. The cover request is separate from the authorized Anitabi catalogue and screenshot paths. [Bangumi cover API](https://github.com/bangumi/api/blob/master/open-api/v0.yaml) · [Bangumi attribution and terms](https://bgm.tv/about/copyright) Atlas lists the nearest five other locations for the same work within five kilometres, sorted by straight-line distance from the selected point. Tapping a result opens its detail without moving the camera. A name is shown when local catalogue details have one.

## Authorized Debug setup

After confirming the applicable permissions, add the relevant environment variables under **Edit Scheme → Run → Arguments**. Each value is `1`.

| Variable | Effect |
| --- | --- |
| `SEICHITABI_ATLAS_STATIC_AUTHORIZED` | Enable first-launch index acquisition, background detail checks and manual refresh against the primary node. |
| `SEICHITABI_ATLAS_MIRROR_AUTHORIZED` | Allow the alternate node when the primary index request fails. Detail requests use the node that supplied the accepted index. |
| `SEICHITABI_ATLAS_SCREENSHOTS_AUTHORIZED` | Allow Atlas to load credited screenshots from an authorized node when their spot detail opens. |

Index and shard requests revalidate the cached copy with that origin's ETag. The app preserves existing coordinates and the last valid copy of each failed shard. An older detail record can still match a point in a newer index by composite ID. Atlas loads a screenshot only when its spot detail opens or the user retries a failed image. A valid local image takes precedence. An explicitly authorized static screenshot is used when available. A personal Debug build also checks the documented Anitabi public per-work detail API when there is no local or authorized static image. It matches both work and point ID from the API row and keeps the attributed image URL within that work’s Anitabi CDN paths. The filename can differ from the point ID. The public API can list fewer screenshots than the website. When a preview is unavailable, the detail offers a link to that exact point in Anitabi. This lookup operates separately from static catalogue authorization.

## Verification

Fifteen focused macOS tests passed using the full local sample, synthetic image fixtures and mocked network responses. The original cold-start check loaded 1,585 works and 54,001 coordinates from the sample, then verified marker selection for the Japan viewport; the current Debug path also seeds the cache. Generic iOS Debug and Release builds passed for that prototype. The Debug resource matched the local sample byte for byte at 2,185,185 bytes. Release excluded it and Git ignored the local copy. An isolated temporary artwork fixture was copied into Debug byte for byte and excluded from Release and Git. The fixture was removed from the project after the check. iPhone interaction and live requests still require separate acceptance.

The cover update passed 17 focused macOS tests and generic iOS Debug compilation. A live check for Bangumi subject 22759 followed the public image endpoint to a JPEG on the Bangumi CDN. Map appearance and loading behavior remain pending iPhone acceptance.

The automatic screenshot update passed eight focused macOS tests covering local media, remote authorization and attribution, plus generic iOS Debug compilation. The tests did not request live screenshots.

The public screenshot lookup passed 15 focused host tests and generic iOS Debug compilation. A live Anitabi lookup for Bangumi work 22759 returned 55 screenshot IDs that matched the coordinate index. The preview request for point `kpx6ojoa0` returned an HTTP 200 JPEG.

The filename fix passed ten focused host tests and generic iOS Debug compilation. A three-work check found 40 public screenshot rows incorrectly rejected by the old filename check. A timestamped JPEG and a hashed JPEG both returned HTTP 200 at preview size. In that check, work 115908 reported 582 images in its summary and returned 84 through the public screenshot detail endpoint.

## iPhone acceptance

1. Run a personal Debug build with the local coordinate sample, an empty Atlas cache, and the network flags absent. Open Atlas and confirm pins appear without importing a file. Check work search and zoom behavior. Apple Maps basemap tiles depend on the device cache.
2. With authorized static downloads enabled, open **Browse Atlas → Refresh Catalogue** and verify that an update preserves the visible map and existing filters. Tap a pin and close its sheet to confirm the camera stays put.
3. With the static flags absent, open a spot that has a credited screenshot in the public endpoint and check the preview, credit and original source. Check a spot with an unmatched ID or unavailable network. Coordinates and nearby spots remain usable. Verify local screenshots still take precedence.
4. With a network connection, pan to another group of locations and check that works with a Bangumi cover show art. Check that Browse Atlas has no sample-import section.

5. With permitted local artwork installed, open two pins from the same work and check their shared icon, the scene image and credits. On a point with several close matches, check the distance order and open another point while watching the map camera. Use a point without a picture and a work without an icon to check both fallbacks.
