#!/usr/bin/env python3
"""Read-only Vdvoem gate: exact unsigned product; disposable demo-only simulator project."""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import uuid
import zipfile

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
    return digest.hexdigest()

def inspect_plist(info, extension=False, built=False):
    if extension:
        require(info.get("NSExtension",{}).get("NSExtensionPointIdentifier") == "com.apple.widgetkit-extension", "widget entry point")
    else:
        require(info.get("UISupportedInterfaceOrientations") == [PORTRAIT],"iPhone must be portrait")
        require(info.get("UISupportedInterfaceOrientations~iphone",[PORTRAIT]) == [PORTRAIT],"iPhone orientation override")
        tablet=info.get("UISupportedInterfaceOrientations~ipad",[])
        require(len(tablet)==4 and set(tablet)==IPAD,"iPad needs exactly four orientations")
        require(not info.get("UIRequiresFullScreen",False),"unexpected iPad full-screen restriction")
        require(any("vdvoem-amsterdam" in row.get("CFBundleURLSchemes",[]) for row in info.get("CFBundleURLTypes",[])),"missing widget route")
    if built:
        require(sorted(info.get("UIDeviceFamily",[])) == [1,2], "built plist missing phone/tablet family")
        suffix=".widget" if extension else ""
        require(info.get("CFBundleIdentifier")=="ru.vdvoem.app.amsterdam"+suffix,"unexpected product id")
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

# Independently check all four inventories: enum cases, production switch,
# route entered by each XCTest, and methods requested from xcodebuild.
MODULE_ROUTES = (
    "tasks","calendar","wishes","lists","chat","plans","files","cards",
    "question","compat","games","capsule","vote","radar","notes","days",
    "mood","dates","today","memories","places","signal","pet","movies",
)
MODULE_TESTS = tuple("testModule"+route.capitalize() for route in MODULE_ROUTES)
PLAY_TESTS = ("testGameCatalog","testGameRoundAndRematch","testGameCheckers",
              "testGameFleet","testJarAddsMood","testJarHistory")

# Synthetic preview states live ONLY in the transient simulator project. Build
# actual board states through the rules engine; never invent a pairing or token.
PREVIEW_DATA = '''        switch Demo.screen ?? "" {
        case "mood-empty":
            d.jar.removeAll()
        case "mood-filled", "mood-packed":
            d.jar.removeAll { cal.isDate($0.date, inSameDayAs: now) }
            let count = Demo.screen == "mood-filled" ? 12 : 39
            let gap = min(300.0, now.timeIntervalSince(cal.startOfDay(for: now)) / Double(count))
            for i in 0..<count {
                let stamp = now.addingTimeInterval(-Double(count - 1 - i) * gap)
                d.jar.append(JarBall(who: i.isMultiple(of: 2) ? .me : .partner, mood: i % 5, date: stamp))
            }
        case "game-ttt", "game-checkers", "game-battleship":
            let kind: GameKind
            let moves: [Int]
            switch Demo.screen {
            case "game-ttt": kind = .ttt; moves = [0, 4, 8, 2]
            case "game-checkers": kind = .checkers; moves = [42 * 64 + 33, 21 * 64 + 28]
            default: kind = .battleship; moves = [14, 51, 52]
            }
            var game = GameLogic.make(kind, starter: .me)
            if kind == .battleship {
                let occupied: Set<Int> = [0,1,2,3, 6,7,8, 21,22,23, 25,26, 40,41, 47,48, 60,64,68,85]
                let fleet = (0..<100).map { occupied.contains($0) ? 1 : 0 }
                guard let first = Battleship.ready(game, layout: fleet, by: .me),
                      let both = Battleship.ready(first, layout: Array(fleet.reversed()), by: .partner)
                else { preconditionFailure("Invalid demo fleet") }
                game = both
            }
            for move in moves {
                guard let next = GameLogic.play(game, move: move, by: game.turn) else {
                    preconditionFailure("Invalid demo move")
                }
                game = next
            }
            d.matches = [game]
        default: break
        }
'''

