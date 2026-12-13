#!/usr/bin/env python3
"""Read-only Vdvoem gate: exact unsigned product; disposable demo-only simulator project."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import uuid

PORTRAIT = "UIInterfaceOrientationPortrait"
IPAD = {PORTRAIT, PORTRAIT+"UpsideDown", "UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight"}
NOSIGN = ["CODE_SIGNING_ALLOWED=NO","CODE_SIGNING_REQUIRED=NO","CODE_SIGN_IDENTITY=","DEVELOPMENT_TEAM="]
# Never pass CI credentials or arbitrary build settings to subprocesses.
ENV = {k:v for k,v in os.environ.items() if k in {
    "HOME","USER","LOGNAME","SHELL","LANG","PATH","TMPDIR","DEVELOPER_DIR","TERM","LC_ALL",
    "__CF_USER_TEXT_ENCODING","COMMAND_MODE","CFFIXED_USER_HOME"
}}
SPEC = """
  VdvoemAuditUITests:
    type: bundle.ui-testing
    platform: iOS
    sources: [AuditUITests]
    dependencies:
      - target: Vdvoem
        embed: false
        link: false
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: ru.vdvoem.qa.uitests
        GENERATE_INFOPLIST_FILE: YES
        TEST_TARGET_NAME: Vdvoem
        TARGETED_DEVICE_FAMILY: "1,2"
schemes:
  VdvoemAudit:
    build:
      targets:
        Vdvoem: all
        VdvoemAuditUITests: [test]
    test:
      config: Debug
      targets: [VdvoemAuditUITests]
