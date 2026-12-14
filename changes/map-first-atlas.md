# Atlas data setup and acceptance

Status — implemented, awaiting device acceptance. See [map behavior and cache design](../docs/ARCHITECTURE.md#maps-and-settings) for unfiltered sampling, filtered spot previews and zoom thresholds.

## Data and permissions

The upstream samples stay outside Git. A personal Debug build may bundle the coordinate sample and separately supplied, permitted local artwork. Release excludes both. The public API documents attribution and CC BY-NC-SA 4.0 for its published endpoint. Static access, third-party caching, redistribution and screenshots have separate permission scopes. This change leaves static downloads disabled by default and excludes the live Atlas configuration from Release. [Anitabi API](https://navi.anitabi.cn/docs/api/) · [Swift reference loader](https://github.com/anitabi/anitabi-swift-app/blob/main/anitabi/Home/AnitabiDataLoader.swift)

The original [SeichiTabiData M1 fixture](fixtures/atlas-m1) is retained as historical evidence outside app targets. It retains its source credits and reuse terms, including reduced work metadata from bangumi-data 0.3.132 under CC BY 4.0. SeichiTabiData has no app build or runtime role. [bangumi-data](https://github.com/bangumi-data/bangumi-data) · [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)

## Personal Debug setup

Copy the developer-owned `~/anitabi-index.json` to `SeichiTabi/Resources/atlas-local-index.json` before building. Xcode includes that local resource in Debug and excludes it from Release. Atlas reads the bundle when the coordinate cache is unavailable and writes the validated sample into the shared cache. Existing valid coordinate caches take precedence. Release can read a retained cache after installation over Debug, but cannot populate an empty catalogue itself or automatically fetch saved reference image URLs.

## Local artwork

Place approved images and a `manifest.json` in `SeichiTabi/Resources/AtlasLocalMedia.bundle`. Keep each image filename relative to the bundle root. The Git ignore rule and Release resource exclusions cover the entire bundle. Use the IDs shown in a location's details. Each asset entry supplies the file, its credit and its source. Both top-level arrays are required and either may be empty.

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

Atlas reads local screenshots on demand and shares the decoded artwork for each visible work ID. Point details display the picture credit and source. When a map marker has no local icon, Debug requests a small Bangumi cover for that work. Visible markers share one image per work ID. Missing or unavailable covers fall back to a film symbol. The cover request is separate from the authorized Anitabi catalogue and screenshot paths. [Bangumi cover API](https://github.com/bangumi/api/blob/master/open-api/v0.yaml) · [Bangumi attribution and terms](https://bgm.tv/about/copyright)

## Authorized Debug setup

After confirming the applicable permissions, add the relevant environment variables under **Edit Scheme → Run → Arguments**. Each value is `1`.

| Variable | Effect |
| --- | --- |
| `SEICHITABI_ATLAS_STATIC_AUTHORIZED` | Enable first-launch index acquisition, background detail checks and manual refresh against the primary node. |
| `SEICHITABI_ATLAS_MIRROR_AUTHORIZED` | Allow the alternate node when the primary index request fails. Detail requests use the node that supplied the accepted index. |
| `SEICHITABI_ATLAS_SCREENSHOTS_AUTHORIZED` | Allow Atlas to load credited screenshots from an authorized node for visible previews, spot details and comparison. |

Index and shard requests revalidate the cached copy with that origin's ETag. The app preserves existing coordinates and the last valid copy of each failed shard. An older detail record can still match a point in a newer index by composite ID. Anime and Atlas load previews on demand. Details and photo comparison request their own images. A valid local image takes precedence. An explicitly authorized static screenshot is used when available. A personal Debug build also checks the documented Anitabi public per-work detail API when there is no local or authorized static image. It matches both work and point ID from the API row and keeps the attributed image URL within that work’s Anitabi CDN paths. The filename can differ from the point ID. The public API can list fewer screenshots than the website. When a preview is unavailable, the detail offers a link to that exact point in Anitabi. This lookup operates separately from static catalogue authorization.

## Sample evidence

The original local data check covered 1,585 works, 54,001 coordinates, 53,997 distinct point IDs and 20,060 matching detail rows across 250 works. Point IDs can repeat across works. The optional [host test](../README.md#environment) checks composite keys and reopens the seeded cache.

Earlier live checks found 55 matching public screenshot IDs for work 22759. Work 115908 listed 582 images but returned 84 public detail rows. Requiring the CDN filename to equal the point ID incorrectly rejected 40 rows across three works. Match by API row and validate the CDN host and work path instead.

## iPhone acceptance

1. Check personal Debug startup with the permitted sample, refresh through Anime when authorized, and relaunch offline. Confirm the map can reopen existing coordinates.
2. Search and clear a work, switch from Anime, pan and zoom through dense spots, and reset north with the compass. Verify scale, search and tab bar spacing.
3. Check local artwork, missing images, attribution, Work cover fallback, and scene preview reuse across Anime and Atlas. Open and close [spot details](atlas-place-card.md) without moving the camera.