def verify_routes(project,ui):
    models=(project/"Sources/Models.swift").read_text(encoding="utf-8-sig")
    games=(project/"Sources/Models2.swift").read_text(encoding="utf-8-sig")
    router=(project/"Sources/VdvoemApp.swift").read_text(encoding="utf-8-sig")
    cases=models.partition("enum Module:")[2].partition("var id:")[0]
    dispatch=router.partition("struct ModuleView: View")[2].partition("\n}")[0]
    declared=[part.strip() for line in re.findall(r"(?m)^[ \t]*case[ \t]+([^\n]+)",cases)
              for part in line.split(",")]
    routed=re.findall(r"(?m)^[ \t]*case[ \t]+\.(\w+):",dispatch)
    exercised=re.findall(r'\bfunc\s+(testModule\w+)\(\)\s*\{\s*module\("(\w+)"',ui)
    require(sorted(declared)==sorted(routed)==sorted(MODULE_ROUTES)
            and sorted(exercised)==sorted(zip(MODULE_TESTS,MODULE_ROUTES)),
            "Module, ModuleView and native route tests differ")
    kinds=games.partition("enum GameKind:")[2].partition("var id:")[0]
    inventory=[part.strip() for line in re.findall(r"(?m)^[ \t]*case[ \t]+([^\n]+)",kinds)
               for part in line.split(",")]
    catalog=re.search(r'let kinds = \[([^\]]+)\]',ui)
    require(catalog and inventory==re.findall(r'"(\w+)"',catalog[1]),
            "GameKind and native catalog test differ")

def isolate_demo(project,ui):
    """This second project cannot send requests to production; it is never archived or published."""
    verify_routes(project,ui.read_text(encoding="utf-8-sig"))
    sync=project/"Sources/Sync.swift"
    text=sync.read_text(encoding="utf-8-sig")
    text,n=re.subn(r'static let base\s*=\s*"https?://[^"]+"',
                   'static let base = "http://127.0.0.1:9"',text)
    require(n==1,"cannot safely isolate transport")
    # One static match preview needs a visible second participant. No account,
    # token, pair or connection is created. The ordinary lobby remains unpaired.
    partner="var partnerOnServer: VDMember? { pair?.members.first { $0.id != myId } }"
    require(text.count(partner)==1,"unknown fixture participant getter")
    text=text.replace(partner,'''var partnerOnServer: VDMember? {
        if Demo.screen == "game-battleship" { return VDMember(id: "fixture-b", name: "Тест Б") }
        return pair?.members.first { $0.id != myId }
    }''')
    sync.write_text(text,encoding="utf-8")
    demo=project/"Sources/Demo.swift"
    text=demo.read_text(encoding="utf-8-sig")
    for key in ["today-root","calendar","wishes","chat","tasks","appearance","status","more"]:
        require('case "'+key+'"' in text,"missing isolated demo route "+key)
    for route in ["calendar","wishes","chat","tasks"]:
        require(text.count('case "'+route+'": NavigationStack { ModuleView(module: .'+route+') }')==1,
                "seeded route no longer opens matching module")
    # Even an accidental launch without test arguments must enter the fixture, never the main account flow.
    text,n=re.subn(r'static var screen: String\? \{ value\("-demo"\) \}',
                   'static var screen: String? { value("-demo") ?? "today-root" }',text)
    require(n==1,"cannot enforce demo-only bootstrap")
    # Keep the existing seeded special cases. Route all other sections through
    # the real dispatch (including LockGate). Unknown routes must not show Today.
    fallback="default: NavigationStack { TodayView() }"
    require(text.count(fallback)==1,"unknown demo dispatch")
    seed="        data = d\n        seedCountersIfNeeded()"
    require(text.count(seed)==1,"unknown fixture initialization")
    text=text.replace(seed,PREVIEW_DATA+seed)
    text=text.replace(fallback,'''case "mood-empty", "mood-filled", "mood-packed":
            NavigationStack { ModuleView(module: .mood) }
        case "game-ttt", "game-checkers", "game-battleship":
            if let game = store.data.matches.first {
                NavigationStack { MatchView(matchID: game.id) }
            }
        default:
            if let route = Demo.screen, let module = Module(rawValue: route) {
                NavigationStack { ModuleView(module: module) }
            } else {
                Text("Неизвестный тестовый раздел")
            }''')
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

