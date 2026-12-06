"""VIMS: reproducible Git-tree metrics; no product execution or acceptance changes."""
import argparse
import collections
import datetime as dt
import hashlib
import json
import pathlib
import re
import subprocess
import tempfile
import os
import metrics_evidence as evidence

ROOT = pathlib.Path(__file__).resolve().parents[2]
BASELINE = "ff05f26016d56b379de7cc1f6c048ce4f78a8a9e"
LANG = {".dart":"Dart", ".cs":"C#", ".py":"Python", ".ps1":"PowerShell",
        ".psm1":"PowerShell", ".sql":"SQL", ".sh":"Shell", ".cpp":"C++",
        ".h":"C/C++", ".cc":"C++", ".c":"C", ".js":"JavaScript",
        ".ts":"TypeScript", ".kts":"Kotlin", ".kt":"Kotlin",
        ".cmake":"CMake", ".iss":"Inno Setup", ".html":"HTML", ".css":"CSS"}
MANIFEST = {"pubspec.yaml", "package.json", "Cargo.toml", "pyproject.toml"}
VERIFIED = {"AUTO-VERIFIED", "HUMAN-ACCEPTED"}


def git(*args, input=None):
    return subprocess.check_output(["git", *args], cwd=ROOT, input=input)


def tree(revision):
    rows = {}
    for raw in git("ls-tree", "-r", "-z", "--long", revision).split(b"\0"):
        if not raw:
            continue
        meta, path = raw.split(b"\t", 1)
        mode, typ, oid, size = meta.decode().split()
        if typ == "blob" and mode in {"100644", "100755"}:
            rows[path.decode("utf-8")] = (oid, int(size))
    return rows


def classify(path):
    p = pathlib.PurePosixPath(path)
    parts = [s.lower() for s in p.parts]
    name, ext = p.name.lower(), p.suffix.lower()
    # Archived copies are immutable historical evidence, not active source.
    if parts[:2] == ["docs", "archive"]:
        return None
    if name in {"progress.html", "progress-data.json", "vito-history.json"}:
        return None
    if any(s in {"vendor","node_modules","build",".dart_tool","obj","__pycache__",
                 "evidence","proof","fixtures","third_party"} for s in parts[:-1]):
        return None
    if name.startswith("generated_") or name.endswith((".g.dart", ".freezed.dart", ".designer.cs")):
        return None
    if name in MANIFEST or ext == ".csproj":
        return ("manifest", ext or name)
    if ext in {".md", ".rst"}:
        return ("documentation", ext)
    if ext not in LANG:
        return None
    if parts[0] in {"docs","decisions","spec","examples"}:
        return None
    if any(s in {"test","tests","integration_test"} or s.endswith(".tests") for s in parts[:-1]) or name.startswith("test_") or name.endswith("_test.dart"):
        return ("tests", LANG[ext])
    if parts[0] in {"tools","scripts",".github"}:
        return ("tools", LANG[ext])
    return ("product", LANG[ext])


def line_counts(raw, language):
    """Physical lines and approximate nonblank/non-comment-only lines.
    Deliberately not a language parser; inline comments count as code.
    """
    if b"\x00" in raw:
        raise ValueError("Binary data in selected text file")
    text = raw.decode("utf-8-sig")
    physical = blank = comments = code = 0
    block_end = None
    for line in text.splitlines():
        physical += 1
        s = line.strip()
        if not s:
            blank += 1
            continue
        while block_end and block_end in s:
            s = s.split(block_end, 1)[1].strip()
            block_end = None
        if block_end or not s:
            comments += 1
            continue
        blocks = {"HTML":("<!--","-->"), "PowerShell":("<#","#>")}
        if language in {"Dart","C#","C++","C","C/C++","JavaScript","TypeScript","Kotlin","SQL","CSS"}:
            blocks[language] = ("/*","*/")
        start, end = blocks.get(language, ("",""))
        if start and s.startswith(start):
            if end not in s[len(start):]:
                block_end = end
                comments += 1
                continue
            s = s[len(start):].split(end,1)[1].strip()
            if not s:
                comments += 1
                continue
        prefixes = ("#",) if language in {"Python","PowerShell","Shell","CMake"} else ("--",) if language=="SQL" else (";",) if language=="Inno Setup" else ("//",) if language in {"Dart","C#","C++","C","C/C++","JavaScript","TypeScript","Kotlin"} else ()
        if prefixes and s.startswith(prefixes):
            comments += 1
        else:
            code += 1
    return dict(physical_lines=physical, blank_lines=blank, comment_only_lines_estimate=comments,
                code_lines_estimate=code)