"""

def require(ok, label):
    if not ok:
        raise RuntimeError(label)

def run(*args, cwd=None, timeout=180, output=False):
    return subprocess.run([str(x) for x in args], cwd=cwd, env=ENV, check=True, text=True,
                          stdout=subprocess.PIPE if output else None,
                          timeout=timeout).stdout

def source_copy(src, dest):
    """Only copy sources and assets; never copy history, credentials or other application trees."""
    spec = (src/"project.yml")
    require(not spec.is_symlink() and spec.is_file(),"project.yml missing or linked")
    text = spec.read_text(encoding="utf-8-sig")
    require("name: Vdvoem" in text and text.count('TARGETED_DEVICE_FAMILY: "1,2"') == 2, "unexpected targets or device families")
    require(not re.search(r'(?im)^\s*(?:\w*scripts?|include|packages|preGenCommand|postGenCommand|schemes|projectReferences)\s*:',text),
            "project must be self-contained and have no build hooks")
    dest.mkdir()
    shutil.copyfile(spec, dest/spec.name)
    digest=hashlib.sha256(spec.read_bytes())
    for name in ("Sources","Widget","Shared","Assets.xcassets"):
        folder=src/name
        require(folder.is_dir() and not folder.is_symlink(),"missing native tree "+name)
        for f in sorted(folder.rglob("*")):
            require(not f.is_symlink(),"symlink in native project")
            if not f.is_file(): continue
            if name == "Assets.xcassets":
                require(f.suffix.lower() in {".json",".svg",".pdf",".png",".jpg",".jpeg"} or f.name==".DS_Store","unexpected asset")
            elif f.suffix != ".swift":
                require(f.name in {"Info.plist","Vdvoem.entitlements","VdvoemWidget.entitlements",".DS_Store"},"unexpected target file")
                continue # XcodeGen recreates plists and entitlements from the spec.
            if f.name==".DS_Store": continue
            rel=f.relative_to(src)
            target=dest/rel
            target.parent.mkdir(parents=True,exist_ok=True)
            shutil.copyfile(f,target)
            digest.update(str(rel).encode()+b"\0"+hashlib.sha256(f.read_bytes()).digest())
    print("SOURCE_SHA256",digest.hexdigest())

def inspect_plist(info, extension=False, built=False):
    if extension:
        require(info.get("NSExtension",{}).get("NSExtensionPointIdentifier") == "com.apple.widgetkit-extension", "widget entry point")
    else:
        require(info.get("UISupportedInterfaceOrientations") == [PORTRAIT],"iPhone must be portrait")
        require(info.get("UISupportedInterfaceOrientations~iphone",[PORTRAIT]) == [PORTRAIT],"iPhone orientation override")
        tablet=info.get("UISupportedInterfaceOrientations~ipad",[])
        require(len(tablet)==4 and set(tablet)==IPAD,"iPad needs exactly four orientations")
        require(not info.get("UIRequiresFullScreen",False),"unexpected iPad full-screen restriction")
        require(any("vdvoem" in row.get("CFBundleURLSchemes",[]) for row in info.get("CFBundleURLTypes",[])),"missing widget route")
    if built:
        require(sorted(info.get("UIDeviceFamily",[])) == [1,2], "built plist missing phone/tablet family")
        suffix=".widget" if extension else ""
        require(info.get("CFBundleIdentifier")=="ru.vdvoem.app"+suffix,"unexpected product id")
        require(info.get("CFBundlePackageType")==("XPC!" if extension else "APPL"),"product type")
        require(str(info.get("MinimumOSVersion","")) in {"17.0","17.0.0","17"},"deployment target changed")
        require(info.get("DTPlatformName")=="iphoneos","not an iOS device build")
        require(info.get("CFBundleShortVersionString") and info.get("CFBundleVersion"),"missing product version")

def generate(project):
    run("xcodegen","generate","--spec","project.yml",cwd=project)
    for folder in ("Sources","Widget"):
        info=plistlib.loads((project/folder/"Info.plist").read_bytes())
        inspect_plist(info,extension=(folder=="Widget"))
    print("PASS generated app and widget plists")

def inspect_product(target):
    versions=[]
    for bundle,ext in ((target,False),(target/"PlugIns/VdvoemWidget.appex",True)):
        info=plistlib.loads((bundle/"Info.plist").read_bytes())
        inspect_plist(info,ext,True)
        exe=info["CFBundleExecutable"]
        require(exe==("VdvoemWidget" if ext else "Vdvoem"),"wrong executable name")
        binary=bundle/exe
        require(binary.is_file() and binary.stat().st_size>0,"empty product binary")
        run("xcrun","lipo",binary,"-verify_arch","arm64")
        platform=run("xcrun","vtool","-show-build",binary,output=True)
        require(re.search(r"(?m)^\s*platform\s+IOS\s*$",platform),"Mach-O not for iOS")
        versions.append((info["CFBundleShortVersionString"],info["CFBundleVersion"]))
        print("PASS",exe,"iOS arm64 / UIDeviceFamily [1,2] /",info["MinimumOSVersion"],
              "version",*versions[-1],"sha256",hashlib.sha256(binary.read_bytes()).hexdigest())
    require(versions[0]==versions[1],"app and widget versions differ")

def build(project,derived):
    generate(project)
    run("xcodebuild","-quiet","-project","Vdvoem.xcodeproj","-scheme","Vdvoem",
        "-configuration","Release","-destination","generic/platform=iOS","-derivedDataPath",derived,
        "-disableAutomaticPackageResolution","-skipPackageUpdates",*NOSIGN,"build",cwd=project,timeout=1200)
    inspect_product(derived/"Build/Products/Release-iphoneos/Vdvoem.app")

def isolate_demo(project,ui):
    """This second project cannot send requests to production; it is never archived or published."""
    sync=project/"Sources/Sync.swift"
    text=sync.read_text(encoding="utf-8-sig")
    text,n=re.subn(r'static let base\s*=\s*"https?://[^"]+"',
                   'static let base = "http://127.0.0.1:9"',text)
    require(n==1,"cannot safely isolate transport")
    sync.write_text(text,encoding="utf-8")
    demo=project/"Sources/Demo.swift"
    text=demo.read_text(encoding="utf-8-sig")
    for key in ["today-root","calendar","wishes","chat","tasks","appearance","status","more"]:
        require('case "'+key+'"' in text,"missing isolated demo route "+key)
    # Even an accidental launch without test arguments must enter the fixture, never the main account flow.
    text,n=re.subn(r'static var screen: String\? \{ value\("-demo"\) \}',
                   'static var screen: String? { value("-demo") ?? "today-root" }',text)
    require(n==1,"cannot enforce demo-only bootstrap")
    text=re.sub(r'p\.myName\s*=\s*"[^"]*"','p.myName = "Тест А"',text)
    text=re.sub(r'p\.partnerName\s*=\s*"[^"]*"','p.partnerName = "Тест Б"',text)
    text=text.replace('https://example.invalid/path','http://127.0.0.1:9/fixture').replace('"example.invalid"', '"127.0.0.1/fixture"')
    require('p.myName = "Тест А"' in text and 'p.partnerName = "Тест Б"' in text,"unexpected fixture names")
    demo.write_text(text,encoding="utf-8")
    for root in ("Sources","Widget","Shared"):
        for f in (project/root).rglob("*.swift"):
            for line in f.read_text(encoding="utf-8-sig").splitlines():
                if line.strip().startswith("//"): continue
                require(not re.search(r'(?i)https?://(?!127\.0\.0\.1(?:[:/"]|$)|["])',line),
                        "unexpected URL literal in simulator-only source "+f.name)
    spec=project/"project.yml"
    spec.write_text(spec.read_text(encoding="utf-8-sig").rstrip()+"\n"+SPEC,encoding="utf-8")
    (project/"AuditUITests").mkdir()
    shutil.copyfile(ui,project/"AuditUITests"/ui.name)

def devices():
    payload=json.loads(run("xcrun","simctl","list","-j",output=True))
    runtimes=sorted((r for r in payload["runtimes"] if r.get("isAvailable") and ".iOS-" in r["identifier"]
                     and int(r["version"].split(".")[0])>=17),
                     key=lambda r: tuple(map(int,r["version"].split("."))),reverse=True)
    require(runtimes,"no installed iOS 17+ runtime")
    choices=(
        ("phone",("iPhone SE (3rd generation)","iPhone 16e","iPhone 16","iPhone 15","iPhone 17")),
        ("pad",("iPad Pro 11-inch (M4)","iPad Air 11-inch (M3)","iPad (A16)","iPad Pro 11-inch (M5)","iPad Air 11-inch (M2)")),
    )
    for family,preferred in choices:
        for rt in runtimes:
            available=[x for x in payload.get("devices",{}).get(rt["identifier"],[]) if x.get("isAvailable",True)]
            bytype={x["identifier"]:x["name"] for x in payload["devicetypes"]}
            compatible={x.get("deviceTypeIdentifier") for x in available}
            compatible.update(x["identifier"] for x in rt.get("supportedDeviceTypes",[]) if isinstance(x,dict) and "identifier" in x)
            prefix="iPhone" if family=="phone" else "iPad"
            options=[(k,v) for k,v in bytype.items() if v.startswith(prefix) and (not compatible or k in compatible)]
            if not options: continue
            options.sort(key=lambda t:preferred.index(t[1]) if t[1] in preferred else len(preferred))
            yield family,rt["identifier"],options
            break
        else: raise RuntimeError("no compatible simulator for "+family)

def create_device(family,runtime,options):
    name="VD-QA-"+family+"-"+str(uuid.uuid4())[:8]
    for ident,label in options[:8]:
        try:
            udid=run("xcrun","simctl","create",name,ident,runtime,output=True).strip()
            require(str(uuid.UUID(udid)).upper()==udid.upper(),"unexpected simulator UUID")
            print("SIMULATOR",family,label,runtime)
            return udid
        except subprocess.CalledProcessError:
            continue
    raise RuntimeError("no new "+family+" simulator could be created")

def simulator_tests(project,derived,results):
    generate(project)
    inventory=list(devices())
    require({x[0] for x in inventory}=={"phone","pad"},"missing device family")
    failed=[]
    for family,runtime,options in inventory:
        udid=create_device(family,runtime,options)
        try:
            run("xcrun","simctl","boot",udid)
            run("xcrun","simctl","bootstatus",udid,"-b",timeout=300)
            common=["xcodebuild","-quiet","-project","Vdvoem.xcodeproj","-scheme","VdvoemAudit",
                    "-configuration","Debug","-destination","platform=iOS Simulator,id="+udid,
                    "-derivedDataPath",derived,"-parallel-testing-enabled","NO",
                    "-disableAutomaticPackageResolution","-skipPackageUpdates","SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG",*NOSIGN]
            if family=="phone":
                run(*common,"build-for-testing",cwd=project,timeout=900)
            for size in ("large","accessibility-extra-large"):
                run("xcrun","simctl","ui",udid,"content_size",size)
                suffix=family+"-"+size
                action=["-resultBundlePath",results/(suffix+".xcresult")]
                if size!="large":
                    action+=["-only-testing:VdvoemAuditUITests/VdvoemAuditUITests/testScreens"]
                try:
                    run(*common,*action,"test-without-building",cwd=project,timeout=600)
                    print("PASS UI",suffix)
                except subprocess.CalledProcessError:
                    failed.append(suffix)
                    print("FAIL UI",suffix)
        finally:
            # Only UUIDs returned from this run's own simctl create. Never touch pre-existing devices.
            subprocess.run(["xcrun","simctl","shutdown",udid],env=ENV,check=False,timeout=90)
            run("xcrun","simctl","delete",udid)
    require(not failed,"UI checks failed: "+", ".join(failed))

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("project",type=Path)
    parser.add_argument("--private-results",type=Path,help="new local folder for synthetic xcresult only; prohibited in CI")
    args=parser.parse_args()
    require(sys.platform=="darwin","requires macOS and Xcode; a Linux parse is not a native build")
    for tool in ("xcodegen","xcodebuild","xcrun"):
        require(shutil.which(tool),tool+" missing")
    run("xcodebuild","-version")
    sdk=run("xcrun","--sdk","iphoneos","--show-sdk-version",output=True).strip()
    require(int(sdk.split(".")[0])>=26,"iOS SDK 26 or higher is required for Liquid Glass symbols")
    print("iOS SDK",sdk)
    with tempfile.TemporaryDirectory(prefix="vd-qa-") as work:
        root=Path(work)
        source=args.project.resolve()
        device=root/"Device"
        source_copy(source,device)
        build(device,root/"DeviceDD") # mandatory, fail early
        ui=root/"Simulator"
        source_copy(source,ui)
        isolate_demo(ui,Path(__file__).with_name("VdvoemAuditUITests.swift"))
        if args.private_results:
            require(not os.environ.get("CI"),"CI cannot export test results")
        results=(args.private_results or root/"Results").resolve()
        require(source not in results.parents,"test results cannot be written in project")
        results.mkdir(parents=True,exist_ok=False)
        simulator_tests(ui,root/"SimulatorDD",results)
        print("PASS native verification; no archive, upload or deployment")

if __name__=="__main__":
    main()