def stage_today_dial_diagnostic(project):
    """Mutate only the already verified, isolated simulator copy."""
    def edit(path, replacements):
        source=path.read_text(encoding="utf-8-sig")
        for before, after in replacements:
            require(source.count(before)==1, "unexpected diagnostic anchor: "+path.name)
            source=source.replace(before,after,1)
        path.write_text(source,encoding="utf-8")

    original="        .overlay { DialOverlay() }"
    hook="""\nprivate struct VDQADialOverlay: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if Demo.screen == "today-root" &&
            ProcessInfo.processInfo.arguments.contains("-vdqa-omit-idle-dial") {
            content
        } else {
            content.overlay { DialOverlay() }
        }
    }
}
"""
    file=project/"Sources/VdvoemApp.swift"
    edit(file, [(original, "        .modifier(VDQADialOverlay())")])
    file.write_text(file.read_text(encoding="utf-8")+hook,encoding="utf-8")

    ui=project/"AuditUITests/VdvoemAuditUITests.swift"
    launch='        app.launch()\n        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 12)'
    test='    @MainActor func testAccessibilityToday() throws { try audit("today-root") }'
    marker='        XCTAssertTrue(app.buttons.firstMatch.waitForExistence(timeout: 8))'
    edit(ui, [
        ("final class VdvoemAuditUITests: XCTestCase {",
         "final class VdvoemAuditUITests: XCTestCase {\n    private var omitTodayDial = false"),
        (launch,"""        if route == "today-root" && omitTodayDial {
            app.launchArguments += ["-vdqa-omit-idle-dial"]
        }
"""+launch),
        (marker,marker+"""\n        if screen == "today-root" {
            XCTAssertTrue(named("Сегодня", in: app).waitForExistence(timeout: 8), "VDQA:dial:heading")
            for action in ["myStatus", "chat", "hug"] {
                XCTAssertTrue(identified("nearby." + action, in: app).exists, "VDQA:dial:action")
            }
            let tab = identified("tab.today", in: app)
            let menu = identified("tab.accessibleMenu", in: app)
            XCTAssertTrue((tab.exists && tab.isHittable) || (menu.exists && menu.isHittable),
                          "VDQA:dial:navigation")
        }"""),
        (test,test+"""\n    @MainActor func testDiagnosticTodayWithoutDial() throws {
        omitTodayDial = true
        defer { omitTodayDial = false }
        try audit("today-root")
    }"""),
    ])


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

# Summaries are from a disposable fixture. Never emit raw XCTest data, user-visible
# labels, names, UUIDs, paths, attachments or messages to the workflow log.
TEST_IDS = (
    "testScreens", "testCalendarSelection", "testCompletedRemainRecoverable",
    "testDockKeepsLastCardReachable", "testPaletteSwitchAndUndo", "testWishReservationVisibility", "testAccessibilityToday", "testAccessibilityCalendar",
    "testAccessibilityTasks", "testAccessibilityWishes", "testAccessibilityChat",
    "testAccessibilityMore", "testAccessibilityAppearance", "testAccessibilityStatus",
) + MODULE_TESTS + PLAY_TESTS
DIAL_DIAGNOSTIC = "testDiagnosticTodayWithoutDial"
SAFE_TEST = re.compile(r"(?<![a-zA-Z0-9_])("+"|".join(TEST_IDS+(DIAL_DIAGNOSTIC,))+r")(?![a-zA-Z0-9_])")
SAFE_STAGE = re.compile(
    r"(?<![a-zA-Z0-9_])VDQA:((?:today-root|tasks|calendar|wishes|more|appearance|chat|status)"
    r":(?:dark|light):(?:portrait|landscape):(?:marker|frame|orientation|appearance|myStatus|chat|hug|navigation)"
    r"|dock:(?:last-card-hidden|missing|overlap|destination)"
    r"|dial:(?:heading|action|navigation)"
    r"|palette:(?:missing|initial|changed|undo-hidden|restored)"
    r"|module:(?:marker|frame|action|destination|validation|cancel|lock|protected-content)"
    r"|game:(?:catalog|pair|start|turn|cell|move|winner|rematch|history|restart)"
    r"|jar:(?:initial|choice|selected|add|count|day|history|clear)"
    r"|(?:calendar|task|wish|launch):(?:start|select|previous|next|expand|collapse|reopen|me|partner|foreground|restore))"
    r"(?![a-zA-Z0-9_])"
)
CATEGORIES = (
    ("contrast",r"contrast"),
    ("clipped",r"clipp|truncat"),
    ("dynamic-type",r"dynamic.?type"),
    ("hit-region",r"hit.?region|hit.?target"),
    ("not-hittable",r"not hittable|not interactable|not enabled|not visible|hidden|unavailable element"),
    ("label",r"element.?description|missing.*label|not labeled"),
    ("traits",r"\btraits?\b|element.?traits?"),
    ("accessibility",r"accessibility|ax.?audit|accessibilityauditissue"),
    ("missing-element",r"no matches found|no matching|not found|element.*(not exist|missing)|no element"),
    ("ambiguous-element",r"multiple matching|multiple matches|more than one match"),
    ("timeout",r"time.?out|timed out|exceeded|failed to wait|waiter|expectation"),
    ("launch",r"failed to (?:install|launch)|unable to launch|application failed"),
    ("crash",r"crash|unexpected exit|abort|lost connection|terminated unexpectedly"),
    ("predicate",r"key.value|undefined key|predicate|unrecognized selector"),
    ("expect-true",r"XCTAssertTrue"),
    ("expect-false",r"XCTAssertFalse"),
    ("expect-equal",r"XCTAssertEqual"),
    ("size",r"XCTAssertGreater|XCTAssertLess|frame"),
    ("failure",r"XCTFail"),
)

