#!/usr/bin/env python3
"""Apple simulator previews. Only the encrypted packet can leave this ephemeral work directory."""
import hashlib
import io
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import time
import uuid
import zipfile

import native_check as gate
from native_check import require, run

QA = Path(__file__).resolve().parent
BUNDLE = "ru.vdvoem.app"
PLAN = {
    "phone": (
        ("today-root", "lagoon", "dark"),
        ("games", "lagoon", "dark"),
        ("game-ttt", "lagoon", "light"),
        ("game-checkers", "lagoon", "dark"),
        ("mood-empty", "lagoon", "light"),
        ("mood-filled", "lagoon", "dark"),
        ("more-root", "lagoon", "light"),
        ("more-root", "lagoon", "dark"),
    ),
    "pad": (
        ("today-root", "lagoon", "light"),
        ("games", "lagoon", "dark"),
        ("game-battleship", "lagoon", "dark"),
        ("game-checkers", "lagoon", "dark"),
        ("mood-empty", "lagoon", "light"),
        ("mood-filled", "lagoon", "dark"),
        ("more-root", "lagoon", "light"),
    ),
}
MARKER = r'''        .task(id: ready) { @MainActor in
            guard ready, let ticket = Demo.value("-previewTicket"),
                  UUID(uuidString: ticket) != nil,
                  let route = Demo.screen,
                  let scheme = Demo.value("-scheme"),
                  let theme = Demo.value("-theme"),
                  let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            else { return }
            let mark = cache.appendingPathComponent(ticket + ".ready")
            do { try await Task.sleep(nanoseconds: 1_600_000_000) } catch { return }
            for i in 1...300 {
                guard !Task.isCancelled,
                      store.p.myName == "Тест А", store.p.partnerName == "Тест Б",
                      store.p.themeID == theme, store.p.theme.rawValue == scheme,
                      Demo.value("-layout") == "nearby"
                else { return }
                if UIApplication.shared.applicationState == .active {
                    let token = [ticket, route, theme, scheme, String(i)].joined(separator: "|")
                    do { try Data(token.utf8).write(to: mark, options: .atomic) } catch { return }
                }
                do { try await Task.sleep(nanoseconds: 200_000_000) } catch { return }
            }
        }'''

def instrument(folder):
    # Only the disposable simulator copy gets a foreground readiness signal.
    gate.isolate_demo(folder, QA / "VdvoemAuditUITests.swift")
    demo=folder/"Sources/Demo.swift"
    text=demo.read_text()
    key="        .environmentObject(dial)"
    require(text.count(key)==1, "cannot locate disposable demo root")
    demo.write_text("import UIKit\n"+text.replace(key,key+"\n"+MARKER),encoding="utf-8")

def wait_marker(path, token, last=0, timeout=48):
    until=time.monotonic()+timeout
    while time.monotonic()<until:
        if path.is_file() and not path.is_symlink():
            raw=path.read_text(encoding="utf-8")
            head,_,count=raw.rpartition("|")
            require(head==token and count.isdecimal(), "unexpected foreground proof")
            if int(count)>last: return int(count)
        time.sleep(0.12)
    raise RuntimeError("no confirmed foreground fixture")

def preview_command(stage,*args,**kwargs):
    try:
        return run(*args,**kwargs)
    except subprocess.TimeoutExpired as err:
        # Attach only a fixed stage label; do not log simulator paths or output.
        raise subprocess.TimeoutExpired(stage,err.timeout) from None

def resolve_container(device):
    data=Path(preview_command("container","xcrun","simctl","get_app_container",device,BUNDLE,"data",output=True,timeout=45).strip())
    require(data.is_absolute() and data.is_dir() and device.lower() in str(data).lower(),"unexpected isolated container")
    return data

def shot(device, plan, target, container):
    route,theme,scheme=plan
    ticket=str(uuid.uuid4())
    args=["-demo",route,"-scheme",scheme,"-theme",theme,"-layout","nearby",
          "-AppleLanguages","(ru)","-AppleLocale","ru_RU","-previewTicket",ticket]
    preview_command("launch","xcrun","simctl","launch","--terminate-running-process",device,BUNDLE,*args,output=True,timeout=60)
    # The next launch replaces this process. End-of-family shutdown performs
    # cleanup; a separate per-frame termination is not part of frame proof.
    # Capture uses exactly one install per disposable simulator. Resolve once
    # while it is idle, not repeatedly while SwiftUI is laying out a fixture.
    if container[0] is None: container[0]=resolve_container(device)
    data=container[0]
    require(data.is_dir() and device.lower() in str(data).lower(),"unexpected isolated container")
    ready=data/"Library/Caches"/(ticket+".ready")
    token="|".join((ticket,route,theme,scheme))
    index=wait_marker(ready,token)
    preview_command("screenshot","xcrun","simctl","io",device,"screenshot","--type=png",target,output=True,timeout=12)
    wait_marker(ready,token,index,timeout=12)


