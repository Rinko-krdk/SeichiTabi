# SeichiTabi · Slate Indigo

Use the [AccentColor asset](SeichiTabi/Resources/Assets.xcassets/AccentColor.colorset/Contents.json) for the app tint. Its sRGB values are #3F5977 in light appearance and #91ABC7 in dark appearance. Allow native controls to resolve their tint. For custom glyphs on solid accent fills use a light foreground in light mode and a dark foreground in dark mode.

- Reserve Indigo for actions, selection and small brand details. Prefer system grouped backgrounds, native list surfaces, primary and secondary labels and system separators. Keep destructive and status colors semantic. Never tint photos, artwork, maps or export content.
- Use system typography and SF Symbols. Use navigation titles, body medium for row names, subheadline for supporting information and caption for metadata. Let Dynamic Type wrap content. Pair color with a symbol or label.
- Start with 4 pt between related labels, 8 pt around controls, 12 pt between icons and text and 20 pt outer margins. Use a 10 pt radius for 44 pt guide icon tiles. Let the system shape grouped lists, sheets and buttons.
- Keep NavigationStack, TabView, sheets and menus native. Prefer toolbar actions, bordered prominent primary actions and bordered secondary actions. Avoid overriding system button foregrounds and respect destructive roles.

## Collection

The segmented picker defaults to Guides. Guide rows show a map symbol, name, place count and optional note without media. Recently saved shows up to two places by creation date. Saved groups Favorites, All Places and Custom Places. Visited reflects existing visit logs. The add menu stays available in every segment. Segment selection is local UI state.