def test_id(raw):
    match=SAFE_TEST.search(raw) if isinstance(raw,str) else None
    return match[1] if match else None

def reason(raw):
    # Only controlled symbols can cross from the result bundle to public stdout.
    raw=raw[:24000] if isinstance(raw,str) else ""
    stage=SAFE_STAGE.search(raw)
    line=re.search(r"VdvoemAuditUITests\.swift(?::|\()([1-9]\d{0,2})(?!\d)",raw)
    labels=[name for name,pattern in CATEGORIES if re.search(pattern,raw,re.I)]
    parts=[]
    if stage: parts.append(stage[1])
    if line: parts.append("L"+line[1])
    return " ".join(parts+[",".join(labels[:5]) if labels else "unclassified"])

def read_result(path,section,*options,suffix):
    require(section in ("summary","tests","activities"),"unknown result section")
    def done(outcome,root=None):
        print("XCREADER",suffix,section,outcome)
        return root if root is not None else {}
    try:
        proc=subprocess.run(["xcrun","xcresulttool","get","test-results",section,"--path",str(path),*options],
                            env=ENV,capture_output=True,check=False,timeout=45)
    except subprocess.TimeoutExpired:
        return done("timeout")
    except (OSError,subprocess.SubprocessError):
        return done("command-error")
    if proc.returncode!=0: return done("command-failed")
    if not proc.stdout or not proc.stdout.strip(): return done("empty")
    try:
        root=json.loads(proc.stdout)
    except (ValueError,TypeError):
        return done("malformed")
    if not isinstance(root,dict): return done("malformed")
    return done("ok",root) if root else done("empty")

# Only these bounded, fixture-only tokens may leave the temporary runner.
# Activity names are a second source when Xcode doesn't forward Swift stdout.
AX_TESTS = {"today-root":"testAccessibilityToday", "calendar":"testAccessibilityCalendar",
            "tasks":"testAccessibilityTasks", "wishes":"testAccessibilityWishes",
            "chat":"testAccessibilityChat", "more":"testAccessibilityMore",
            "appearance":"testAccessibilityAppearance", "status":"testAccessibilityStatus"}
AX_MARKER = re.compile(
    r"\[VDAX:("+"|".join(AX_TESTS)+r"):(contrast|clipped|dynamic-type|hit-region|label|traits|detection|other):"
    r"(none|unresolved|(?:button|text|image|field|cell|switch|slider|navigation|other):"
    r"(?:pair|completed|month|styles|status|action|summary|dock|tile|day|palette|unknown):"
    r"(?:na|-?[0-9]{1,4},-?[0-9]{1,4},[0-9]{1,4},[0-9]{1,4}))\]")
AX_ENTRY = re.compile(
    r"\[VDAXENTRY:("+"|".join(AX_TESTS)+r"):(audit-start|audit-(?:completed|thrown)-[012]|(?:contrast|clipped|dynamic-type|hit-region|label|traits|detection|other):(?:present|missing))\]")

def ax_test_for_screen(screen,expected):
    if screen=="today-root" and expected==(DIAL_DIAGNOSTIC,):
        return DIAL_DIAGNOSTIC
    return AX_TESTS[screen]

def collect_entries(entries,text,expected):
    for screen,phase in AX_ENTRY.findall(text):
        test=ax_test_for_screen(screen,expected)
        if test in expected: entries.add((test,phase))

PLAY_MARKER = re.compile(
    rb"\[VDPLAY:(catalog:(?:launch|tile-[0-9])|round:(?:launch|start|move-[0-4]|winner|rematch|restart))\]")
# Only recognized XCTest method names may survive a module console trace.
# These messages indicate progress, never a pass or a replacement for xcresult.
MODULE_MARKER = re.compile(
    rb"(?i:\btest case) '(?:-\[[a-zA-Z0-9_.]+ |[a-zA-Z0-9_.]+\.)("
    + b"|".join(t.encode("ascii") for t in MODULE_TESTS)
    + rb")(?:\]|\(\))' (started|passed|failed|skipped)\b")

def collect_ax(markers,text,expected):
    for screen,kind,detail in AX_MARKER.findall(text):
        test=ax_test_for_screen(screen,expected)
        if test not in expected: continue
        if "," in detail and any(abs(int(n))>8192 for n in detail.rsplit(":",1)[1].split(",")): continue
        markers.add((test,kind,detail))

# Separate allowlist: diagnostic tokens can never satisfy a required VDAX
# marker or affect the pass/fail decision. At most four rows per shard.
AX_PROBE = re.compile(
    r"\[VDPROBE:(today-root:label:(?:app|window|group|scroll|navigation|tabs|toolbar|statusbar|other|unmapped):"
    r"(?:workspace|tabs|page|controls|leaf|nested)|(?:tasks|today-root|status):contrast:missing:"
    r"(?:symbol|graphic|text|unspecified))\]")

