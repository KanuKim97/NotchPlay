"""Combine CSV output from Performance.swift, keeping all repeated observations."""
import csv
import pathlib
import statistics
import sys

def load(folder, build, state):
    with (folder / f"{build}-{state}.csv").open() as source:
        rows = list(csv.DictReader(line for line in source if not line.startswith("#")))
    if len(rows) != 3 or not all(11.9 <= float(row["seconds"]) <= 13 for row in rows):
        raise ValueError(f"Check sampling duration for {build}-{state}")
    return rows

def main():
    folder, out = map(pathlib.Path, sys.argv[1:])
    samples = []
    for mode in ("idle", "play"):
        old, new = (load(folder, b, mode) for b in ("before","after"))
        for build, data in [("before",old), ("after",new)]:
            samples.extend(dict(build=build,mode=mode,**row) for row in data)
        print(mode)
        for metric in ("cpu_percent","footprint_MiB","rss_MiB","energy_mJ","average_mW","wakeups"):
            a,b = [statistics.mean(float(r[metric]) for r in data) for data in (old,new)]
            change = f"{(b/a-1)*100:+.1f}%" if a else "n/a"
            print(f"{metric}: {a:.4f} -> {b:.4f} ({change})")
    with out.open("w", newline="") as dest:
        writer = csv.DictWriter(dest,fieldnames=list(samples[0]))
        writer.writeheader()
        writer.writerows(samples)

if __name__ == "__main__":
    main()
