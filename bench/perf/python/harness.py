#!/usr/bin/env python3
"""Python lane of the public performance ledger (#673).

    python bench/perf/python/harness.py \
        --corpus tmp/perf-corpus --out tmp/perf-results/python.json

Measures parse, parse->CoreModel, serialize and cross-format convert with
the ceradoc pyo3 wheel over the materialised corpus, using the same timing
protocol as bench/perf/ruby_harness.rb. The Python binding exposes no HTML
conversion method, so the convert->HTML stage is recorded unavailable.
"""

import argparse
import hashlib
import json
import os
import platform
import sys
import time

FORMATS = ["asciidoc", "markdown"]
CORPORA = ["fixtures", "vectors", "synthetic-1mb"]
MIN_PASS_SECONDS = 0.5
MAX_PASSES = 5
CALIBRATION_ROUNDS = 20
CALIBRATION_DATA = b"0123456789abcdef" * 65536


def clock():
    return time.perf_counter()


def documents(corpus_dir, fmt, corpus):
    directory = os.path.join(corpus_dir, fmt, corpus)
    names = sorted(
        name
        for name in os.listdir(directory)
        if os.path.isfile(os.path.join(directory, name))
    )
    docs = []
    for name in names:
        with open(os.path.join(directory, name), encoding="utf-8") as handle:
            text = handle.read()
        docs.append({"name": name, "text": text, "bytes": len(text.encode("utf-8"))})
    return docs


def digest_outputs(outputs):
    inner = [hashlib.sha256(output.encode("utf-8")).hexdigest() for output in outputs]
    return hashlib.sha256("\n".join(inner).encode("utf-8")).hexdigest()


def measure(docs, digest, func):
    accepted = []
    outputs = []
    errors = []
    for doc in docs:
        try:
            out = func(doc["text"])
        except Exception as err:  # noqa: BLE001 - recorded as data
            errors.append(
                {"document": doc["name"], "error": f"{type(err).__name__}: {str(err)[:200]}"}
            )
            continue
        accepted.append(doc)
        if digest and out is not None:
            outputs.append(out)

    passes = []
    while True:
        started = clock()
        for doc in accepted:
            func(doc["text"])
        passes.append(clock() - started)
        if sum(passes) >= MIN_PASS_SECONDS or len(passes) >= MAX_PASSES:
            break

    median = sorted(passes)[len(passes) // 2]
    total_bytes = sum(doc["bytes"] for doc in accepted)
    result = {
        "documents": len(accepted),
        "bytes": total_bytes,
        "iterations": len(passes),
        "seconds_per_iteration": round(median, 6),
        "throughput_bps": round(total_bytes / median, 1) if median > 0 else 0.0,
    }
    if digest:
        result["output_sha256"] = digest_outputs(outputs)
    return result, errors


def calibrate():
    times = []
    for _ in range(3):
        started = clock()
        for _ in range(CALIBRATION_ROUNDS):
            hashlib.sha256(CALIBRATION_DATA).digest()
        times.append(clock() - started)
    return {"workload": "sha256_1mb_x20", "seconds": round(min(times), 6)}


def cpu_model():
    try:
        with open("/proc/cpuinfo", encoding="utf-8") as handle:
            for line in handle:
                if line.startswith("model name"):
                    return line.split(":", 1)[1].strip()
    except OSError:
        pass
    return platform.processor() or None


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--corpus", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--runtime", default="python")
    args = parser.parse_args()

    import ceradoc  # imported after argparse so usage errors do not need the wheel

    engine = ceradoc.Ceradoc()

    try:
        from importlib.metadata import version as package_version

        binding_version = package_version("ceradoc")
    except Exception:  # noqa: BLE001 - metadata may be absent in a source tree
        binding_version = None

    with open(os.path.join(args.corpus, "manifest.json"), encoding="utf-8") as handle:
        manifest = json.load(handle)

    stages = {
        "asciidoc": {
            "parse": lambda text: engine.parse("document", text),
            "parse_to_core": engine.parse_to_core,
            "serialize": engine.serialize_core_to_adoc,
            "convert": engine.convert_asciidoc_to_markdown,
        },
        "markdown": {
            "parse": engine.parse_markdown,
            "parse_to_core": engine.parse_markdown_to_core,
            "serialize": engine.serialize_core_to_markdown,
            "convert": engine.convert_markdown_to_asciidoc,
        },
    }

    results = []
    errors = []
    for fmt in FORMATS:
        for corpus in CORPORA:
            docs = documents(args.corpus, fmt, corpus)
            # parse
            measured, errs = measure(docs, False, stages[fmt]["parse"])
            results.append({"format": fmt, "corpus": corpus, "stage": "parse", **measured})
            errors.extend({**e, "format": fmt, "corpus": corpus, "stage": "parse"} for e in errs)

            # parse_to_core
            measured, errs = measure(docs, False, stages[fmt]["parse_to_core"])
            results.append(
                {"format": fmt, "corpus": corpus, "stage": "parse_to_core", **measured}
            )
            errors.extend(
                {**e, "format": fmt, "corpus": corpus, "stage": "parse_to_core"} for e in errs
            )

            # serialize: prepare cores untimed
            cores = []
            for doc in docs:
                try:
                    cores.append((doc, stages[fmt]["parse_to_core"](doc["text"])))
                except Exception as err:  # noqa: BLE001
                    errors.append(
                        {
                            "document": doc["name"],
                            "error": f"{type(err).__name__}: {str(err)[:200]}",
                            "format": fmt,
                            "corpus": corpus,
                            "stage": "serialize",
                        }
                    )
            serialize = stages[fmt]["serialize"]
            core_docs = [
                {"name": doc["name"], "text": core, "bytes": doc["bytes"]}
                for doc, core in cores
            ]
            measured, errs = measure(core_docs, True, serialize)
            results.append({"format": fmt, "corpus": corpus, "stage": "serialize", **measured})
            errors.extend(
                {**e, "format": fmt, "corpus": corpus, "stage": "serialize"} for e in errs
            )

            # convert (cross-format)
            measured, errs = measure(docs, True, stages[fmt]["convert"])
            results.append({"format": fmt, "corpus": corpus, "stage": "convert", **measured})
            errors.extend(
                {**e, "format": fmt, "corpus": corpus, "stage": "convert"} for e in errs
            )

    fragment = {
        "schema": 1,
        "kind": "runtime",
        "runtime": args.runtime,
        "runtime_version": platform.python_version(),
        "platform": platform.platform(),
        "gem_version": binding_version,
        "engine": {
            "rev": os.environ.get("PERF_ENGINE_REV"),
            "binding": "ceradoc pyo3 wheel",
        },
        "environment": {
            "runner": os.environ.get("RUNNER_NAME", "local"),
            "os": f"{platform.system()} {platform.machine()}",
            "cpu": cpu_model(),
            "python": platform.python_version(),
        },
        "corpus": {
            "manifest_sha256": manifest.get("manifest_sha256"),
            "commit": manifest.get("commit"),
        },
        "calibration": calibrate(),
        "notes": [
            "Python binding (pyo3) exposes parse, parse->CoreModel, serialize and cross-format convert; no HTML conversion method is exposed, so convert->HTML is unavailable in this lane."
        ],
        "results": results,
        "errors": errors,
        "unavailable_stages": ["convert_html"],
    }

    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as handle:
        json.dump(fragment, handle, indent=2)
        handle.write("\n")
    print(
        f"{args.runtime}: {len(results)} measurements, {len(errors)} document errors -> {args.out}",
        file=sys.stderr,
    )


if __name__ == "__main__":
    main()
