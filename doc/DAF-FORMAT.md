# The tzurat-hadaf page data format, versions 1 and 2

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
  are ignored; a value that is not a non-empty string makes the page invalid. A name is looked up first in the
  page's `faces`, then among the display program's fonts. An element may carry its own `fonts` (see
  [Element](#element)).
- **`faces`** (optional object, needs renderer 0.11.0): names for a font at a given size and with given features.
  See [Faces](#faces).
- **`styles`** (optional array, needs renderer 0.11.0): element keys shared by several elements. See
  [Styles](#styles).
- **`srcs`** (optional array): the text addresses that runs point to, as anchors or as targets. See
  [Sources](#sources).
- **Required page keys:** `v`, `tract`, `page`, `w`, `h`, `boldEm`, `leadEm`, `els` (`els` may be empty: two
  pages of the Shas are blank). `srcs`, `stretch`, `rashiEm`, `track`, `fonts`, `faces` and `styles` are optional.
  A reader refuses a page whose `v` is not an integer it knows.

### Faces

Needs renderer 0.11.0.

```json
{
  "faces": {
    "label": {"font": "Romm Vilna", "size": 0.965},
    "closing": {"font": "Romm Vilna", "size": 0.862, "features": {"ss01": 1}}
  },
  "fonts": {"square": "Romm Vilna", "title": "label"}
}
```

A value in `fonts`, of the page or of an element, is the name of an entry in `faces` or, when there is none, a
font name as before. So one font file can serve at several sizes on a page.

| key | type | meaning |
|---|---|---|
| `font` | string | the font name, agreed between the generator and the display program |
| `size` | number | optional: the whole size adjustment of the font (as CSS `size-adjust`), from 0.5 to 2. It replaces the display program's own adjustment of that font and is not multiplied by it. Absent: the display program's adjustment |
| `features` | object | optional: OpenType features, each a tag of four printable ASCII characters with an integer of 0 or more |

A malformed entry, or a `size` outside the range, makes the page invalid. When the display program does not have the `font`, the role falls back as for any missing font name.

### Styles

Needs renderer 0.11.0.

```json
{
  "styles": [{"c": ["line", "mg"], "fs": 1.14, "ta": "justify", "natural": true, "dk": "mh"}],
  "els": [{"s": 0, "r": 89.465, "t": 3.109, "w": 10.312, "h": 0.769, "dw": 10.3118, "runs": []}]
}
```

An element with `s` takes the keys of `styles[s]` (from 0). A key the element carries itself replaces the one of
the style as a whole; `c` and `fonts` are not merged. With the style applied, every element must have `c`.

These keys are allowed in a style: `c`, `w`, `h`, `dw`, `fs`, `bw`, `ta`, `jc`, `df`, `track`, `fonts`, `natural`,
`pitch`, `dk`, `db`, `si`. Any other element key in a style (`r`, `l`, `t`, `so`, `ink`, `short`, `gaps`, `rows`,
`runs`, `diagram`, `s`), or an `s` with no such style, makes the page invalid. A reader ignores keys it does not
know, as elsewhere in the page. The table only shortens the page: the page means the same as with every key
written on its elements, and a program that writes a page back may write it so.

### Element

An element is one positioned line, heading or header of the page. Elements are in drawing order.

| key | type | meaning |
|---|---|---|
| `c` | array of strings | class tokens: the kind of the element (`line`, `head`, `header`, `diagram`, `rule`) and its modifiers |
| `s` | integer | optional: index of the element's style in the page's `styles` (needs renderer 0.11.0) |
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
| `natural` | boolean | `true`: the letters keep their natural width (needs renderer 0.11.0, see below) |
| `gaps` | array of integers | the only spaces that widen on a justified `natural` line or heading (needs renderer 0.11.0, see below) |
| `rows` | array of integers | headings: the spaces at which the heading breaks into rows (needs renderer 0.11.0, see below) |
| `pitch` | number | headings with `rows`: the distance between rows, in units of the font size; default 1.15 (needs renderer 0.11.0) |
| `ink` | number | ink width hint |
| `short` | string | short-line marker |
| `dk` | string | margin lines: the commentary kind (`rc`, `to`, `em`, `rg`, `mh`, `gl`, `ty`, `tr`, `rn`, `rz`, `sm`, `rs`, ...); not drawn |
| `db` | integer | margin lines: the number of the margin block on the page; not drawn |
| `si` | string | optional: the id of the logical text stream the element belongs to; not drawn (see below) |
| `so` | integer | optional: the element's place in its stream; not drawn (see below) |
| `fonts` | object | optional: the fonts of this element's runs, by role, as in the page's `fonts` |
| `runs` | array | the inline content |

- Each key is present only when it applies, except `c` and `runs`, which every element has (`runs` may be empty,
  and `c` may come from the element's style).
- Element `track` uses the page's existing tracking rules, but is clamped independently to 0–0.5 em
  (`kDafMaxElementTrack`); the page cap stays 0.08 em. It must be finite and numeric when non-null.
  It does not activate tracking for headings, nonjustified lines or lines without word spaces.
  A non-null value needs renderer 0.9.0 or newer even when zero, since older readers ignore it.
- Numbers are plain decimals without an exponent and can have trailing zeros (`"h":1.540`). The lengths and
  `dw`/`df`/`ink`/`boldEm`/`leadEm`/`stretch`/`rashiEm`/`track` always have a decimal point (read them as doubles); `v`, `w`, `h` of the page
  and `s`, `db`, `so`, `gaps` and `rows` are integers.
- **`natural`** (needs renderer 0.11.0): the line or heading is drawn with its letters at their natural width. It is
  never squeezed, stretched or tracked, and its font size is not reduced to fit. With `"ta":"justify"` the word
  spaces widen until the text fills its place: the target width `dw` of a line (a line with `w` and no `dw` is
  not filled), or the width `w` of a heading inside its border `bw`. In a heading with `rows` every row is filled,
  the last one too. A line or row of one word has no space to widen and is aligned to the right. Without
  `justify` the element is aligned by `ta`, to the right when `ta` is absent, also in a heading. A `natural` line
  or heading wider than its place is drawn at its full width, and the reader can report it
  (`DafLayout.overflowLines` in the Flutter package).
- **`gaps`** (needs renderer 0.11.0): UTF-16 offsets, in the element's text (its runs' texts joined), of the spaces
  that take the justification; all other spaces keep their natural width. The offsets increase, and each is that
  of a space (U+0020) outside `mk` runs. It requires a line or a heading with `natural` and `"ta":"justify"`. In
  a heading with `rows`, a row without any of these spaces is not filled, and the space a row breaks at has no
  width even when it is listed.
- **`rows`** (needs renderer 0.11.0): UTF-16 offsets of spaces in the text of a heading (`head`), under the same rule
  for the offsets. The heading breaks into rows at each of them, so neither its first nor its last character can
  be one. It stays one text for selection, copying and search.
  `pitch` is the distance from one row to the next.
- **`si`** and **`so`**: elements with the same `si` are one continuous text for selection, copying and search, in
  the order of their `so`, and the text goes on in the same stream of the next page. A stream named `head`, or
  whose name starts with `head:`, stays within its page. Without `si` the stream follows from the kind of the
  element: `g` for the header and the `g` lines, `r`, `t`, and `mg:` with the `dk` (or else the `db`) of a margin
  line; a heading then has no stream and cannot be selected. Without `so` the order is the element's index in
  `els`, with the header first. Elements with the class `catch` or `diagram` are in no stream.
- **Separator line** (needs renderer 0.11.0): an element with the class `rule` is a filled rectangle in the ink
  color, `{"c":["rule"],"r":10,"t":80,"w":30,"h":0.05,"runs":[]}`. It requires `t`, `w`, `h` and either `r` or `l`. Its
  `runs` is empty, so it is not selected and not read aloud.
- **`fonts`** (optional object): the same shape and rules as the page's `fonts`, for example
  `{"rashi": "Mekorot-Medium"}` on a line set smaller in a heavier face. A role it names replaces the page's font
  for that role in this element only; a role it leaves out uses the page's `fonts`, and then the display
  program's font. A named font the display program does not have falls back the same way. The element is
  measured and drawn with the same fonts. Other elements keep the page's fonts.
- Class tokens in the current data: `line`, `head`, `header`, `g`, `r`, `t`, `mg`, `sq`, `ragged`, `single`,
  `catch`, `center`, `fit`, `daf`, `mg-title`, `dropword`, `special`, `diagram`, `rule`, `short-translation`. A
  reader ignores tokens it does not know.
- **`short-translation`**: a line of a translation (such as Onkelos) set alone and centered because its verse is
  short. It marks what the layout decided; a reader draws the element exactly as without it.

### Runs

`runs` is an array of runs in one of these forms:

| form | use |
|---|---|
| `[text, flags]` | a run that says nothing about its source: spaces only, an empty run, or text that was not classified |
| `[text, flags, anchor]` | a run whose words are in a source, or `null` |
| `[text, flags, anchor, target]` | also points to a text the run refers to (needs renderer 0.11.0) |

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
  | `square` | the square font at regular weight; it does not change the size (needs renderer 0.11.0) |
  | `title` | the title font at regular weight; it does not change the size (needs renderer 0.11.0) |
  | `hang` | together with `mk`, in a page header or an enlarged word: the mark takes no width, so the word stays in its place. A mark that follows it directly is drawn beside it. In a header, and in an enlarged word with `"jc":"flex-start"`, it stands higher than a usual mark, above the word: it is centered in the height of the element like the word, by its own size, and raised from there by 0.85 of its size (needs renderer 0.11.0) |
  | `chapter` | the run is a chapter number; drawn exactly as without the flag (its other flags style it) |
  | `commentary-verse` | the run is a verse number inside a commentary; drawn exactly as without the flag |

  When several flags set the font (`b`, `lead`, `cap`, `rashi`, `square`, `title`), the innermost of them decides.
  A reader keeps flags it does not know and draws the text as if they were absent, so a page that uses a flag
  newer than its reader is drawn differently; a host prevents this by checking the required renderer
  (see [Required renderer](#required-renderer)).
- **Coordinates for readers:** positions are in percent of the page; a display program chooses its own pixel
  units (the Flutter package lays out at a width of 1000 logical pixels and scales).
  Two neighbouring runs may have the same flags. A run of spaces only (between two styled words) is a run like
  any other.
- A page can have no elements (`"els":[]`).
- **`anchor`** (optional): where the run's words are in the Otzaria text. See [Anchors](#anchors).
- **`target`** (optional): the text the run refers to. See [Targets](#targets).

### Sources

`srcs` is an optional array of the text addresses that runs point to by index, from 0:

| key | type | meaning |
|---|---|---|
| `ref` | string | the address of the line in its book (`heRef`) |
| `title` | string | the title of the book; required in an entry used as a target |
| `lineIndex` | integer | the line's index in the book, from 0 |

`title` and `ref` together identify the line. `lineIndex` is a hint that saves a lookup: line numbers can change
between releases of the text, so a host that finds another `ref` there must look the line up by `title` and `ref`.

Readers that do not need sources ignore `srcs`, the anchors and the targets. When no run has an anchor, `meta` has
`sources = none`.

### Anchors

| anchor | meaning |
|---|---|
| `[srcIndex, firstWord]` | the run's words are the words of the source line `srcs[srcIndex]` from `firstWord` on, as many as the run has |
| `[srcIndex, firstWord, n]` | the same, with the number of words written out: the `n` words of the run are the `n` words of the source |
| `[srcIndex, firstWord, nSource, nText]` | the print differs from the source: the `nText` words of the run stand for `nSource` words of the source (needs renderer 0.11.0) |
| `null` | the run was reviewed and has no official source |

A run without an anchor was not classified; an explicit `null` says that it was, and that its words are in no
official source. Both leave the run without a source. A program that writes a page back keeps the difference.

For example, with `srcs[0]` a line of the text:

- Two words that the print abbreviates into one (`תא שמע` printed as `ת"ש`): `[0, 12, 2, 1]`.
- One word replaced by another: `[0, 5, 1, 1]`.
- A word the print adds before word 37: `[0, 37, 0, 1]`.
- Words of the source that the print leaves out have no run. They are a gap in the sequence of anchors, which is
  valid.

Rules for the counts:

- `n` and `nText` are the number of words of the run's `text`, by the [word rule](#counting-source-words), and at
  least 1.
- `nSource` is 0 or more. 0 is an insertion, placed before the word `firstWord`.
- `firstWord + n` and `firstWord + nSource` are at most the number of words of the source line. So an insertion
  after the last word has `firstWord` equal to that number.
- In a run with four numbers no printed word corresponds to a particular source word; the run as a whole stands
  for the whole source range. A writer splits the text so that only the part that differs is such a run.
- When such a part is broken between two printed lines, the runs on both lines carry the same source range.
- Two runs may point to the same source word, for example when the style changes inside a word.

Rules for the text. Texts are compared by their letters only: nikud, cantillation marks and punctuation are
ignored, and a final letter equals its ordinary form.

- With two or three numbers the letters of the run equal those of the source words. The first and the last word
  may be a part of the source word.
- With four numbers the text must differ from the source. Where it is equal the anchor has three numbers, so that
  a reader can trust four numbers to mean a difference.

A reader of a page does not have the source text and does not check these rules; they bind writers and programs
that validate a page against its sources.

### Targets

Needs renderer 0.11.0. `target` is an index into `srcs`: the text a reader opens from this run, such as the place
a printed reference names or the note a reference mark belongs to. The entry must have `title` and `ref`.

```
[" פסחים ד.", [], null, 7]          a reference that is in no source text
["א", ["mk"], null, 7]              a reference mark
["כדאיתא בפסחים", [], [0, 20, 2], 7]   a reference inside the text of a source
```

- A target is not a source of the run. It does not take part in copying with sources, in finding the words of a
  source on the page, or in what the page covers.
- A run has at most one target; two references in a row are two runs.
- Two adjacent marks with different targets are two `mk` runs. When either of them has a target, the first or the
  second, the two are drawn without the usual gap between them, so they take the same width as one run with both
  letters. When neither has one, the gap stays.
- A host that finds the book but not the `ref` can open the book; without the book the run is not a link.

### Counting source words

`firstWord` in an anchor (`DafRunSource.firstWord`) is the ordinal, from 0, of the word that the run's first letter
belongs to among the words of the stored Otzaria line of `srcs[srcIndex]`. With two or three numbers, the words a
run covers are that word and one more for each later word in the run's `text`. With four numbers they are the
`nSource` words from `firstWord` on, whatever the number of words in the `text`. The words of a run's `text` (`n`,
`nText`, or a count that a host keeps) are counted by step 4 below. Readers, the app and page generators must
count words in the stored line exactly like this:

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
have no source words: their anchor is absent or `null`, they are not counted, and they can have a target.

A tokenizer that splits at every tag gives two tokens for `בערבין</b>.`, which is one word here. A writer of
anchors must not use such a tokenizer as it is: its ordinals drift from this count after every tag inside a word.

## Compatibility rules

- A new optional key, class token, flag or anchor form does not change the version (`v` in the page, `version` in
  `meta`). Readers ignore what they do not know, so an older reader can draw such a page differently from what
  was intended, or refuse it when an element takes its `c` from a style. It does not say that something is
  missing. A host must therefore check the required renderer before it shows a page.
- A program that writes or imports pages should refuse keys, flags and class tokens that are not in this document,
  so that a mistake is not ignored silently.
- Changing the meaning or the unit of an existing key, or a new required key, raises `version`.
- The sample pages in `test/fixtures/` are the reference for readers.

### Required renderer

The page does not name the renderer it needs. Whoever publishes pages records the oldest version that draws them
as intended, and the host compares it with its own (`dafRendererSupports` in the Flutter package). Renderer 0.11.0
is needed by a page with any of these:

| in the page | when |
|---|---|
| an anchor of four numbers | present |
| a run target | present |
| the flags `square`, `title`, `hang` | on any run |
| `natural` | `true` |
| `gaps`, `rows` | present and not empty |
| the class `rule` | present |
| `faces`, `styles` | present and not empty |

The versions that other keys need: a non-null `track` on an element needs 0.9.0, and diagrams (`v:2`) need 0.8.0.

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
