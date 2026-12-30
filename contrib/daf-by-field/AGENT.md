# For the agent: how this page was made

Goal: a daf that has the shape of the Vilna page and is comfortable to read on a screen. The reader should
recognise the page at once, and no line should have holes between its words.

Made and measured on one page, Taanis 5a. It has not been run inside this package.

## 1. Lock the field, not the line

Copying the words of every printed line forces a different font into lines that were cast for another one, so
some lines come out open and others tight. The shape of the page does not depend on that. It depends on the fields.

A **field** is a stretch of one text whose lines keep one shape. A new field starts where the column turns wider or
narrower, or where a new large opening word stands. A field keeps:

- its place on the page and the two edges of each line;
- its number of lines;
- its first word and its last word.

Inside it the words move freely. `page/set_by_field.py` finds the best of all divisions, line after line (dynamic
programming, as in TeX's paragraphs). For a line whose word space is `g`, in a field whose even space is `e`:

    cost = ((g - e) / e)^2          when the line is open
    cost = 1.6 * ((g - e) / e)^2    when it is tight
    + 50 * (1 + least - g)          when g is under the least space allowed

    e = (all line widths - all word widths - spaces before signs) / number of word spaces

A line never starts with a colon, and a reference in parentheses is not divided.

What it did on Taanis 5a (largest word space, in mm; 1,082 words, the same words in the same order):

| | Vilna's words on every line | By field | By field, Gemara letter larger |
|---|---|---|---|
| Gemara, our Vilna | 3.76 | 3.11 | 2.73 (4% larger) |
| Gemara, OT Vilna | 4.14 | 3.22 | 2.85 (5% larger) |
| Rashi | 3.76 | 3.16 | 3.16 |
| Tosafos | 3.21 | 2.77 | 2.77 |

In our Vilna, 46 of the 120 lines hold different words than in the print.

What it saves: only the shape of each field and its first and last word have to be right against the print, not both
ends of every line.

    python page/set_by_field.py page/taanis-5a.json

prints every line with its word space. The word widths in the JSON are in mm, for the font and size named there.
For another font, measure the words again with HarfBuzz.

## 2. The Rashi letter: Mesader Rashi E

Mekorot-Rashi made narrower by one rule for all letters. Height and vertical strokes stay; the white gives way.

At the same letter height, the Rashi words of this page take 12.0% less width than in Mekorot SemiBold (the
package's default) and 5.2% less than in Mekorot-Rashi. It is lighter than SemiBold.

The rule, in units of 1/1000 em, for a letter `w` wide:

    z = clip((w - 95) / 440, 0, 1)
    r = s * (0.028 + 0.105 * (3z^2 - 2z^3))      how much width it loses: wide letters more, vav and yud little

- `s` is the strength: 0.35 is E. At 1.0 it is version D, which fits more still but looks lighter on a full daf.
- The loss is not spread evenly across the letter. The letter is cut into 132 horizontal slices, and each crossing of
  ink, `a` to `b`, protects its place: `exp(-((b-a)/152)^2)`, fading with distance (sigma 15). Stems and their
  shoulders are protected, open white is not.
- `0.20 + 0.80 * exp(-4.2 * protection)`, smoothed and scaled to a mean of 1, says how much each place gives.
  No place loses more than 21.4%.
- New x = the integral of (1 - loss). y does not change, so tops and bottoms stay aligned.
- Side bearings shrink by 0.64 r, the word space by 5.3%.
- Kerning for each pair of letters leans toward the spacing measured on the 1886 print (`spacing-1886.json`).

    python font-tools/narrow_rashi.py Mekorot-Rashi.ttf OUT.ttf 0.35

gives every glyph and all the spacing of `font-files/MesaderRashi-E.ttf`. The same rule can be tried on SemiBold.

## 3. The Gemara letter

Two are shown, and the choice is open.

- **OT Vilna**, unchanged, 5% larger. Its shapes are nearer to the print.
- **Mesader Vilna Narrow Balanced**, from Mekorot-Vilna, 4% larger. First narrowed, `narrow_vilna.py`:
  `r = 0.017 + 0.086 * (3t^2 - 2t^3)`, `t = clip((w - 390) / 480, 0, 1)` in units of 1/2048 em, with thin strokes and
  narrow whites protected. Then balanced, `balance_vilna.py`: heavy strokes lose up to 15 units, thin ones gain about 3,
  and the joins at the foot of ב כ מ ט ם ס פ ש gain up to 4.5 more, so they do not break. Words take 7.6% less width than
  in Mekorot-Vilna at the same height. Its shapes are still Drugulin's, not Vilna's.

If there is a better Vilna font, and its designer agrees, the same two steps can be tried on it.

    cd font-tools && python narrow_vilna.py && python balance_vilna.py

## 4. How the page was drawn

No TeX and no word processor. Python: fontTools for the fonts, HarfBuzz for shaping, PyMuPDF for the PDF. The edges and
the baseline of each line were measured on the 1886 scan (350 ppi). Text and line breaks came from SoferBooks and were
corrected against the scan. The large opening words are the Gemara letter at 1.43 times its size. The drawing program
itself is tied to our folders and is not here; the PDF is its result.

## 5. In this package

From reading `doc/DAF-FORMAT.md`, not tested:

- No change to the format or the renderer should be needed. The generator divides each field and writes ordinary `line`
  elements, justified as today.
- The page names the font, `"fonts": {"rashi": "Mesader Rashi E"}`, and the host registers it in `DafStyle.faces` with the
  baseline from the font file.
- `df` was fitted to Mekorot SemiBold, so it has to be computed again for this font.
- A check that compares the start of every line with the print has to compare the first and last word of each field.

## Still open

- Side notes are not on this page. When a word moves to another line, its note has to move with it.
- One page only. Pages with short or broken fields need trying before a whole masechta.
- The running heading is provisional.
