# UI icons

One-colour icons built from the brand's two shapes: the ring (at rest) and the disc (live). Use these instead of emojis.

- 24 x 24 grid, 2 px strokes, round ends, no fills other than discs.
- `record` is a ring with a small disc. While recording it becomes the solid `stop` disc.
- `rank-1`, `rank-2` and `rank-3` follow the brand's three states: disc, in between, ring.
- `battle` is the ring against the disc, with a dashed line between them.
- `share` is a disc passing something on to two rings.
- `name-it` is a stopwatch and `quick-quiz` a question mark, both drawn in the ring. They are the icons of those challenges, with a copy in each folder.
- Draw in black only. The app and the challenge screens colour them to match light or dark mode.

`preview.png` shows them all. These files are the originals. Challenge screens use copies in `challenges/sdk/icons/`, so update both.
The rest of the app uses outlined Material icons, for example `card_giftcard_outlined` for wishlists, `event_outlined` for events `closed_caption_outlined` for captions, `lock_outlined` for the vault, `language_outlined` for the language and `translate_outlined` for a translated message. The scanner (`fluffychat/web/scanner.js`) draws its own in the same style: its shutter button is the ring with a disc.
