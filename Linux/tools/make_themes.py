#!/usr/bin/env python3
"""Writes tweakaroo/themes.json and lines.json from Windows/src (Model.cs and Words.cs), so both versions
share one set of themes and daily lines.

Run it again after changing them there. A test fails if they no longer match."""
import json
import pathlib
import re

HERE = pathlib.Path(__file__).resolve().parent.parent
MODEL = HERE.parent / "Windows" / "src" / "Model.cs"
WORDS = HERE.parent / "Windows" / "src" / "Words.cs"
OUT = HERE / "tweakaroo" / "themes.json"
LINES = HERE / "tweakaroo" / "lines.json"


def value(text):
    text = text.strip()
    if text in ("true", "false"):
        return text == "true"
    if re.fullmatch(r"-?[\d.]+", text):
        return float(text)
    return text.split(".")[-1]      # WallStyle.Aurora -> Aurora


def parse(source):
    themes = []
    head = re.compile(r'T\("(\w+)", "([^"]+)", "([^"]+)", new RGB\(([^)]+)\), new RGB\(([^)]+)\), f =>\s*\{(.*?)\}\)', re.S)
    for id_, name, blurb, a, b, body in head.findall(source):
        sets = {k: value(v) for k, v in re.findall(r"f\.([\w.]+) = ([^;]+);", body)}
        themes.append({"id": id_, "name": name, "blurb": blurb, "a": [float(x) for x in a.split(",")],
                       "b": [float(x) for x in b.split(",")], "set": sets})
    return themes


def parse_lines(source):
    block = source.split("string[] Lines =")[1].split("};")[0]
    return [json.loads(s) for s in re.findall(r'"(?:[^"\\]|\\.)*"', block)]


if __name__ == "__main__":
    found = parse(MODEL.read_text(encoding="utf-8"))
    OUT.write_text("[\n" + ",\n".join(json.dumps(t) for t in found) + "\n]\n", encoding="utf-8")
    lines = parse_lines(WORDS.read_text(encoding="utf-8"))
    LINES.write_text(json.dumps(lines, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
    print(len(lines), "daily lines written")
    print("%d themes written" % len(found))