def collect_probes(probes,text,expected):
    for token in AX_PROBE.findall(text):
        screen,kind,role,shape=token.split(":")
        test=ax_test_for_screen(screen,expected)
        if test in expected:
            probes.setdefault((test,kind),(role,shape))

def report_probes(probes,suffix):
    for (test,kind),(role,shape) in sorted(probes.items()):
        print("XCPROBE",suffix,test,kind,role,shape)

def trace_console(log,suffix,expected):
    log.seek(0)
    ax=set()
    play={}
    modules={}
    probes={}
    entries=set()
    for line in iter(lambda:log.readline(65536),b""):
        if b"[VDPROBE:" in line: collect_probes(probes,line.decode("utf-8","replace"),expected)
        if b"[VDAXENTRY:" in line: collect_entries(entries,line.decode("utf-8","replace"),expected)
        if b"[VDAX:" in line: collect_ax(ax,line.decode("utf-8","replace"),expected)
        if b"testModule" in line:
            for token,event in MODULE_MARKER.findall(line):
                name=token.decode("ascii")
                if name in expected:
                    modules[name]="observed-start" if event==b"started" else "observed-end"
        for token in PLAY_MARKER.findall(line):
            name="testGameCatalog" if token.startswith(b"catalog:") else "testGameRoundAndRematch"
            if name in expected: play[name]=token.decode("ascii")
    for name in sorted(play): print("XCSTAGE",suffix,name,play[name])
    for name in modules: print("XCSTAGE",suffix,name,modules[name])
    covered={test for test,kind,detail in ax}
    report_probes({k:v for k,v in probes.items() if k[0] in covered},suffix)
    return ax,entries

def report_result(path,suffix,expected,markers=None,entries=None):
    require(re.fullmatch(r"(?:phone|pad)-(?:large-(?:flows|screens|focus|visual-focus|dial-(?:baseline|no-dial)|(?:play|audit|modules)-[1-9]\d*)|accessibility-extra-large-screens)",suffix),
            "unknown simulated profile")
    summary=read_result(path,"summary",suffix=suffix)
    def count(k):
        n=summary.get(k)
        return n if type(n) is int and 0<=n<=1000 else None
    passed,failed,skipped,total=(count(k) for k in ("passedTests","failedTests","skippedTests","totalTestCount"))
    print("XCRESULT",suffix,"total",total,"passed",passed,"failed",failed,"skipped",skipped)
    failures=set()
    rows=summary.get("testFailures",[])
    for row in rows if isinstance(rows,list) else []:
        if not isinstance(row,dict): continue
        name=next((k for field in ("testIdentifierString","testName","testIdentifier")
                   if (k:=test_id(row.get(field)))),None)
        failures.add((name or "runner",reason(row.get("failureText",row.get("message","")))))
    # The tree records individual statuses, and can supply detail where summary
    # only reports a generic failure or an aggregate count.
    tree=read_result(path,"tests",suffix=suffix)
    states={}
    identifiers={}
    markers=set() if markers is None else markers
    entries=set() if entries is None else entries
    def walk(nodes,current=None):
        for node in nodes if isinstance(nodes,list) else []:
            if not isinstance(node,dict): continue
            name=test_id(node.get("nodeIdentifier")) or test_id(node.get("name")) or current
            kind=node.get("nodeType")
            if kind in ("Test Case","Test") and name:
                status=node.get("result")
                if status in ("Passed","Failed","Skipped","Expected Failure","Unknown"):
                    states[name]=status
                ident=node.get("nodeIdentifier")
                if isinstance(ident,str) and re.fullmatch(r"(?:[a-zA-Z0-9_.-]+/){0,3}"+name+r"(?:\(\))?",ident):
                    identifiers[name]=ident
            if kind in ("Failure Message","Test Failure"):
                failures.add((name or "runner",reason(node.get("name",""))))
            walk(node.get("children"),name)
    walk(tree.get("testNodes",[]))
    for name in expected:
        if (name not in AX_TESTS.values() and name!=DIAL_DIAGNOSTIC) or states.get(name)!="Failed": continue
        phases={phase for test,phase in entries if test==name}
        lifecycle_complete=("audit-start" in phases
                            and any(p.startswith(("audit-completed-","audit-thrown-")) for p in phases))
        if not any(row[0]==name for row in markers) or not lifecycle_complete:
            ident=identifiers.get(name,"VdvoemAuditUITests/"+name+"()")
            activities=read_result(path,"activities","--test-id",ident,suffix=suffix)
            trace=json.dumps(activities,ensure_ascii=True)
            collect_ax(markers,trace,(name,))
            collect_entries(entries,trace,(name,))
            probes={}
            collect_probes(probes,trace,(name,))
            report_probes(probes,suffix)
        if not any(row[0]==name for row in markers):
            print("XCAX",suffix,name,"no-marker")
    for name,phase in sorted(entries):
        print("XCAXENTRY",suffix,name,phase)
    for name,kind,detail in sorted(markers):
        print("XCAX",suffix,name,kind,detail)
    for name in sorted(states):
        print("XCSTATUS",suffix,name,states[name])
    for name,detail in sorted(failures)[:120]:
        print("XCFAIL",suffix,name,detail)
    # The command's exit code alone is not evidence that the filtered test ran.
    if not summary:
        print("XCFAIL",suffix,"runner","missing-summary")
        return False
    # Counts alone cannot prove that -only-testing selected the intended methods.
    missing=sorted(set(expected)-set(states))
    if missing: print("XCFAIL",suffix,"runner","tests-not-run",",".join(missing))
    return (summary.get("result") in ("Passed","Succeeded","Success") and passed==total==len(expected)
            and failed==0 and skipped in (None,0) and not failures and not missing and not markers
            and set(states)==set(expected) and all(states[k]=="Passed" for k in expected))

