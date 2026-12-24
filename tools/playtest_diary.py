#!/usr/bin/env python3
"""Prints the diary of a playtest report, one entry a line: python3 tools/playtest_diary.py <latest.json>...

Reports live in the collector on the server and are read through SSH, see docs/debian_game_deployment.md.
An entry begins with the match second. A line with "|" says how both sides stood: age, people/homes,
villagers, soldiers, lost, food, wood, gold.
"""
import json
import re
import sys


def entries(report):
    pages = [event["fields"].get("text", "") for event in report.get("events", []) if event.get("kind") == "diary"]
    return re.split(r"; (?=\d+\.\d )", "; ".join(pages)) if pages else []


def main():
    for path in sys.argv[1:]:
        with open(path, encoding="utf-8") as file:
            report = json.load(file)
        device = report.get("device", {})
        size = device.get("css_canvas", {})
        print("==", report.get("build", {}).get("version"), report.get("sent_at_utc"), device.get("platform"),
              "%dx%d" % (size.get("width", 0), size.get("height", 0)), report.get("context", {}))
        lines = entries(report)
        for line in lines:
            seconds, _, words = line.partition(" ")
            try:
                print("%d:%04.1f %s" % (float(seconds) // 60, float(seconds) % 60, words))
            except ValueError:
                print("      ", line)
        touches = sum(1 for line in lines if re.match(r"[\d.]+ (card|map|pan|pinch|box|pull)", line))
        print("-- %d entries, %d touches" % (len(lines), touches) if lines else "-- no diary in this report")


if __name__ == "__main__":
    main()
