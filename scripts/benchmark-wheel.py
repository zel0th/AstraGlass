#!/usr/bin/env python3
"""Exact production chart geometry/endpoint A/B and synthetic native renders."""
import argparse,hashlib,json,os,re,statistics,subprocess,sys,tempfile
from pathlib import Path

ROOT=Path(__file__).resolve().parent.parent
BASE="a4189355619a8300f0612a52d2897a7caab5b5b9"
WHEEL="Sources/AstraApp/ChartWheel.swift"
GEOMETRY="Sources/AstraApp/ChartWheelGeometry.swift"
PAIRS=5
EDITOR="Sources/AstraApp/ChartEditor.swift"
EDITOR_RELEASE_BASE="6b3a5db17c4759c3dc9d9fcf260d5d973a5a7772"
EDITOR_BASE_BLOB="f0f88de6fd30a555b56a1452dc191daef7ac0510"
EDITOR_UX_BLOB="c0a5f3cef7d26d9d5924c6de4a087727174560d1"


def prior(path):
    return subprocess.check_output(["git","show",f"{BASE}:{path}"],cwd=ROOT)


def git_blob(data):
    return hashlib.sha1(b"blob "+str(len(data)).encode("ascii")+b"\0"+data).hexdigest()


def isolated_common_sources(folder):
    """Allow only the reviewed editor drift; benchmark both wheels with the old editor."""
    paths=sorted((ROOT/"Sources/AstraCore").glob("*.swift"))+sorted((ROOT/"Sources/AstraApp").glob("*.swift"))
    current={x.relative_to(ROOT).as_posix() for x in paths}
    baseline={p for p in subprocess.check_output(["git","ls-tree","-r","--name-only",BASE,"--",
        "Sources/AstraCore","Sources/AstraApp"],cwd=ROOT,text=True).splitlines()
        if Path(p).suffix==".swift" and Path(p).parent.as_posix() in ("Sources/AstraCore","Sources/AstraApp")}
    if current!=baseline:
        raise RuntimeError(f"Source membership changed: added={sorted(current-baseline)} missing={sorted(baseline-current)}")
    if EDITOR not in current: raise RuntimeError("Missing pinned ChartEditor")
    common=[]
    common_blobs={}
    for path in paths:
        relative=path.relative_to(ROOT).as_posix()
        if relative in (WHEEL,GEOMETRY): continue
        before=prior(relative)
        actual=path.read_bytes()
        if relative==EDITOR:
            released=subprocess.check_output(["git","show",f"{EDITOR_RELEASE_BASE}:{relative}"],cwd=ROOT)
            if before!=released or git_blob(before)!=EDITOR_BASE_BLOB or git_blob(actual)!=EDITOR_UX_BLOB:
                raise RuntimeError("ChartEditor is not the exact reviewed baseline/release and UX source pair")
            # Deliberately keep both auxiliary benchmark binaries isolated from
            # this unrelated UI change. The production workspace test in the
            # native regression step runs the actual new ChartEditor.
            frozen=folder/"common"/"ChartEditor.swift"
            frozen.parent.mkdir()
            frozen.write_bytes(before)
            common.append(frozen)
        else:
            if actual!=before:
                raise RuntimeError(f"Unrelated source changed: {relative}")
            common.append(path)
        common_blobs[relative]=git_blob(before)
    wheel_inputs={}
    for relative in (WHEEL,GEOMETRY,"Tests/WheelPerformance.swift","Tests/WheelPerformanceExtension.swift.txt"):
        expected=subprocess.check_output(["git","show",f"{EDITOR_RELEASE_BASE}:{relative}"],cwd=ROOT)
        actual=(ROOT/relative).read_bytes()
        if actual!=expected:
            raise RuntimeError(f"Released exact wheel benchmark input changed: {relative}")
        wheel_inputs[relative]=git_blob(actual)
    audit={"common_source_git_blobs":common_blobs,"released_wheel_and_test_inputs_git_blobs":wheel_inputs,
        "editor_path":EDITOR,"editor_release_base":EDITOR_RELEASE_BASE,
        "editor_baseline_git_blob":EDITOR_BASE_BLOB,
        "editor_reviewed_product_git_blob":EDITOR_UX_BLOB,
        "editor_compiled_in_both_benchmark_binaries_git_blob":common_blobs[EDITOR],
        "editor_product_source_used_in_benchmark":False}
    print("PASS isolated common source inventory and exact editor gate: "+json.dumps(audit,sort_keys=True))
    return common,audit