def blobs(rows):
    ids = sorted({oid for oid, _ in rows.values()})
    if not ids:
        return {}
    payload = git("cat-file", "--batch", input=("\n".join(ids)+"\n").encode())
    out, pos = {}, 0
    for oid in ids:
        end = payload.index(b"\n", pos)
        got, kind, size = payload[pos:end].decode().split()
        if got != oid or kind != "blob":
            raise ValueError("Git blob identity mismatch")
        size = int(size)
        pos = end + 1
        out[oid] = payload[pos:pos+size]
        pos += size
        if payload[pos:pos+1] != b"\n":
            raise ValueError("Git blob length mismatch")
        pos += 1
    return out


def fingerprint(rows):
    return hashlib.sha256(json.dumps(sorted((p, oid, size) for p,(oid,size) in rows.items() if classify(p)), separators=(",",":")).encode()).hexdigest()


def dependency_declarations(path, raw):
    """Declared direct dependencies, not a resolved/transitive package count."""
    text = raw.decode("utf-8-sig")
    rows = []
    if path.endswith("pubspec.yaml"):
        section = None
        for line in text.splitlines():
            top = re.match(r"^([a-z_]+):\s*(?:#.*)?$", line)
            if top:
                section = top.group(1)
                continue
            if line and not line[0].isspace() and not line.startswith("#"):
                section = None
            if section in {"dependencies","dev_dependencies"}:
                m = re.match(r"^  ([A-Za-z0-9_]+):(?:\s|$)",line)
                if m:
                    rows.append({"manifest":path,"name":m.group(1),"kind":section})
    elif path.endswith(".csproj"):
        import xml.etree.ElementTree as ET
        try:
            root = ET.fromstring(text)
        except ET.ParseError as e:
            raise ValueError("Invalid project manifest") from e
        for node in root.iter():
            if node.tag.split("}")[-1] == "PackageReference" and node.get("Include"):
                rows.append({"manifest":path,"name":node.get("Include"),"kind":"PackageReference"})
    else:
        raise ValueError("Manifest dependency parser not supported")
    return rows


def summarize(revision, rows):
    selected = {p:v for p,v in rows.items() if classify(p)}
    data = blobs(selected)
    categories, languages = collections.defaultdict(collections.Counter), collections.defaultdict(collections.Counter)
    large = []
    packages = []
    errors = []
    dependencies = []
    dependency_errors = []
    for p, (oid,size) in selected.items():
        category, language = classify(p)
        c = categories[category]
        c["files"] += 1
        c["bytes"] += size
        if category == "manifest":
            packages.append(p)
            try:
                dependencies.extend(dependency_declarations(p, data[oid]))
            except (UnicodeDecodeError, ValueError):
                dependency_errors.append(p)
            continue
        try:
            counts = line_counts(data[oid], language)
        except (UnicodeDecodeError, ValueError):
            errors.append(p)
            continue
        if category == "documentation":
            c["physical_lines"] += counts["physical_lines"]
            continue
        c.update(counts)
        languages[language].update({"files":1,"bytes":size,**counts})
        if category == "product" and counts["physical_lines"] >= 500:
            large.append({"path":p,"physical_lines":counts["physical_lines"]})
    for category in ("product","tests","tools","documentation","manifest"):
        c = categories[category]
        for k in ("files","bytes","physical_lines"):
            if category != "manifest" or k != "physical_lines":
                c.setdefault(k,0)
        if category in {"product","tests","tools"}:
            for k in ("blank_lines","comment_only_lines_estimate","code_lines_estimate"):
                c.setdefault(k,0)
    # Exact identical nonempty product blobs, not a semantic duplication score.
    product_blobs = collections.Counter(oid for path,(oid,size) in selected.items()
                                        if classify(path)[0]=="product" and size>0)
    duplicate_files = sum(n for n in product_blobs.values() if n>1)
    return {"revision":revision,"fingerprint":fingerprint(rows),"tracked_regular_files":sum(p not in {"tools/progress/progress-data.json","Progress.html"} for p in rows),
            "tracked_bytes":sum(size for p,(_,size) in rows.items() if p not in {"tools/progress/progress-data.json","Progress.html"}),
            "categories":{k:dict(v) for k,v in categories.items()},
            "languages":{k:dict(v) for k,v in sorted(languages.items())},
            "package_manifests":sorted(packages),"dependency_declarations":dependencies,
            "dependency_manifest_errors":dependency_errors,"large_product_files_count":len(large),
            "largest_product_files":sorted(large,key=lambda x:(-x["physical_lines"],x["path"]))[:20],
            "unreadable_text_paths":errors,
            "quality":{"coverage":None,"complexity":None,"duplication":None,
                       "analyzer_errors":None,"analyzer_warnings":None,"technical_debt":None,
                       "large_functions":None,"external_dependencies":None,
                       "exact_duplicate_product_files":duplicate_files,
                       "exact_duplicate_product_groups":sum(n>1 for n in product_blobs.values())}}


