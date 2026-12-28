#!/usr/bin/env python3
"""Prints benchmark results: median, 99th percentile, and worst milliseconds, then frames missed."""
import json
import sys


def timing(value):
    if not value:
        return "-"
    return (f"{value['median']:.2f} / {value['p99']:.2f} / {value['worst']:.2f}"
            f" ({value['framesOverBudget']} over, {value['framesMissed']} missed of {value['frames']},"
            f" at {value.get('framesPerSecond', 0):.0f} Hz)")


for path in sys.argv[1:]:
    for result in json.load(open(path)):
        wrapping = "wrapped" if result["isWrapping"] else "unwrapped"
        print(f"{result['editor']}, {result['file']}, {wrapping}: open {result['openMilliseconds']:.1f} ms,"
              f" {result['memoryMegabytes']:.0f} MB")
        for name, key in (("key", "keystroke"), ("scroll", "slowScroll"), ("fling", "fastScroll")):
            print(f"    {name:7}{timing(result.get(key))}")