def confirmed_shot(device, plan, root, container):
    # Retry a cold simulator once, with a different process and ticket.
    # A bad token, invalid image, duplicate or wrong theme is never suppressed.
    for attempt in (1,2):
        target=root/(str(uuid.uuid4())+".png")
        try:
            shot(device,plan,target,container)
            return target
        except (RuntimeError, subprocess.TimeoutExpired) as err:
            transient = isinstance(err, subprocess.TimeoutExpired) or str(err) == "no confirmed foreground fixture"
            if attempt != 1 or not transient: raise
            print("Simulator preview timed out", preview_failure(err), "retrying once")
            preview_command("retry-boot","xcrun","simctl","bootstatus",device,"-b",timeout=120)
    raise RuntimeError("no confirmed foreground fixture")

def preview_failure(err):
    if isinstance(err,subprocess.TimeoutExpired):
        allowed={"launch","container","screenshot","release","terminate","retry-boot"}
        return "timeout-"+(err.cmd if isinstance(err.cmd,str) and err.cmd in allowed else "other")
    if isinstance(err,RuntimeError) and str(err)=="no confirmed foreground fixture":
        return "foreground-marker"
    return type(err).__name__


def png(path,inspector):
    require(path.is_file() and not path.is_symlink() and 2048<path.stat().st_size<=12*1024*1024,
            "invalid PNG length")
    data=path.read_bytes()
    require(data.startswith(b"\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR") and data.endswith(b"IEND\xaeB\x60\x82"),
            "invalid screenshot format")
    stats=json.loads(run(inspector,path,output=True,timeout=20))
    require((stats["width"],stats["height"])==struct.unpack(">II",data[16:24]),"PNG dimensions mismatch")
    require(stats["width"]>=640 and stats["height"]>=900 and stats["variance"]>=45,"blank preview")
    return data,stats

STATUS_PLAN=("status","lagoon","dark")
STATUS_SIZE={"phone":(750,1334),"pad":(1668,2420)}

def package(frames,revision,diagnostics=()):
    require(1<=len(frames)<=sum(map(len, PLAN.values())),"missing previews")
    out=io.BytesIO()
    seen=set()
    pairs=set()
    rows=[]
    with zipfile.ZipFile(out,"w",compression=zipfile.ZIP_STORED) as z:
        for family,number,data,stats in frames:
            require(family in PLAN and 1<=number<=len(PLAN[family]),"unexpected frame")
            require((family,number) not in pairs, "duplicate slot")
            pairs.add((family,number))
            route,theme,scheme=PLAN[family][number-1]
            digest=hashlib.sha256(data).hexdigest()
            require(digest not in seen, "duplicate screenshot")
            seen.add(digest)
            name=f"{family}-{number:02d}.png"
            rows.append(dict(file=name, family=family, route=route, theme=theme, scheme=scheme,
                             width=stats["width"], height=stats["height"], sha256=digest))
            z.writestr(name,data)
        z.writestr("manifest.json",json.dumps(dict(version=1,source=revision,synthetic=True,frames=rows),sort_keys=True))
        status_rows=[]
        families=set()
        core_bytes=sum(len(row[2]) for row in frames)
        for family,data,stats in diagnostics:
            require(family in STATUS_SIZE and family not in families,"unexpected diagnostic family")
            require((stats["width"],stats["height"])==STATUS_SIZE[family],"mismatched diagnostic device")
            families.add(family)
            # Old owner-side decrypt tools support packets below 30 MiB.
            if core_bytes+len(data)>26*1024*1024: continue
            core_bytes+=len(data)
            name=f"diagnostics/{family}-status.png"
            status_rows.append(dict(family=family,file=name,width=stats["width"],
                                    height=stats["height"],bytes=len(data),sha256=hashlib.sha256(data).hexdigest()))
            z.writestr(name,data)
        if status_rows:
            z.writestr("diagnostics/manifest.json",json.dumps(dict(version=1,kind="status-diagnostic",
                      source=revision,source_sha256=os.environ.get("VERIFIED_DEVICE_SOURCE"),
                      synthetic=True,route="status",theme="lagoon",scheme="dark",content_size="large",
                      frames=status_rows),sort_keys=True))
    return out.getvalue()