def test_shards(size,family="phone"):
    # A cold iPad can spend several minutes just launching the 18 smoke fixtures.
    # Keep completed tests readable even when an unrelated invocation times out.
    require(family in ("phone","pad"),"unknown device family")
    smoke=("screens",("testScreens",),300)
    if size=="accessibility-extra-large": return [smoke]
    require(size=="large","unexpected Dynamic Type size")
    audits=tuple(t for t in TEST_IDS if t.startswith("testAccessibility"))
    flows=tuple(t for t in TEST_IDS if t!="testScreens" and t not in audits+MODULE_TESTS+PLAY_TESTS)
    # Give slow interaction scenarios their own result bundles before broad smoke.
    groups=[("play-"+str(i//2+1), PLAY_TESTS[i:i+2], 220) for i in range(0,len(PLAY_TESTS),2)]
    if family=="pad":
        # R8: a cold launch timed out before either result in play-1 was readable.
        # Keep play-2 / play-3 stable and collect the two missing results separately.
        groups[:1]=[("play-1",("testGameCatalog",),300),
                    ("play-4",("testGameRoundAndRematch",),300)]
    groups.extend([("flows",flows,300),smoke])
    module_ranges=((0,8,180),(8,12,190),(12,16,190),(16,24,180))
    # R10: the four phone invocations hit their 180/190 s wall-clock caps,
    # losing all 24 reports. Include launch and result finalization as for flows.
    groups.extend(("modules-"+str(i),MODULE_TESTS[a:b],300 if family=="phone" else limit)
                  for i,(a,b,limit) in enumerate(module_ranges,1))
    groups.extend(("audit-"+str(i//4+1),audits[i:i+4],300) for i in range(0,len(audits),4))
    require(flows and audits and len(TEST_IDS)==len(set(TEST_IDS))
            and sorted(t for _,cases,_ in groups for t in cases)==sorted(TEST_IDS),"incomplete UI test plan")
    return groups

def run_modules(command,project,log,limit):
    # subprocess.run(timeout=...) kills xcodebuild immediately. Give this
    # invocation (never the simulator or a process group) a bounded chance to
    # finish writing diagnostics. A timeout is a failure even after a clean exit.
    with subprocess.Popen(command,cwd=project,env=ENV,stdout=log,stderr=subprocess.DEVNULL) as proc:
        try:
            return proc.wait(timeout=limit)
        except subprocess.TimeoutExpired:
            proc.send_signal(signal.SIGINT)
            try: proc.wait(timeout=10)
            except subprocess.TimeoutExpired: proc.kill()
            raise

def run_shard(project,common,results,suffix,expected,limit):
    bundle=results/(suffix+".xcresult")
    action=["-resultBundlePath",bundle]
    action.extend("-only-testing:VdvoemAuditUITests/VdvoemAuditUITests/"+name for name in expected)
    print("XCSHARD",suffix,"expected",len(expected),"limit",limit)
    ok=False
    modules=any(name in MODULE_TESTS for name in expected)
    trace=modules or any(name in AX_TESTS.values() or name in PLAY_TESTS[:2] or name==DIAL_DIAGNOSTIC
                         for name in expected)
    command=[str(x) for x in (*common,*action,"test-without-building") if not (trace and x=="-quiet")]
    # Never publish console dumps or write them into the artifact directory.
    # An unlinked temporary file also retains progress on TimeoutExpired.
    with tempfile.TemporaryFile() as log:
        try:
            if modules:
                code=run_modules(command,project,log,limit)
            else:
                code=subprocess.run(command,cwd=project,env=ENV,stdout=log if trace else subprocess.DEVNULL,
                                    stderr=subprocess.DEVNULL,timeout=limit,check=False).returncode
            ok=code==0
            if not ok: print("XCFAIL",suffix,"runner","test-exit",int(code))
        except subprocess.TimeoutExpired:
            print("XCFAIL",suffix,"runner","execution-timeout")
        except OSError:
            print("XCFAIL",suffix,"runner","unable-to-start")
        markers,entries=trace_console(log,suffix,expected)
    complete=report_result(bundle,suffix,expected,markers,entries)
    return ok and complete

VISUAL_REGRESSIONS = ("testDockKeepsLastCardReachable", "testAccessibilityMore")
FOCUSED_AX = {
    "phone": ("testAccessibilityToday", "testAccessibilityStatus"),
    "pad": ("testAccessibilityToday", "testAccessibilityStatus", "testAccessibilityTasks"),
}

def simulator_tests(project,derived,results,selected="both",focused_first=False,diagnose_today_dial=False):
    ui=(project/"AuditUITests"/"VdvoemAuditUITests.swift").read_text(encoding="utf-8-sig")
    test_ids=TEST_IDS+((DIAL_DIAGNOSTIC,) if diagnose_today_dial else ())
    require(sorted(re.findall(r"\bfunc\s+(test\w+)\s*\(",ui))==sorted(test_ids),
            "XCTest methods and sharded plan differ")
    generate(project)
    inventory=list(devices())
    require({x[0] for x in inventory}=={"phone","pad"},"missing device family")
    require(selected in ("both","phone","pad"),"invalid simulator selection")
    require(len(inventory)==2,"duplicate or unexpected simulator families")
    failed=[]
    for family,runtime,options in inventory:
        if selected!="both" and family!=selected: continue
        udid=create_device(family,runtime,options)
        try:
            run("xcrun","simctl","boot",udid)
            run("xcrun","simctl","bootstatus",udid,"-b",timeout=420)
            common=["xcodebuild","-quiet","-project","Vdvoem.xcodeproj","-scheme","VdvoemAudit",
                    "-configuration","Debug","-destination","platform=iOS Simulator,id="+udid,
                    "-derivedDataPath",derived,"-parallel-testing-enabled","NO",
                    "-disableAutomaticPackageResolution","-skipPackageUpdates","SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG",*NOSIGN]
            # An isolated iPad runner has no iPhone build to reuse.
            if family=="phone" or selected=="pad":
                run(*common,"build-for-testing",cwd=project,timeout=900)
            if diagnose_today_dial:
                run("xcrun","simctl","ui",udid,"content_size","large")
                for name,method in (("baseline","testAccessibilityToday"),("no-dial",DIAL_DIAGNOSTIC)):
                    suffix=family+"-large-dial-"+name
                    if not run_shard(project,common,results,suffix,(method,),300):
                        failed.append(suffix)
                continue # Never run the full gate against a diagnostic binary.
            if focused_first:
                run("xcrun","simctl","ui",udid,"content_size","large")
                visual_ok=run_shard(project,common,results,family+"-large-visual-focus",VISUAL_REGRESSIONS,300)
                print("FOCUSED AX",family,len(FOCUSED_AX[family]))
                ax_ok=run_shard(project,common,results,family+"-large-focus",FOCUSED_AX[family],300)
                if not visual_ok: failed.append(family+"-focused-visual")
                if not ax_ok: failed.append(family+"-focused-accessibility")
                if not (visual_ok and ax_ok):
                    print("FAIL focused regressions; full family verification was not run",family)
                    continue
                print("PASS focused regressions; starting full family verification",family)
            for size in ("large","accessibility-extra-large"):
                run("xcrun","simctl","ui",udid,"content_size",size)
                profile=family+"-"+size
                passed=True
                for name,expected,limit in test_shards(size,family):
                    suffix=profile+"-"+name
                    if not run_shard(project,common,results,suffix,expected,limit):
                        failed.append(suffix)
                        passed=False
                print("PASS UI" if passed else "FAIL UI",profile)
        finally:
            # Only UUIDs returned from this run's own simctl create. Never touch pre-existing devices.
            subprocess.run(["xcrun","simctl","shutdown",udid],env=ENV,check=False,timeout=90)
            run("xcrun","simctl","delete",udid)
    require(not failed,"UI checks failed: "+", ".join(failed))

def export_ipa(target, output):
    """Package the inspected device binary and seal it to the existing owner key."""
    require(os.environ.get("GITHUB_ACTIONS")=="true", "private export is CI-only")
    runner=Path(os.environ["RUNNER_TEMP"]).resolve()
    require(output.resolve()==runner/"vd-ipa.sealed.json" and not output.exists(),
            "unexpected export destination")
    package=io.BytesIO()
    required={"Payload/Vdvoem.app/Info.plist", "Payload/Vdvoem.app/Vdvoem",
              "Payload/Vdvoem.app/PlugIns/VdvoemWidget.appex/Info.plist",
              "Payload/Vdvoem.app/PlugIns/VdvoemWidget.appex/VdvoemWidget"}
    with zipfile.ZipFile(package,"w",compression=zipfile.ZIP_DEFLATED,compresslevel=6) as archive:
        for path in sorted(target.rglob("*")):
            require(not path.is_symlink() and (path.is_dir() or path.is_file()),
                    "unexpected bundle member")
            relative=path.relative_to(target)
            require(not any(p in {"embedded.mobileprovision","_CodeSignature"} for p in relative.parts),
                    "unexpected signing material")
            if path.is_file():
                archive.write(path,(Path("Payload/Vdvoem.app")/relative).as_posix())
    with zipfile.ZipFile(package) as archive:
        require(required.issubset(archive.namelist()) and archive.testzip() is None,
                "generated IPA invalid")
    payload=package.getvalue()
    run_path=Path(__file__).with_name("seal.cjs")
    subprocess.run(["node", str(run_path), str(output)], env=ENV, input=payload, check=True, timeout=180)
    require(output.is_file() and output.stat().st_size>len(payload),"sealed IPA missing")
    print("IPA_SHA256", hashlib.sha256(payload).hexdigest(), "bytes", len(payload))

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("project",type=Path)
    parser.add_argument("--device-only",action="store_true",help="verify the unsigned native product, then stop")
    parser.add_argument("--sealed-ipa",type=Path,help="export an owner-encrypted unsigned IPA from the verified build")
    parser.add_argument("--private-results",type=Path,help="new local folder for synthetic xcresult only; prohibited in CI")
    parser.add_argument("--family",choices=("both","phone","pad"),default="both",
                        help="run all UI scenarios on the chosen simulator family")
    parser.add_argument("--focused-first",action="store_true",help="require the R13 regressions to pass before full family verification")
    parser.add_argument("--diagnose-today-dial",action="store_true",
                        help="compare two Today audits; never report full UI verification")
    args=parser.parse_args()
    require(not args.diagnose_today_dial or not (args.device_only or args.focused_first),
            "Today Dial differential cannot run as a device or full verification")
    require(not (args.device_only and args.focused_first),"focused accessibility is simulator-only")
    require(not args.device_only or args.family=="both","device verification is not a simulator test")
    require(not args.sealed_ipa or args.device_only,"IPA export requires device verification")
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
        verified=os.environ.get("VERIFIED_DEVICE_SOURCE")
        if verified is None:
            device=root/"Device"
            verified=source_copy(source,device)
            build(device,root/"DeviceDD") # mandatory, fail early
            if args.device_only:
                if args.sealed_ipa:
                    export_ipa(root/"DeviceDD/Build/Products/Release-iphoneos/Vdvoem.app", args.sealed_ipa)
                if os.environ.get("GITHUB_ACTIONS")=="true":
                    with open(os.environ["GITHUB_OUTPUT"],"a",encoding="utf-8") as file:
                        print("source="+verified,file=file)
                print("PASS unsigned product verification")
                return
        else:
            require(os.environ.get("GITHUB_ACTIONS")=="true" and not args.device_only,"unexpected workflow state")
            require(re.fullmatch(r"[a-f0-9]{64}",verified) is not None,"invalid device source digest")
        if os.environ.get("GITHUB_ACTIONS")=="true" and args.family!="both":
            require(os.environ.get("VERIFIED_DEVICE_SOURCE") is not None,"split job requires verified device source")
        ui=root/"Simulator"
        require(source_copy(source,ui)==verified,"device and simulator sources differ")
        isolate_demo(ui,Path(__file__).with_name("VdvoemAuditUITests.swift"))
        if args.diagnose_today_dial:
            stage_today_dial_diagnostic(ui)
        if args.private_results:
            require(not os.environ.get("CI"),"CI cannot export test results")
        results=(args.private_results or root/"Results").resolve()
        require(source not in results.parents,"test results cannot be written in project")
        results.mkdir(parents=True,exist_ok=False)
        simulator_tests(ui,root/"SimulatorDD",results,args.family,args.focused_first,args.diagnose_today_dial)
        if args.diagnose_today_dial:
            print("PASS Today Dial differential only; full verification was not run")
            return
        print("PASS native verification; no archive, upload or deployment")

if __name__=="__main__":
    main()