def compile_both(folder):
    common,audit=isolated_common_sources(folder)
    extension=(ROOT/"Tests/WheelPerformanceExtension.swift.txt").read_bytes()
    result={}
    for label in ("before","after"):
        root=folder/label; root.mkdir()
        wheel=root/"ChartWheel.swift"; geometry=root/"ChartWheelGeometry.swift"
        wheel.write_bytes((prior(WHEEL) if label=="before" else (ROOT/WHEEL).read_bytes())+extension)
        geometry.write_bytes(prior(GEOMETRY) if label=="before" else (ROOT/GEOMETRY).read_bytes())
        binary=root/"wheel-performance"
        subprocess.run(["xcrun","swiftc","-O","-swift-version","6","-parse-as-library","-D","ASTRAGLASS_WORKSPACE_TESTS",
            "-target","arm64-apple-macos27.0","-module-cache-path",str(folder/"modules"),*map(str,common),str(wheel),str(geometry),
            str(ROOT/"Tests/WheelPerformance.swift"),"-o",str(binary),"-framework","SwiftUI","-framework","AppKit"],check=True,timeout=600)
        result[label]=binary
    return result,audit


def stat_value(stderr,label):
    m=re.search(r"^\s*(\d+)\s+"+re.escape(label)+r"\s*$",stderr,re.M)
    return int(m.group(1)) if m else None


def run(folder,binary,mode,tag):
    path=folder/(tag+".json")
    p=subprocess.run(["/usr/bin/time","-l",str(binary),mode,str(path),str(ROOT)],capture_output=True,text=True,check=True,timeout=120,env={**os.environ,"LC_ALL":"C"})
    result=json.loads(p.stdout)
    data=path.read_bytes(); path.unlink()
    result.update({"geometry_sha256":hashlib.sha256(data).hexdigest(),
        "max_rss_bytes_time_l":stat_value(p.stderr,"maximum resident set size"),
        "peak_footprint_bytes_time_l":stat_value(p.stderr,"peak memory footprint")})
    return result,data


def main():
    ap=argparse.ArgumentParser(description=__doc__);ap.add_argument("--output",type=Path,required=True)
    args=ap.parse_args()
    if sys.platform!="darwin" or args.output.exists(): ap.error("Native macOS and new output required")
    args.output.mkdir(parents=True)
    report={"baseline":BASE,"candidate":subprocess.check_output(["git","rev-parse","HEAD"],cwd=ROOT,text=True).strip(),
        "os":subprocess.check_output(["sw_vers"],text=True).strip(),"swift":subprocess.check_output(["xcrun","swift","--version"],text=True).strip(),
        "arch":subprocess.check_output(["uname","-m"],text=True).strip(),"pairs":PAIRS,"scenarios":{}}
    with tempfile.TemporaryDirectory(prefix="astraglass-wheel-perf-") as tmp:
        folder=Path(tmp); binaries,audit=compile_both(folder)
        report["source_isolation"]=audit
        for mode in ("lookup","frame"):
            scenario={"trials":[]}
            a,reference=run(folder,binaries["before"],mode,mode+"-warmup-before")
            b,data=run(folder,binaries["after"],mode,mode+"-warmup-after")
            if reference!=data or a["checksum"]!=b["checksum"]: raise RuntimeError("Warmup geometry/endpoint mismatch "+mode)
            for i in range(PAIRS):
                order=("before","after") if i%2==0 else ("after","before")
                pair={"order":list(order)}
                for label in order:
                    metrics,data=run(folder,binaries[label],mode,f"{mode}-{i}-{label}")
                    if data!=reference: raise RuntimeError("Exact geometry/endpoint result mismatch "+mode)
                    pair[label]=metrics
                for key in ("geometry_sha256","frames","endpoint_visits","checksum"):
                    if pair["before"][key]!=pair["after"][key]: raise RuntimeError(f"Parity failure {mode} {key}")
                scenario["trials"].append(pair)
            for key in ("wall_s","cpu_s","max_rss_bytes_time_l","peak_footprint_bytes_time_l"):
                scenario[key]={}
                for label in ("before","after"):
                    values=[x[label][key] for x in scenario["trials"]]
                    scenario[key][label]=({"median":statistics.median(values),"min":min(values),"max":max(values)}
                                          if all(value is not None for value in values) else None)
            report["scenarios"][mode]=scenario
        # Separate processes: real SwiftUI chart PNGs do not pollute timed peaks.
        for label in ("before","after"):
            captures=args.output/("chart-render-"+label);captures.mkdir()
            subprocess.run([str(binaries[label]),"render",str(captures.resolve()),str(ROOT)],check=True,timeout=90,env={**os.environ,"LC_ALL":"C"})
            if len(list(captures.glob("*.png")))!=3: raise RuntimeError("Missing native chart render")
    (args.output/"wheel-performance.json").write_text(json.dumps(report,indent=2)+"\n")
    print("PASS: byte-identical real marker maps and aspect endpoint results")
    for mode,data in report["scenarios"].items():print(mode,json.dumps({k:v for k,v in data.items() if k!="trials"},indent=2))


if __name__=="__main__":
    main()
