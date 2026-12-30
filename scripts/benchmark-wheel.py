#!/usr/bin/env python3
"""Exact production chart geometry/endpoint A/B and synthetic native renders."""
import argparse,hashlib,json,os,re,statistics,subprocess,sys,tempfile
from pathlib import Path

ROOT=Path(__file__).resolve().parent.parent
BASE="a4189355619a8300f0612a52d2897a7caab5b5b9"
WHEEL="Sources/AstraApp/ChartWheel.swift"
GEOMETRY="Sources/AstraApp/ChartWheelGeometry.swift"
PAIRS=5


def prior(path):
    return subprocess.check_output(["git","show",f"{BASE}:{path}"],cwd=ROOT)


def compile_both(folder):
    common=sorted((ROOT/"Sources/AstraCore").glob("*.swift"))+sorted((ROOT/"Sources/AstraApp").glob("*.swift"))
    common=[x for x in common if x not in (ROOT/WHEEL,ROOT/GEOMETRY)]
    for path in common:
        if path.read_bytes()!=prior(str(path.relative_to(ROOT))):
            raise RuntimeError(f"Unrelated source changed: {path.name}")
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
    return result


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
        folder=Path(tmp); binaries=compile_both(folder)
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
