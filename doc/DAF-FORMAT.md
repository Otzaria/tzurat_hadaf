# The tzurat-hadaf page data format, version 1

This is the fixed format of the page database that the `tzurat_hadaf` package displays. It describes the
data a reader gets.

## Principles

- **The page layout is in the data.** Every line break, position and size is already fixed. A display program
  redoes only the decisions that depend on its own fonts: measure natural widths, apply the per-kind squeeze,
  justify, decide loose margin lines, shrink headings. The data leaves those to the display program.
- **Compact and fast.** One page is one JSON object compressed with zstd. Loading and decoding a page takes
  under 1 ms.

## Container: one SQLite file

The default file name is `tzurat_hadaf.db`. The tables are:

```sql
CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE tract(name TEXT PRIMARY KEY, ord INTEGER NOT NULL UNIQUE, pages INTEGER NOT NULL);
CREATE TABLE page(
  tract TEXT NOT NULL,     -- tractate name in Hebrew, e.g. 'ברכות'
  page  TEXT NOT NULL,     -- page name, e.g. 'ב-א'
  ord   INTEGER NOT NULL,  -- order inside the tractate, from 0
  data  BLOB NOT NULL,     -- zstd frame of the UTF-8 page JSON below
  PRIMARY KEY(tract, page)
) WITHOUT ROWID;
CREATE UNIQUE INDEX page_ord ON page(tract, ord);
```

These are the required `meta` keys:

| key | value |
|---|---|
| `format` | `tzurat-hadaf-page` |
| `version` | `1` |
| `compression` | `zstd` (plain frames, no dictionary in version 1) |
| `pages` | number of pages |
| `created` | ISO date-time |

Other `meta` keys may be present (for example `release`, an opaque id of the data release, `sources` or
`zstd_level`); readers ignore keys they do not know.

Version 1 uses no zstd dictionary, so any zstd decoder on any platform can read the file.

A reader must check `format`, `version` and `compression` before reading pages, and refuse a format, version or
compression it does not know.

## Page JSON

```json
{
  "v": 1,
  "tract": "ברכות",
  "page": "ב-א",
  "w": 3751, "h": 5543,
  "boldEm": 1.3, "leadEm": 1.82,
  "els": [ ... ]
}
```

- **`w`, `h`:** the page proportions. Only the ratio matters to the display.
- **`boldEm`:** the font-size multiplier of bold words (`b`) inside Rashi and Tosafot.
- **`leadEm`:** the same for the opening words (`lead`).
- **`rashiEm`** (optional number, default `1.0`): the font-size multiplier of Rashi-script runs (`rashi`) inside a
  square-script line (`g`), such as the Rema's gloss in a Shulchan Arukh line, which the print sets smaller
  than the line (for example `0.8`). Runs that also carry `small`, `mk` or `cap` keep their own size. `1.0` or
  absent: those runs are drawn at the line's size. A display program may limit it (the Flutter package clamps it
  to 0.5–1.0).
- **`stretch`** (optional number, default `1.0`): the most a justified line narrower than its target may stretch
  its letters horizontally before its word spaces widen, as a factor of the line's usual width (for example
  `1.05`). `1.0` or absent: lines are filled with word spacing only. A display program may cap it (the Flutter
  package caps it at 1.05).
