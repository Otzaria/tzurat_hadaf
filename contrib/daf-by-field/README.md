# Setting the daf field by field, with a narrower Rashi letter

A proposal, with one page made this way: Taanis 5a. Nothing in the package changes, and this folder is
left out of the pub.dev archive (`.pubignore`).

| Folder | What is in it |
|---|---|
| `pictures/` | The page in two Gemara letters, a PDF, and two comparisons |
| `font-files/` | Mesader Rashi E, Mesader Vilna Narrow Balanced |
| `font-tools/` | The programs that make the two fonts from the Mekorot fonts |
| `page/` | The page as data, and the program that divides the words |
| `AGENT.md` | How all of it was made, written for a coding agent |

## Licences

- **Mesader Rashi E**: modified from Mekorot-Rashi 000.003, LPPL 1.3c, as that font's own name table states.
  The unmodified font: [palmoni5/mekorot, archive/sourceforge/Rashi](https://github.com/palmoni5/mekorot/tree/HEAD/archive/sourceforge/Rashi).
- **Mesader Vilna Narrow Balanced**, `MesaderVilna-2.ttf`: modified from Mekorot-Vilna (Moshe Wagner), from Drugulin CLM
  (Maxim Iorsh, Culmus), GPL 2 or later: `font-files/GPL-2.0.txt`, `font-files/MesaderVilna-LICENSE.txt`.
- **`page/taanis-5a.json`** and the pages in `pictures/`: text and line breaks adapted from
  [SoferBooks](https://github.com/soferbooks/tzurat-hadaf-files), CC BY-SA 4.0, amended against the 1886 Vilna print.
- **The print**: Duke University Libraries, [Internet Archive](https://archive.org/details/talmudbavliimkol891unse), leaf 298.
- **OT Vilna** (Levi Chyrek) appears in pictures only, unchanged, as a test for Otzaria. The font file is not here.
- **The programs**: MIT, like this repository.