def changes(base, head, before, after):
    keys = set(before) | set(after)
    counts = collections.defaultdict(collections.Counter)
    for p in sorted(keys):
        classification = classify(p)
        if classification is None:
            continue
        c = counts[classification[0]]
        if p not in before:
            c["added_files"] += 1
        elif p not in after:
            c["deleted_files"] += 1
        elif before[p][0] != after[p][0]:
            c["modified_files"] += 1
    for row in git("diff","--numstat","--no-renames","-z",base,head).split(b"\0"):
        if not row:
            continue
        added, deleted, rawpath = row.split(b"\t",2)
        p = rawpath.decode("utf-8")
        kind = classify(p)
        if kind is None:
            continue
        c = counts[kind[0]]
        if added == b"-" or deleted == b"-":
            c["binary_changes"] += 1
        else:
            c["added_lines"] += int(added)
            c["deleted_lines"] += int(deleted)
    for category in ("product","tests","tools","documentation","manifest"):
        for key in ("added_files","deleted_files","modified_files","added_lines","deleted_lines","binary_changes"):
            counts[category].setdefault(key,0)
    return {k:dict(v) for k,v in counts.items()}


def progress(data):
    local = [s for s in data["stages"] if s["scope"] == "Local"]
    accepted = sorted(s["id"] for s in local if s["status"] in VERIFIED)
    delivered = sorted(s["id"] for s in local if s["status"] in VERIFIED or
                       (s["status"]=="TESTING" and (s.get("implementation_delivery",{}).get("status")=="IMPLEMENTATION_DELIVERED" or s.get("internal_acceptance",{}).get("status")=="INTERNAL_PASS")))
    owner = data.get("owner_view",{})
    m = owner.get("metrics",{})
    t = data.get("tests",{})
    return {"local_total":len(local),"accepted":accepted,"delivered":delivered,
            "wave_id":owner.get("wave_id"),
            "test_evidence":{"scope":"published standalone baseline; not a lifetime attempt count",
                "unique_passed":t.get("passed"),"unresolved_failed":t.get("failed"),
                "authorized_skipped":t.get("skipped"),"unique_total":t.get("total"),
                "source":t.get("run_id"),"wave_written":m.get("written_cases"),
                "wave_known_written":m.get("known_written_cases"),
                "wave_inventory_complete":m.get("inventory_complete"),
                "wave_executed":m.get("executed_cases"),
                "execution_attempts":None,"saved_seconds":None}}


def read_vito_archive(ref):
    revision = git("rev-parse", "--verify", ref+"^{commit}").decode().strip()
    history = json.loads(git("show", revision+":tools/verification/vito-history.json"))
    records = []
    for path in sorted(tree(revision)):
        if evidence.RUN_PATH.fullmatch(path):
            records.append((path,json.loads(git("show",revision+":"+path))))
    return evidence.execution_metrics(history,revision,records)