- **`track`** (optional number, default `0.0`): the most letter spacing, in em of each run's font size (the run's
  CSS font size, before any `size-adjust` of its face), a justified line narrower than its target may add between
  the letters of a word, before its letters stretch (`stretch`) and its word spaces widen (for example `0.04`).
  Only Hebrew letters without marks that follow another letter of the same word are spaced, so marks stay on their
  letters and no spacing is added at the ends of a line. Geresh and gershayim (U+05F3, U+05F4), and an ASCII `"` or
  `'` between two Hebrew letters (רש"י), count as letters of the word. The maqaf (U+05BE) ends the word, so a
  compound such as תלמוד־תורה is not spaced across it. The presentation forms are letters of the word, but only the
  wide letters U+FB20–FB28 are spaced, since the others carry marks. `0.0` or absent: no letter spacing. A display
  program may cap it (the Flutter package clamps it to 0–0.08). On a line whose letters are condensed (the median
  `df` of its kind is below 1), the letter spacing is added with the letters at that condensed width, and the
  stretch that follows is capped at that width times `stretch`.
- **`fonts`** (optional object): the fonts the page was laid out with, by role: `square`, `rashi` and `title`,
  each to a font name (a non-empty string), for example `{"square": "Romm Vilna", "rashi": "Mekorot-Regular"}`.
  The names are agreed between the generator and the display program. A role left out uses the display
  program's font. A display program draws a named font only if it has that font, and otherwise uses its own
  font for the role (the lines may then not keep their measured widths). Role names a reader does not know
  are ignored; a value that is not a non-empty string makes the page invalid. An element may carry its own
  `fonts` (see [Element](#element)).
- **Required page keys:** `v`, `tract`, `page`, `w`, `h`, `boldEm`, `leadEm`, `els` (`els` may be empty: two
  pages of the Shas are blank). `srcs`, `stretch`, `rashiEm`, `track` and `fonts` are optional. A reader refuses a page whose `v` is not an integer it knows.

### Element

An element is one positioned line, heading or header of the page. Elements are in drawing order.

| key | type | meaning |
|---|---|---|
| `c` | array of strings | class tokens: the kind of the element (`line`, `head`, `header`) and its modifiers |
| `r` | number | right edge, % of page width |
| `l` | number | left edge, % of page width |
| `t` | number | top, % of page height |
| `w` | number | width, % of page width |
| `h` | number | height, % of page height |
| `fs` | number | font size, % of page width |
| `bw` | number | border width (frame of a tractate opening) |
| `ta` | string | text alignment |
| `jc` | string | content alignment (`flex-start` on drop words) |
| `dw` | number | target width of the line, % of page width |
| `df` | number | expected squeeze of the line |
| `track` | number | optional local justified-line tracking budget in em; absent or null inherits the page budget; zero disables it |
| `ink` | number | ink width hint |
| `short` | string | short-line marker |
| `dk` | string | margin lines: the commentary kind (`rc`, `to`, `em`, `rg`, `mh`, `gl`, `ty`, `tr`, `rn`, `rz`, `sm`, `rs`, ...); not drawn |
| `db` | integer | margin lines: the number of the margin block on the page; not drawn |
| `fonts` | object | optional: the fonts of this element's runs, by role, as in the page's `fonts` |
| `runs` | array | the inline content |

- Each key is present only when it applies, except `c` and `runs`, which every element has (`runs` may be empty).
- Element `track` uses the page's existing tracking rules, but is clamped independently to 0–0.5 em
  (`kDafMaxElementTrack`); the page cap stays 0.08 em. It must be finite and numeric when non-null.
  It does not activate tracking for headings, nonjustified lines or lines without word spaces.
  A non-null value needs renderer 0.9.0 or newer even when zero, since older readers ignore it.
- Numbers are plain decimals without an exponent and can have trailing zeros (`"h":1.540`). The lengths and
  `dw`/`df`/`ink`/`boldEm`/`leadEm`/`stretch`/`rashiEm`/`track` always have a decimal point (read them as doubles); `v`, `w`, `h` of the page
  and `db` are integers.
- **`fonts`** (optional object): the same shape and rules as the page's `fonts`, for example
  `{"rashi": "Mekorot-Medium"}` on a line set smaller in a heavier face. A role it names replaces the page's font
  for that role in this element only; a role it leaves out uses the page's `fonts`, and then the display
  program's font. A named font the display program does not have falls back the same way. The element is
  measured and drawn with the same fonts. Other elements keep the page's fonts.
- Class tokens in the current data: `line`, `head`, `header`, `g`, `r`, `t`, `mg`, `sq`, `ragged`, `single`,
  `catch`, `center`, `fit`, `daf`, `mg-title`, `dropword`, `special`. A reader ignores tokens it does not know.

### Runs

`runs` is an array of `[text, flags]` or `[text, flags, src]`.

- **`text`:** plain text. Line breaks do not occur inside a line.
- **`flags`:** the stack of inline styles around the text, outer to inner. Each is one of:

  | flag | meaning |
  |---|---|
  | `b` | bold word |
  | `lead` | opening words |
  | `small` | small text |
  | `mk` | raised reference mark |
  | `cap` | large initial |
  | `rashi` | Rashi script inside a square-script line (the Rema's gloss in a Shulchan Arukh line) |

  When `rashi` is combined with `b`, `lead` or `cap`, the innermost of them sets the script.
  A reader keeps flags it does not know and draws the text as if they were absent.
- **Coordinates for readers:** positions are in percent of the page; a display program chooses its own pixel
  units (the Flutter package lays out at a width of 1000 logical pixels and scales).
  Two neighbouring runs may have the same flags. A run of spaces only (between two styled words) is a run like
  any other.
- A page can have no elements (`"els":[]`).
- **`src`** (optional): where the run's words are in the Otzaria text, `[srcIndex, firstWordIndex]`. `srcIndex`
  points into the page's optional `srcs` array of `{"ref": heRef}` objects. Readers that do not need it ignore it.
  When no run has it, `meta` has `sources = none`.

### Counting source words

`firstWordIndex` (`DafRunSource.firstWord`) is the ordinal, from 0, of the word that the run's first letter
belongs to among the words of the stored Otzaria line of `srcs[srcIndex]`. The words a run covers are that word
and one more for each later word in the run's `text`. A count of a run's words (such as an `nWords` a writer
or a host keeps) follows the same rule. Readers, the app and page generators must count words in the stored
line exactly like this:

1. Start from the line as stored (HTML).
2. Remove every tag without putting anything in its place, so `בערבין</b>.` stays one word. The block tags
   `br`, `p`, `div`, `li` and `h1`–`h6` (opening, closing or self-closing) are replaced by one space.
3. Unescape the HTML character references (named, decimal and hexadecimal). `&nbsp;` becomes a space
   (U+00A0, a space in step 4).
4. A word is a maximal run of UTF-16 code units that are not white space. White space is the JavaScript
   RegExp `\s` set (`isSpaceUnit` and `wordRanges` in the package; Dart's `\s` lacks U+0085): U+0009–U+000D, U+0020, U+0085, U+00A0, U+1680,
   U+2000–U+200A, U+2028, U+2029, U+202F, U+205F, U+3000 and U+FEFF.

Everything else belongs to words. The maqaf (U+05BE) is not white space, so `על־ידי` is one word. Nikud and
cantillation marks are letters of their word and change nothing. A punctuation token standing alone between
spaces, such as `–` or `—`, is a word. Runs with the `mk` flag are reference marks added by the layout. They
have no `src`, cover no source words and are not counted.

The tokenizer of the existing generator (`_tokens_from_html` in `tzurat/otzaria.py` of Otzaria/tzurat-hadaf)
splits at every tag, so `בערבין</b>.` gives two tokens there and one word here. A writer of `src` anchors must
not use that tokenizer as it is: its ordinals drift from this count after every tag inside a word.

## Compatibility rules

- A new optional key or a new class token does not change the version. Readers ignore what they do not know.
- Changing the meaning or the unit of an existing key, or a new required key, raises `version`.
- The sample pages in `test/fixtures/` are the reference for readers.


## Version 2 diagrams

Readers accept page `v:1` and `v:2`. A page containing a diagram must declare `v:2`;
0.7 readers reject it with their existing unsupported-version error rather than
silently dropping the figure. Pages without diagrams retain their existing v1 bytes.
This page version is independent of the library's SQLite storage format version.

A diagram element has `c:["diagram"]`, required `l,t,w,h` percent placement and
nonempty `runs` containing the library's alternative representation. Those runs
retain the ordinary source coverage contract and are exposed to screen readers;
they are not laid out as visible text and do not enter text selection. Do not copy
surrounding prose into an alternative run. A scan reference identifies the artwork,
not the source classification of the alternative text.

The `diagram` object contains integer `w,h` pixel dimensions, canonical base64
`bits`, and a nonempty public `source` scan reference. Bits are row-major,
most-significant-bit first, each row padded with zero bits to a byte boundary.
One means ink, zero means transparent; ink comes from the reader theme.
For example a 3×2 mask with rows `101` and `111` has `bits:"oOA="`.

Limits per diagram: 1024 pixels per side, 262144 pixels, 8192 horizontal ink spans,
and 2048 UTF-16 code units in the source reference. Limits per page: 16 diagrams,
1048576 pixels and 32768 spans. Placement must remain within the page.
Malformed data and nonzero row padding are rejected before drawing. Preparation
builds span paths once; all later frames reuse them, including zoom snapshots.

The source reference is limited to 2048 UTF-16 code units (a non-BMP character
counts as two). It must contain at least one character outside this explicit
whitespace set: U+0009–U+000D, U+0020, U+0085, U+00A0, U+1680,
U+2000–U+200A, U+2028, U+2029, U+202F, U+205F, U+3000 and U+FEFF.
Other characters, including U+001C–U+001F, count as content; the reference is
preserved verbatim. This definition does not depend on host-language trimming.
The same whitespace set defines empty alternative text: at least one run must
contain a character outside it. Alternative runs are preserved verbatim; the
2048-unit limit applies only to the source reference.

The reference must be well-formed Unicode: an unpaired UTF-16 surrogate is
rejected, while a valid pair is accepted and counts as two code units. Unpaired
surrogates cannot be persisted in the library's UTF-8 payload and hash storage.
