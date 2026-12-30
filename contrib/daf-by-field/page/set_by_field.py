"""Divide the words of a page field by field, for the evenest spaces.

    python set_by_field.py taanis-5a.json

A field is a stretch of text whose lines keep one shape: where the column turns narrower or wider,
or a new heading starts, a new field starts. It keeps its place, its number of lines, its first word
and its last word. Inside it the words move freely from line to line. No packages are needed.
"""
import json
import sys
from pathlib import Path


def space(words, width, punctuation_gap):
    """The space between words when these words fill a line of this width."""
    ink = sum(w["width_mm"] for w in words)
    signs = sum(w["style"] == "punctuation" for w in words[1:])
    spaces = len(words) - 1 - signs
    return (width - ink - signs * punctuation_gap) / spaces if spaces else -9


def cost(gap, even, least):
    """How far a line is from the field's even space; tight lines count more than open ones."""
    off = (gap - even) / even
    return off * off * (1 if off > 0 else 1.6) + (0 if gap >= least else 50 * (1 + least - gap))


def divide(field):
    """The number of words on each line: the best of all divisions, found line after line."""
    words, count = field["words"], len(field["lines"])
    widths = [line["right_mm"] - line["left_mm"] for line in field["lines"]]
    sign, least = field["punctuation_gap_mm"], field["least_gap_mm"]
    signs = sum(w["style"] == "punctuation" for w in words)
    ink = sum(w["width_mm"] for w in words)
    even = (sum(widths) - ink - signs * sign) / (len(words) - signs - count)

    # A line never starts with a sign, or inside a reference in parentheses.
    no_start, depth = set(), 0
    for i, w in enumerate(words):
        if depth or w["style"] == "punctuation":
            no_start.add(i)
        depth += w["text"].count("(") - w["text"].count(")")

    best = [{0: (0.0, 0)}]
    for width in widths:
        row = {}
        for start, (so_far, _) in best[-1].items():
            for end in range(start + 2, min(start + 40, len(words)) + 1):
                if end in no_start:
                    continue
                total = so_far + cost(space(words[start:end], width, sign), even, least)
                if end not in row or total < row[end][0]:
                    row[end] = (total, start)
        best.append(row)

    cuts = [len(words)]
    for row in reversed(best[1:]):
        cuts.append(row[cuts[-1]][1])
    cuts.reverse()
    return [b - a for a, b in zip(cuts, cuts[1:])]


def main():
    page = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
    for field in page["fields"]:
        counts, at = divide(field), 0
        print(f"\n{field['text']}, {len(counts)} lines")
        for count, line in zip(counts, field["lines"]):
            words, at = field["words"][at:at + count], at + count
            gap = space(words, line["right_mm"] - line["left_mm"], field["punctuation_gap_mm"])
            print(f"{gap:5.2f} mm  {' '.join(w['text'] for w in words)}")


if __name__ == "__main__":
    main()