def update(data, head, before, after, archive=None):
    old = data.get("vims",{})
    b = old.get("baseline",{})
    if b.get("revision") != BASELINE or b.get("fingerprint") != fingerprint(before) or old.get("schema") != 1:
        b = summarize(BASELINE,before)
    p = progress(data)
    cur = old.get("current",{})
    current_fp = fingerprint(after)
    # Include repository inventory in the trigger, but exclude the metrics JSON itself.
    # Dashboard-only publications must not create an infinite commit loop.
    repo_content = hashlib.sha256(json.dumps(sorted((k,v) for k,v in after.items() if k not in {"tools/progress/progress-data.json","Progress.html"})).encode()).hexdigest()
    if cur.get("fingerprint") != current_fp or cur.get("repo_content") != repo_content:
        cur = summarize(head,after)
        cur["repo_content"] = repo_content
        # Raw Git inventory includes published snapshot files; these are excluded from the fingerprint.
        cur["measured_at"] = dt.datetime.now(dt.timezone.utc).isoformat()
        cur["delta"] = changes(BASELINE,head,before,after)
    checkpoint = {"revision":cur["revision"],"fingerprint":cur["fingerprint"],
                  "progress":{k:p[k] for k in ("wave_id","accepted","delivered")},
                  "categories":cur["categories"],"measured_at":cur["measured_at"]}
    history = list(old.get("checkpoints",[])) if old.get("schema")==1 else []
    if not history or history[-1]["progress"] != checkpoint["progress"]:
        history.append(checkpoint)
    owner = data.get("owner_view",{})
    task = evidence.task_metrics(owner)
    account = dict(schema=1,tasks=task,quality_diagnostic=evidence.quality_evidence(owner),
                   execution=archive,archive_status="verified" if archive is not None else "unavailable")
    # Keep the last observed snapshot for each wave, without claiming that a
    # historical stage or individual worker caused a Git delta.
    waves = dict(old.get("wave_snapshots",{}))
    wave = p.get("wave_id")
    if wave:
        waves[wave] = dict(wave_id=wave,report_commit=owner.get("report_commit"),
                           measured_revision=cur["revision"],measured_at=cur["measured_at"],
                           accepted_count=len(p["accepted"]),delivered_count=len(p["delivered"]),
                           stage_ids=owner.get("stage_ids",[]),
                           product=cur["categories"]["product"],tests=cur["categories"]["tests"],
                           task_accounting=task,
                           execution=(archive or {}).get("waves",{}).get(wave))
    second=data.get("secondary_view")
    if second:
        w=second["wave_id"]
        waves[w]=dict(wave_id=w,report_commit=second.get("report_commit"),measured_revision=cur["revision"],measured_at=cur["measured_at"],accepted_count=len(p["accepted"]),delivered_count=len(p["delivered"]),stage_ids=second["stage_ids"],product=cur["categories"]["product"],tests=cur["categories"]["tests"],task_accounting=evidence.task_metrics(second),execution=(archive or {}).get("waves",{}).get(w))
        account["secondary_team_tasks"]=evidence.task_metrics(second)
    data["vims"] = {"schema":1,"baseline":b,"current":cur,"progress":p,"checkpoints":history,
                    "evidence_accounting":account,"wave_snapshots":waves}
    return data


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data",type=pathlib.Path,default=ROOT/"tools/progress/progress-data.json")
    ap.add_argument("--output",type=pathlib.Path)
    ap.add_argument("--archive-ref",help="Fetched immutable or remote VITO archive reference")
    ap.add_argument("--candidate-ref",help="Fetched candidate branch for source-only measurement")
    args = ap.parse_args()
    head = git("rev-parse","HEAD").decode().strip()
    data = json.loads(args.data.read_text(encoding="utf-8"))
    old = data.get("vims")
    archive = read_vito_archive(args.archive_ref) if args.archive_ref else None
    update(data,head,tree(BASELINE),tree(head),archive)
    if args.candidate_ref:
        candidate = git('rev-parse', args.candidate_ref).decode().strip()
        previous = (old or {}).get('candidate')
        if previous and previous.get('revision') == candidate:
            data['vims']['candidate'] = previous
        else:
            measurement = summarize(candidate, tree(candidate))
            measurement['measured_at'] = dt.datetime.now(dt.timezone.utc).isoformat()
            data['vims']['candidate'] = measurement
    print(json.dumps({"baseline":data["vims"]["baseline"]["categories"],
                      "current":data["vims"]["current"]["categories"],
                      "revision":data["vims"]["current"]["revision"]},ensure_ascii=False))
    out = args.output or args.data
    if out == args.data and old == data["vims"]:
        return
    out.parent.mkdir(parents=True,exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w",encoding="utf-8",dir=out.parent,delete=False) as f:
        json.dump(data,f,ensure_ascii=False,indent=2)
        f.write("\n")
        name=f.name
    os.replace(name,out)


if __name__ == "__main__":
    main()
