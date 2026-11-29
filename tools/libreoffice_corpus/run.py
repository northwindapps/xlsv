#!/usr/bin/env python3
"""Drive LibreOfficeCorpusTests over the whole manifest, surviving crashes/hangs.

Each sheet's result lands in results/out/<file>#<n>.json. If the test process
dies (crash) or one sheet stays in progress longer than --hang seconds, that
sheet id is recorded in results/out/skip.txt + results/failures.tsv and the
test is relaunched; already-finished sheets are skipped, so it resumes.

usage: run.py [--no-build] [--hang 90] [--sim "iPhone 17"]
then:  compare.py
"""
import argparse
import os
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
RESULTS = os.path.join(HERE, "results")
OUT = os.path.join(RESULTS, "out")
MANIFEST = os.path.join(RESULTS, "manifest.json")


def xcodebuild(action, sim, log_path, extra_env=None):
    cmd = ["xcodebuild", action, "-workspace", os.path.join(REPO, "XLSV.xcworkspace"),
           "-scheme", "XLSV", "-destination", "platform=iOS Simulator,name=%s" % sim,
           "-only-testing:XLSVTests/LibreOfficeCorpusTests"]
    env = dict(os.environ, **(extra_env or {}))
    return subprocess.Popen(cmd, cwd=REPO, env=env, stdout=open(log_path, "w"), stderr=subprocess.STDOUT)


def record_failure(sheet_id, kind):
    with open(os.path.join(OUT, "skip.txt"), "a") as fh:
        fh.write(sheet_id + "\n")
    with open(os.path.join(RESULTS, "failures.tsv"), "a") as fh:
        fh.write("%s\t%s\n" % (sheet_id, kind))
    print("  !! %s: %s" % (kind, sheet_id))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--no-build", action="store_true")
    ap.add_argument("--hang", type=int, default=90, help="seconds one sheet may take before it counts as a hang")
    ap.add_argument("--sim", default="iPhone 17")
    args = ap.parse_args()
    if not os.path.exists(MANIFEST):
        sys.exit("run make_expected.py first (no %s)" % MANIFEST)
    os.makedirs(os.path.join(RESULTS, "logs"), exist_ok=True)
    os.makedirs(OUT, exist_ok=True)

    if not args.no_build:
        print("building for testing ...")
        p = xcodebuild("build-for-testing", args.sim, os.path.join(RESULTS, "logs", "build.log"))
        if p.wait() != 0:
            sys.exit("build failed, see results/logs/build.log")

    env = {"TEST_RUNNER_XLSV_CORPUS_MANIFEST": MANIFEST, "TEST_RUNNER_XLSV_CORPUS_OUT": OUT}
    inprogress = os.path.join(OUT, "inprogress.txt")
    attempt = 0
    while True:
        attempt += 1
        log = os.path.join(RESULTS, "logs", "run%03d.log" % attempt)
        print("test run %d (log: %s)" % (attempt, log))
        p = xcodebuild("test-without-building", args.sim, log, env)
        seen_id, seen_at, hung = None, time.time(), None
        while p.poll() is None:
            time.sleep(2)
            try:
                cur = open(inprogress).read().strip()
            except OSError:
                cur = None
            if cur != seen_id:
                seen_id, seen_at = cur, time.time()
            elif cur and time.time() - seen_at > args.hang:
                hung = cur
                p.kill()
                p.wait()
                subprocess.run(["pkill", "-f", "XLSV.app/XLSV"], check=False)
                break
        done = len([f for f in os.listdir(OUT) if f.endswith(".json")])
        if hung:
            record_failure(hung, "hang>%ds" % args.hang)
        elif os.path.exists(inprogress):
            record_failure(open(inprogress).read().strip(), "crash")
        elif p.returncode == 0:
            print("finished: %d sheet results" % done)
            return
        else:
            sys.exit("test run failed without a sheet in progress -- see %s" % log)
        if os.path.exists(inprogress):
            os.remove(inprogress)
        print("  %d sheet results so far, relaunching" % done)


if __name__ == "__main__":
    main()
