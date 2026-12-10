"""Bounded Windows test subprocesses; preserve raw evidence and fail closed."""
import argparse
import json
import os
import pathlib
import subprocess
import sys
import time

import vito


def save(path, value):
    path = pathlib.Path(path)
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(value, indent=2) + "\n", encoding="utf-8")
    tmp.replace(path)


def run(command, log, seconds):
    """Return exit code and elapsed seconds; terminate the owned process tree."""
    start = time.monotonic()
    log = pathlib.Path(log)
    log.parent.mkdir(parents=True, exist_ok=True)
    with log.open("wb") as stream:
        # Flutter on Windows is a batch file; use the command interpreter only
        # for that trusted executable and validated file arguments.
        if pathlib.Path(command[0]).suffix.lower() in (".bat", ".cmd"):
            # Pass the exact cmd.exe command line. Python's list-to-command-line
            # conversion escapes quotes using CRT rules, which cmd.exe does not use.
            if any(c in arg for arg in command for c in '"%&|<>^!\r\n'):
                raise ValueError("Unsupported batch argument")
            shell = os.environ.get("COMSPEC", "cmd.exe")
            command = (subprocess.list2cmdline([shell]) + ' /d /s /v:off /c ""'
                       + command[0] + '" ' + subprocess.list2cmdline(command[1:]) + '"')
        proc = subprocess.Popen(command, stdout=stream, stderr=subprocess.STDOUT)
        try:
            code = proc.wait(timeout=seconds)
        except subprocess.TimeoutExpired:
            subprocess.run(["taskkill", "/PID", str(proc.pid), "/T", "/F"],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                           timeout=30, check=False)
            # Never start the next file if the owned root did not stop.
            proc.wait(timeout=30)
            code = 124
    return code, round(time.monotonic() - start, 3)


def relay(log):
    for line in pathlib.Path(log).read_text(encoding="utf-8-sig", errors="replace").splitlines():
        print(line, flush=True)


def remap(value, offset):
    if isinstance(value, dict):
        return {k: (v + offset if k in {"id", "suiteID", "testID", "groupID",
                                       "parentID"} and type(v) is int
                    else [x + offset for x in v] if k == "groupIDs" and isinstance(v, list)
                    else remap(v, offset)) for k, v in value.items()}
    if isinstance(value, list):
        return [remap(x, offset) for x in value]
    return value


def native(manifest, flutter, root, seconds):
    p = vito.load(manifest)
    files = p["files"]
    if not files or len(files) != len(set(files)) or not set(files) <= set(vito.inventory()):
        raise ValueError("Invalid native file inventory")
    if p["commit"] != vito.git("rev-parse", "HEAD"):
        raise ValueError("Wrong revision")
    root = pathlib.Path(root)
    root.mkdir(parents=True, exist_ok=True)
    report = root / "file-results.json"
    rows = [dict(path=f, status="NOT_RUN", exitCode=None, seconds=None) for f in files]
    save(report, rows)
    all_ok = True
    for i, row in enumerate(rows):
        path = row["path"]
        log = root / ("file-%04d.log" % i)
        row.update(status="RUNNING", log=log.name)
        save(report, rows)
        print("[FILE START] " + path, flush=True)
        code, elapsed = run([flutter, "test", "--no-pub", "--reporter=json",
                             "--concurrency=1", "--timeout=120s", path], log, seconds)
        valid = False
        if code == 0:
            try:
                vito.parse_log(log, [path])
                valid = True
            except (ValueError, KeyError, TypeError, OSError) as exc:
                print("[FILE EVIDENCE INVALID] " + str(exc), flush=True)
        row.update(exitCode=code, seconds=elapsed,
                   status="TIMEOUT" if code == 124 else "PASS" if valid else "FAIL")
        save(report, rows)
        # Merge independent reporter streams without colliding suite/test IDs.
        # The original logs remain the source evidence; only the combined
        # terminal event is synthesized, and only from verified child results.
        for line in log.read_text(encoding="utf-8-sig", errors="replace").splitlines():
            try:
                event = json.loads(line)
            except ValueError:
                print(line, flush=True)
                continue
            if not isinstance(event, dict) or event.get("type") == "done":
                continue
            print(json.dumps(remap(event, (i + 1) * 1000000)), flush=True)
        print("[FILE %s] %s (%ss)" % (row["status"], path, elapsed), flush=True)
        all_ok = all_ok and valid
    print(json.dumps({"type": "done", "success": all_ok, "time": 0}), flush=True)
    return 0 if all_ok else 1


def main():
    # Windows redirected Python output otherwise defaults to a legacy code page.
    sys.stdout.reconfigure(encoding="utf-8", errors="backslashreplace")
    sys.stderr.reconfigure(encoding="utf-8", errors="backslashreplace")
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="mode", required=True)
    n = sub.add_parser("native")
    n.add_argument("--manifest", required=True)
    n.add_argument("--flutter", required=True)
    n.add_argument("--root", required=True)
    n.add_argument("--seconds", type=int, default=600)
    c = sub.add_parser("command")
    c.add_argument("--log", required=True)
    c.add_argument("--seconds", type=int, required=True)
    c.add_argument("argv", nargs=argparse.REMAINDER)
    a = ap.parse_args()
    if not 1 <= a.seconds <= 1800:
        raise ValueError("Invalid command timeout")
    if a.mode == "native":
        return native(a.manifest, a.flutter, a.root, a.seconds)
    argv = a.argv[1:] if a.argv and a.argv[0] == "--" else a.argv
    if not argv:
        raise ValueError("Missing command")
    code, _ = run(argv, a.log, a.seconds)
    relay(a.log)
    if code == 124:
        print("[TIMEOUT] Process tree stopped", flush=True)
    return code


if __name__ == "__main__":
    sys.exit(main())
