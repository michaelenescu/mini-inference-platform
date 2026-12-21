"""Summarise a Jaeger export: where the time goes in each request to the gateway.

Usage: python scripts/analyze_traces.py traces.json
       python scripts/analyze_traces.py            (latest file saved by bench.ps1)
(traces.json = Jaeger's "Download Results" button on a search)

For each trace, the durations of each step are computed from the start and end
times of its spans; then the median and p95 of each step over all the traces.
"""
# read the file name given on the command line
import sys
# read Jaeger's JSON export
import json
# find the latest traces file under results/
from pathlib import Path
# median of a list of numbers
from statistics import median


def percentile(values, p):
    """Value under which a share p of the values fall (p=0.95 for the p95)."""
    ordered = sorted(values)
    # index of that value in the sorted list, never past the last one
    index = min(len(ordered) - 1, int(p * len(ordered)))
    return ordered[index]


def ms(start_ns, end_ns):
    """Duration in milliseconds between two times given in nanoseconds."""
    return (int(end_ns) - int(start_ns)) / 1_000_000


def spans_of(trace):
    """All the spans of one trace, and the resource attributes (service, runtime...)."""
    # bench.ps1 saves Jaeger's API format: times in microseconds, names in operationName
    if "spans" in trace:
        return jaeger_api_spans(trace)
    spans, resource = [], {}
    for resource_spans in trace["resourceSpans"]:
        # resource attributes: service.name, gateway.runtime if set...
        for attribute in resource_spans["resource"]["attributes"]:
            resource[attribute["key"]] = list(attribute["value"].values())[0]
        # spans are grouped by the library that created them (fastapi, httpx, redis)
        for scope_spans in resource_spans["scopeSpans"]:
            spans += scope_spans["spans"]
    return spans, resource


def jaeger_api_spans(trace):
    """Same as spans_of, for the format of Jaeger's /api/traces (saved by bench.ps1)."""
    spans = []
    for span in trace["spans"]:
        start_ns = span["startTime"] * 1000
        # converted to the field names of the "Download Results" format
        spans.append({"name": span["operationName"], "startTimeUnixNano": start_ns,
                      "endTimeUnixNano": start_ns + span["duration"] * 1000})
    # the process carries the service name and the resource attributes
    process = next(iter(trace["processes"].values()))
    resource = {tag["key"]: tag["value"] for tag in process.get("tags", [])}
    resource["service.name"] = process["serviceName"]
    return spans, resource


def steps_of(trace):
    """Duration of each step of one request, in ms; None for a trace without a TEI call."""
    spans, resource = spans_of(trace)
    # first span with that name, or None
    by_name = lambda name: next((s for s in spans if s["name"] == name), None)
    request, tei = by_name("POST /embed"), by_name("POST")
    # a cache hit has no TEI call: this script looks at requests without cache
    if request is None or tei is None:
        return None
    steps = {
        "runtime": resource.get("gateway.runtime", "windows"),
        "whole request": ms(request["startTimeUnixNano"], request["endTimeUnixNano"]),
        # Python work and Redis commands before the call (INCR of /stats, GET of the cache...)
        "before TEI call": ms(request["startTimeUnixNano"], tei["startTimeUnixNano"]),
        "TEI call (httpx POST)": ms(tei["startTimeUnixNano"], tei["endTimeUnixNano"]),
        # JSON decoding, SET if the cache is used, building the response
        "after TEI call": ms(tei["endTimeUnixNano"], request["endTimeUnixNano"]),
    }
    # one extra line per Redis command found (GET, SET, INCRBY...), whatever the gateway version
    for span in spans:
        if span["name"].isupper() and span["name"] != "POST":
            steps[f"Redis {span['name']}"] = ms(span["startTimeUnixNano"], span["endTimeUnixNano"])
    return steps


def load_traces(path):
    """Read a Jaeger export: "Download Results" (UI) or the /api/v3 answer saved by bench.ps1."""
    with open(path, encoding="utf-8") as f:
        text = f.read()
    # /api/v3 may send several JSON objects one after the other: read them all
    decoder, position, objects = json.JSONDecoder(), 0, []
    while position < len(text):
        if text[position].isspace():
            position += 1
            continue
        obj, position = decoder.raw_decode(text, position)
        objects.append(obj)
    # "Download Results" format: already one entry per trace
    if len(objects) == 1 and "data" in objects[0]:
        return objects[0]["data"]
    # /api/v3 format: spans of every trace mixed together, regrouped by traceId
    by_trace = {}
    for obj in objects:
        for resource_spans in obj.get("result", obj).get("resourceSpans", []):
            for scope_spans in resource_spans["scopeSpans"]:
                for span in scope_spans["spans"]:
                    one = {"resource": resource_spans["resource"], "scopeSpans": [{"spans": [span]}]}
                    by_trace.setdefault(span["traceId"], []).append(one)
    return [{"resourceSpans": parts} for parts in by_trace.values()]


def main(path):
    traces = load_traces(path)
    # one dict of step durations per request, skipping the ones without a TEI call
    requests = [steps for steps in map(steps_of, traces) if steps is not None]
    print(f"{len(traces)} traces read, {len(requests)} requests with a TEI call\n")

    # one table per runtime (windows / linux) if the export mixes both
    for runtime in sorted({r["runtime"] for r in requests}):
        rows = [r for r in requests if r["runtime"] == runtime]
        total = sum(r["whole request"] for r in rows)
        print(f"== gateway on {runtime}: {len(rows)} requests")
        print(f"{'step':<28}{'median':>9}{'p95':>9}{'max':>9}{'share':>8}")
        # every step seen in these requests, in order of first appearance
        names = list(dict.fromkeys(k for r in rows for k in r if k != "runtime"))
        for step in names:
            values = [r[step] for r in rows if step in r]
            share = 100 * sum(values) / total
            print(f"{step:<28}{median(values):>9.1f}{percentile(values, 0.95):>9.1f}"
                  f"{max(values):>9.1f}{share:>7.0f}%")
        # how many TEI calls went straight through, at TEI's own speed (~150 ms)
        fast = sum(1 for r in rows if r["TEI call (httpx POST)"] < 250)
        print(f"TEI calls under 250 ms: {fast} of {len(rows)}\n")


def latest_traces():
    """Most recent traces file saved by bench.ps1, or None if there is none."""
    # every *_traces.json under results/, newest last
    files = sorted(Path("results").glob("**/*_traces.json"), key=lambda f: f.stat().st_mtime)
    return files[-1] if files else None


if __name__ == "__main__":
    # a file given on the command line, otherwise the latest one saved by bench.ps1
    path = sys.argv[1] if len(sys.argv) > 1 else latest_traces()
    if path is None:
        sys.exit("No traces file: give one, e.g. python scripts/analyze_traces.py results/without_cache/<name>_traces.json")
    print(f"File: {path}")
    main(path)