def pack(frames,output,diagnostics=()):
    commit=os.environ.get("GITHUB_SHA","local")
    require(commit=="local" or (len(commit)==40 and all(c in "0123456789abcdef" for c in commit)), "revision format")
    payload=package(frames,commit,diagnostics)
    subprocess.run(["node",QA/"seal.cjs",output],env=gate.ENV,input=payload,stdout=subprocess.DEVNULL,
                   check=True,timeout=60)
    print("Encrypted simulator previews:",len(frames))

def capture(app,root,inspector,output):
    frames=[]
    diagnostics=[]
    errors=0
    inventory=list(gate.devices())
    require({v[0] for v in inventory}=={"phone","pad"},"missing family")
    try:
        for family,runtime,options in inventory:
            # Use the same device preference as the UI audit for visual diagnosis.
            udid=gate.create_device(family,runtime,options)
            try:
                run("xcrun","simctl","boot",udid)
                run("xcrun","simctl","bootstatus",udid,"-b",timeout=420)
                run("xcrun","simctl","ui",udid,"content_size","large")
                run("xcrun","simctl","install",udid,app)
                container=[None]
                try:
                    container[0]=resolve_container(udid)
                except (subprocess.TimeoutExpired,subprocess.CalledProcessError):
                    # Some runtimes do not expose the container until first launch;
                    # keep the strict post-launch proof and bounded retry in that case.
                    print("Preview container will be checked on first launch",family)
                for n,plan in enumerate(PLAN[family],1):
                    try:
                        target=confirmed_shot(udid,plan,root,container)
                        data,stats=png(target,inspector)
                        require(not any(data==x[2] for x in frames),"repeat")
                        frames.append((family,n,data,stats))
                        print("Verified",family,n,stats["width"],stats["height"])
                    except (RuntimeError, ValueError, OSError, subprocess.SubprocessError) as err:
                        errors+=1
                        detail=preview_failure(err)
                        print("Preview failed",family,n,detail)
                try:
                    target=confirmed_shot(udid,STATUS_PLAN,root,container)
                    data,stats=png(target,inspector)
                    if (stats["width"],stats["height"])==STATUS_SIZE[family]:
                        diagnostics.append((family,data,stats))
                        print("Diagnostic frame verified",family,"status")
                    else:
                        print("Diagnostic frame omitted",family,"different-device-size")
                except (RuntimeError, ValueError, OSError, subprocess.SubprocessError) as err:
                    print("Diagnostic frame unavailable",family,preview_failure(err))
            finally:
                subprocess.run(["xcrun","simctl","shutdown",udid],env=gate.ENV,check=False,timeout=90)
                run("xcrun","simctl","delete",udid)
    finally:
        if frames: pack(frames,output,diagnostics)
    require(not errors and len(frames)==sum(map(len, PLAN.values())),"incomplete simulator preview set")

def main():
    require(sys.platform=="darwin","requires macOS and Xcode")
    require(len(sys.argv)==3,"supply project and new packet destination")
    require(shutil.which("node"), "node unavailable")
    source=Path(sys.argv[1]).resolve()
    output=Path(sys.argv[2]).resolve()
    require(output.name=="preview.sealed.json" and not output.exists() and output.parent.is_dir(),
            "choose a new destination")
    if os.environ.get("CI"):
        require(output.parent==Path(os.environ["RUNNER_TEMP"]).resolve(),"unexpected export location")
    with tempfile.TemporaryDirectory(prefix="vd-qa-preview-") as work:
        root=Path(work)
        sdk=run("xcrun","--sdk","iphoneos","--show-sdk-version",output=True).strip()
        require(int(sdk.split(".")[0])>=26,"iOS SDK 26 or higher is required")
        verified=os.environ.get("VERIFIED_DEVICE_SOURCE")
        if verified is None:
            app=root/"Device"
            verified=gate.source_copy(source,app)
            gate.build(app,root/"DeviceDD")
        else:
            require(os.environ.get("GITHUB_ACTIONS")=="true","unexpected workflow state")
        project=root/"Simulator"
        require(gate.source_copy(source,project)==verified,"device and preview sources differ")
        instrument(project)
        gate.generate(project)
        dd=root/"SimDD"
        run("xcodebuild","-quiet","-project","Vdvoem.xcodeproj","-scheme","VdvoemAudit",
            "-configuration","Debug","-destination","generic/platform=iOS Simulator","-derivedDataPath",dd,
            "-disableAutomaticPackageResolution","-skipPackageUpdates","SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG",
            *gate.NOSIGN,"build",cwd=project,timeout=900)
        inspector=root/"image-audit"
        run("xcrun","--sdk","macosx","swiftc",QA/"ImageAudit.swift","-o",inspector,timeout=180)
        capture(dd/"Build/Products/Debug-iphonesimulator/Vdvoem.app",root,inspector,output)

if __name__=="__main__":
    main()
