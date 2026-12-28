"""Conservative source boundaries for YSKlanet. This is a review aid, not a proof."""
import hashlib
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FONTS = {
    "JetBrainsMono-OFL.txt": "b2fe5e8987594e9ffd1d2ca52a2f5d73eb8335243893c5d6254b5ad69269591d",
    "JetBrainsMono.ttf": "48715a42ec242c21e9f02692891e147d022299a52e48d5e413e1a942193ffeda",
    "Manrope-OFL.txt": "58172e0c0fac2cda8a37b348164bb55e44b0e69051e557e92b1d3f6910141f7b",
    "Manrope.ttf": "3ae11c49db0455a3cc33e37d380f20fdb8c7f8b41dc07625c177e3d87a9d6ae6",
    "SpaceGrotesk-OFL.txt": "564ce565c371c5e5bbf286006565a7c9aa55a9f56e7ca58d56e05d649dd61a72",
    "SpaceGrotesk.ttf": "acad6de1fc93436f5c0f1f4137751ef04f1aea3063e7036535970ffcfbd79f72",
}
SERVICES = {"plain", "tracking", "list", "unique"}
FINDER = {"newFile", "rename", "move"}


def source_tree(helper=False):
    if helper:
        paths = [p for p in (ROOT / "Windows").iterdir() if p.suffix in {".swift", ".h", ".c"}]
        paths += [ROOT / "Sources" / name for name in ("WindowLayout.swift", "InputPolicy.swift", "PlanetType.swift", "DeviceVitals.swift", "DeviceVitalsNVMe.h")]
    else:
        paths = [p for p in (ROOT / "Sources").iterdir() if p.suffix in {".swift",".h",".c"}]
    return {p.name: p.read_text() for p in sorted(paths)}


def check_common(files, check, label):
    src = "\n".join(files.values())
    deny = {
        "no explicit network stack, listener or web view":
            r"\b(URLSession\w*|URLRequest|NWConnection|NWListener|CFNetwork\w*|WKWebView|WebSocket|CFSocket\w*)\b|"
            r"\b(socket|connect|connectx|sendto|recvfrom|getaddrinfo|listen|accept4?)\s*\(",
        "no direct shell, automation, child task, private code loader or service installer":
            r"\b(Process|NSTask|NSAppleScript|NSAppleEventDescriptor|dlopen|dlsym|popen|execve|posix_spawnp?|"
            r"AuthorizationExecuteWithPrivileges|SMJobBless|SMAppService|NSAppleEventManager|NSXPCConnection|CFMessagePort)\b"
            r"(?:\s*[(.]|\s*\w*\()|(?<!\.)\bsystem\s*\(",
        "no direct credential store access or privileged installation":
            r"\b(SecItem\w+|SecKeychain\w+|SFAuthorization\w*|AuthorizationCreate|setuid|setgid|SMJobBless|"
            r"NSUbiquitousKeyValueStore|NSUserAppleScriptTask|NSDistributedNotificationCenter)\b",
        "no obvious developer home paths, embedded keys or debug workarounds":
            r"BEGIN [A-Z ]*PRIVATE KEY|gh[pousr]_[A-Za-z0-9]{24,}|sk-[A-Za-z0-9_-]{20,}|/Users/|"
            r"com\.apple\.quarantine|removexattr|task_for_pid|DYLD_INSERT_LIBRARIES",
        "no raw keyboard streams, private multitouch or synthetic keys":
            r"\b(kEventRawKeyDown|kEventRawKeyUp|IOHIDManager\w*|IOHIDQueue\w*|IOHIDEventSystem\w*|"
            r"MTDevice\w*|MultitouchSupport|CGEventCreateKeyboardEvent|CGWarpMouseCursorPosition)\b|"
            r"CGEvent\(keyboardEventSource:|NSEvent\.addLocalMonitorForEvents",
    }
    for what, pat in deny.items():
        matches = [f for f, source in files.items() if re.search(pat, source)]
        check(not matches, f"{label} · {what}" + (f" in {matches}" if matches else ""))
    return src


def scope(files, check, label, pattern, expected):
    actual = {name for name, source in files.items() if re.search(pattern, source)}
    detail = "" if actual == expected else f" · got {sorted(actual)}"
    check(actual == expected, label + detail)


def main_scope(check):
    f = source_tree()
    src = check_common(f, check, "Main")

    def only(pattern, where, label):
        scope(f, check, label, pattern, set(where.split()))

    only(r"\b(AXUIElement\w*|AXIsProcessTrusted\w*|SCShareableContent|EKEventStore|CGWindowListCreateImage|"
         r"CGEvent\w*|CGDisplayCreateImage|CGGetDisplaysWithRect|IOServiceOpen|IOHIDSet\w*)\b", "",
         "No AX, event tap, HID writes, full screen enumeration, raw display image or calendar store in main app")
    only(r"\b(SCContentSharingPicker|SCStream|SCRecordingOutput|SCScreenshotManager)\b",
         "WindowPicture.swift WindowSession.swift", "Two picker-based capture components")
    check(all("[.singleWindow]" in f[name] and "allowsChangingSelectedContent=false" in f[name]
              and "capturesAudio=false" in f[name] for name in ("WindowPicture.swift", "WindowSession.swift"))
          and "captureMicrophone=false" in src and "static let maxSeconds=300" in src,
          "Single-window policy, no audio, five-minute ceiling")
    check("model.work.live.stop()" in f["Application.swift"] and "live.stop()" in f["Workbench.swift"]
          and "previewPermitted" in src and "preview=nil" in src and "SCRecordingOutputConfiguration()" in src
          and "awaitingCaptureEnd" in src and "mustFinishWrite" in src and "savingExports" in src,
          "Close, suspend and pending recording and export completion guards")
    only(r"\bAVCapture\w+", "Mirror.swift", "Camera APIs isolated to mirror")
    check(src.count("AVCaptureDevice.requestAccess(for:.video)") == 1
          and "static let maximum = 120" in f["Mirror.swift"] and "session.removeInput" in f["Mirror.swift"]
          and "model.work.mainWindow?.isKeyWindow==true" in f["Mirror.swift"] and "applicationDidResignActive" in src
          and "session.addOutput" not in src and "requestAccess(for:.audio)" not in src
          and not re.search(r"\b(AVAudioRecorder|AVAudioEngine|AVCaptureVideoDataOutput|AVCaptureMovieFileOutput)\b", src),
          "Foreground-only camera permission, two-minute timer and preview layer, no camera output sink")
    only(r"IOHIDDevice", "Peripherals.swift", "HID registry references isolated to accessory properties")
    check(src.count('"IOHIDDevice"') == 1 and "IORegistryEntryCreateCFProperty" in src, "One HID registry class name")
    only("AudioObjectSetPropertyData", "AudioRoutes.swift", "System routes have a single implementation")
    check("item.token==requested.token" in src and "guard writable(id,selector,scope)" in src,
          "Audio identity and control checks before writes")
    only(r"renamex_np\(", "AppReview.swift BatchFiles.swift ClipDesk.swift MovieDestination.swift",
         "Four explicit local move sites")
    check(src.count("renamex_np(") == src.count("RENAME_EXCL | RENAME_NOFOLLOW_ANY") == 4
          and "FileStamp.read(source)==expected" in src and "static let maximum=64" in f["BatchFiles.swift"]
          and "O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW_ANY|O_CLOEXEC" in f["LocalFile.swift"],
          "Exclusive single-file moves and output creation without replacing documents")
    only(r"\bunlinkat\(", "ProjectFile.swift", "Cleanup restricted to our private book staging")
    only(r"\brenameatx_np\(", "ProjectFile.swift AppUpgrade.swift", "File-descriptor moves limited to book and confirmed upgrade")
    exchange = f["AppUpgrade.swift"]
    check(exchange.count("renameatx_np(")==1 and "RENAME_SWAP | RENAME_NOFOLLOW_ANY" in exchange
          and "O_RDONLY|O_DIRECTORY|O_NOFOLLOW_ANY|O_CLOEXEC" in exchange
          and "entry(first,name)==before,entry(second,name)==after" in exchange and "mkdirat(fd,name,mode_t(0o700))" in exchange
          and "old.trust == .notarized,next.trust == .notarized" in exchange and ".mayInstall" in exchange
          and "home(folder.root)" in exchange and "old.comparison(with:next) == .newer" in exchange
          and "samePackage(installed,staged),samePackage(backup,old)" in exchange and "closed(old.identifier)" in exchange
          and "exchange {AppUpgrade.rollback(saved)}" in f["SoftwareDesk.swift"]
          and not re.search(r"\.trashItem\(|\.removeItem\(|\.replaceItem|\.openApplication|NSWorkspace",exchange),
          "Exchange two verified directories only, same identity, private user archive, explicit rollback")
    check("O_EXLOCK" in src and "try entry(dir,name)==expected" in src and "try handle.synchronize()" in src
          and "node.links==1" in src and "Projects-v2.json" in src and "Projects-v3.json" in src
          and "try entry(dir,Self.previous)" in src,
          "Guarded local book migration, descriptor and concurrent writer checks")
    only(r"\b(?:f?getxattr|f?listxattr)\(", "DirectoryAudit.swift", "Attribute length checks confined to duplicate review")
    check("fgetxattr(fd,key,nil,0,0,0)" in src and "guard plainData(fd)" in src
          and not re.search(r"\bf?(?:set|remove)xattr\(",src),
          "No attribute data read or changed; skip Finder tags, comments, resource forks and unknown errors")
    only(r"\.trashItem\(", "AppReview.swift AppFootprint.swift DirectoryAudit.swift", "Trash only in app, approved cache and duplicate review")
    only("NSFileCoordinator", "DirectoryAudit.swift", "Coordinator only used for duplicates")
    footprint = f["AppFootprint.swift"]
    check("kind == .cache,app.mayRemove,bundle==app.identifier" in footprint and "LocalNode.at(app.url)==nil" in footprint
          and "kind.matches(url,id:app.identifier)" in footprint and "Self.inspect(folder.root,kind:.cache,app:app)==self" in footprint
          and "item.links==1" in footprint and "access.kind == .folder" in footprint and "removed==record,status == .removed" in src
          and footprint.count(".trashItem(")==1 and "software.writing" in src,
          "Cache only after explicit removal, same identifier and unchanged tree, data and logs are read-only")
    check(src.count(".trashItem(") == 3 and "FileReview.digest(retained,in:folder)==fingerprint" in src
          and "FileReview.digest(copy,in:folder)==fingerprint" in src and "guard verify()" in src
          and "app.mayRemove,inspect(app.url)==app" in src, "Revalidation of both duplicate copies and selected app")
    cleanup = f["DirectoryAudit.swift"]
    check("item.contained(in:dir)" in cleanup and "trail.count<maxDepth" in cleanup
          and "item.root.resolvingSymlinksInPath().path==item.root.path" in cleanup and "pending.count<maxFolders" in cleanup
          and ".skipsSubdirectoryDescendants,.skipsPackageDescendants,.skipsHiddenFiles" in cleanup
          and "guard ready() else" in cleanup and "static let limit=8" in cleanup
          and "isDisjoint(with:" in cleanup and "selection?.id==plan.id" in f["Cleanup.swift"]
          and "plan.matches(report,keepers:chosen)" in f["Cleanup.swift"],
          "Checked ancestors and bounded duplicate batch with explicit retained files and stop-on-change")
    check("AVAssetReferenceRestrictions.forbidAll" in src and "AVURLAssetShouldSupportAliasDataReferencesKey:false" in src,
          "Media reference restrictions")
    only(r"RegisterEventHotKey\(", "Workbench.swift MacInput.swift", "Only three named shortcuts and up to eight Hyper registrations")
    check(src.count("RegisterEventHotKey(") == 2 and src.count("UnregisterEventHotKey(") >= 2
          and "kEventHotKeyPressed" in src and "kVK_ANSI_8" in src, "Symbolic Carbon shortcuts and removal")
    only(r"\.(?:keyDown|keyUp|flagsChanged)\b", "MacInput.swift Turn.swift", "Typed-event filters confined to our main, memo and cleaning windows")
    check("isKeyWindow" in f["Turn.swift"] and "area.isEditable" in src and "NSSecureTextField" in src
          and "event.characters" not in src and src.count("addGlobalMonitorForEvents") == 1
          and "event.keyCode==key.rawValue" in f["Turn.swift"] and "let key=edge.mac.sideKey" in f["Turn.swift"]
          and "case option=61,shift=60,command=54,control=62" in f["MacInput.swift"]
          and "!(firstResponder is NSTextView)" in f["Turn.swift"] and "side.acceptDigit(at:event.timestamp)" in f["Turn.swift"]
          and "HyperLinks.digits.firstIndex" in f["Turn.swift"] and "edge.mac.sideFavorites" in f["Turn.swift"]
          and "editor !== area" in f["Turn.swift"] and "field !== delegate" in f["Turn.swift"]
          and "model.mac.cleaning.stop()" in src and "NSApplication.didChangeScreenParametersNotification" in src
          and src.count("NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel)") == 1
          and "if model.prefs.externalScroll" in src and "NSEvent.removeMonitor" in src,
          "Opt-in global scroll observation only, no global key-event listener")
    check("case switcher=4, quietInput=5, chooseWindow=6" in src and "controller.purpose.rawValue==code" in src
          and "inputKey.disable();frameKey.disable()" in src and "self.model.readyForSnapshot" in src
          and src.count(".inputMute(false)")==1 and ".inputMute(false)" in f["SoundViews.swift"]
          and "if !muted {apply(.inputMute(true),to:mic)}" in f["AudioRoutes.swift"] and "hasUnexportedWork" in f["Application.swift"],
          "Session-only mute and picker, no unmute shortcut, capture with review")
    only("NSEvent.pressedMouseButtons", "Effects.swift", "Mouse button sampling confined to visual effects")
    only("DistributedNotificationCenter", "Application.swift", "Only the app lifecycle subscribes to lock signals")
    check(src.count("DistributedNotificationCenter.default().addObserver") == 1 and src.count("com.apple.screenIsLocked") == 1
          and "com.apple.screenIsUnlocked" not in src and "func endPrivateSession()" in src,
          "No unlock commands via distributed notification")
    only("NSPasteboard", "Projects.swift MediaLab.swift SelectionService.swift ClipDesk.swift",
         "Clipboard and text services only in reviewed components")
    check(src.count("NSPasteboard.general") == 2 and src.count("board.string(forType:.string)") == 1
          and src.count("getPlainText(from:.general)") == 1 and src.count("clips.strip(.general)") == 1
          and src.count("clips.collect(.general)") == 1 and "board.pasteboardItems?.count==1" in src
          and "board.changeCount==version" in src and "guard remember, Self.acceptable(text)" in src
          and "clips.clearHistory()" in src and not re.search(r"board\.(?:data|readObjects)\b", src),
          "Single-item explicit pasteboard reads, generation check, opt-in and ephemeral history")
    status = f["AIStatus.swift"]
    desk = f["BackgroundDesk.swift"]
    review = f["TaskRevisit.swift"]
    panel = f["BackgroundPanel.swift"]
    check('let names=["status.json","codex.json"]+(signalKinds.isEmpty ? []:[SignalFile.name])' in status
          and "for name in names" in status
          and "O_EVTONLY|O_NOFOLLOW_ANY|O_CLOEXEC|O_NONBLOCK" in status
          and "LocalNode.openFile(fd)?.sameObject(node)==true" in status
          and "LocalNode.at(folder)?.sameObject(root)==true" in status
          and "original.safeDocument,original.bytes<=limit" in status
          and "taskCards.contains(job)" in status and "original.safeDocument" in status
          and "static let maximum=128" in status and "retention:TimeInterval=3600" in status
          and "background.clear()" in f["SessionPolicy.swift"] and "ai.clearChanges()" in f["Model.swift"],
          "Scoped feed reads, two standard plus one opt-in observer, checked result and volatile progress history")
    receipts = f["ProcessSignals.swift"]
    writer = (ROOT / "Tools/activity.py").read_text()
    check('static let name="activity.json"' in receipts and "static let limit=65_536" in receipts
          and "file.events.count<=64" in receipts and "canonical==data.dropLast()" in receipts
          and "guard !kinds.isEmpty" in receipts and "kinds.contains($0.source)" in receipts
          and "item.mode & 0o7777 == 0o600" in receipts and "dir.mode & 0o7777 == 0o700" in receipts
          and not re.search(r"NSWorkspace|NSPasteboard|UserDefaults|FileManager|openResult",receipts),
          "Opt-in source schema, record and byte limit, private modes, no handoff")
    check("sys.stdin.buffer.read(262145)" in writer and "os.O_NOFOLLOW" in writer and "st_nlink == 1" in writer
          and "os.O_EXCL" in writer and "src_dir_fd=fd, dst_dir_fd=fd" in writer and '"Stop": "review"' in writer
          and "hashlib.sha256(identity.encode" in writer
          and not re.search(r"\b(socket|requests|urllib|subprocess|ctypes|importlib|multiprocessing|sqlite3|eval|exec|system|popen|pickle)\b",writer),
          "External adapter is local, locks and replaces its own receipt, no agent database or command execution")
    check("static let maximum=8" in review and "static let intervals=[5,15,30,60]" in review
          and "feed==model.ai.sessionID" in review and "presentReminder?()" in desk
          and "model.mayFloatActivity" in desk and "model.mayFloatActivity" in panel
          and ".nonactivatingPanel" in panel and "panel.isRestorable=false" in panel
          and "static let maximum = 4" in desk and "instance.isTerminated" in desk
          and not re.search(r"\b(?:UserDefaults|FileManager|NSPasteboard|UNUserNotificationCenter|NSBackgroundActivityScheduler|Timer\.scheduledTimer|NSWorkspace|NSAppleScript)\b",
                            review + panel + desk),
          "Session reminder uses panel heartbeat, no service, task-file copy or system notification")
    art = f["Orbit.swift"] + f["PlanetMetal.swift"] + f["PlanetFlight.swift"] + f["MatrixScene.swift"]
    check("device.makeLibrary(source:Self.code,options:nil)" in art and "aim.x.isFinite,aim.y.isFinite" in art
          and "z.width==w,z.height==w" in art and "depth=nil" in art and "mark.isMatrix" in art
          and "pending?.cancel()" in art and "engine.encode" in art,
          "Matrix renderer bounds, depth buffer release and idle teardown")
    check("static let key=\"YSKlanet.interfaceFont.v7\"" in f["PlanetType.swift"]
          and "tidyDrafts(clear:true)" in f["SessionPolicy.swift"] and "session==fileSession" in f["Model.swift"]
          and "fileSession==command.epoch" in f["Commands.swift"],
          "Local type choice, private draft lifetime and palette cancellation")
    edges = f["EdgeScreen.swift"]
    check("device.makeLibrary(source: Self.scene, options: nil)" in art and ".activeInKeyWindow" in art
          and "w.isKeyWindow" in art and "w.occlusionState.contains(.visible)" in art
          and "display?.invalidate()" in art and "if drawScene(), flight.settled {stopClock()}" in art
          and "model.animating && !reduced" in art and "view.disconnect()" in art
          and "GlassPanel(level:level,acceptsInput:false" in edges and "guard options?.usesCursor==true" in edges
          and "guard running,!prefs.hideIslandContent" in edges
          and not re.search(r"addGlobalMonitor|CGEvent|NSPasteboard|UserDefaults|NSWorkspace|mouseLocation\b",art+edges),
          "Local globe bearing, embedded shader, explicit idle teardown and noninteractive peripheral surfaces")
    notice = f["NoticeClip.swift"]
    check("BoundedRead.bytes(url,limit:maxBytes)" in notice and "dimensions(w,h)" in notice
          and "CGImageSourceGetCount(image)==1" in notice and "grant.close()" in notice
          and "Task.sleep(for:.seconds(120))" in notice and "org.nspasteboard.ConcealedType" in src
          and "prepareForNewContents(with:.currentHostOnly)" in src and "feed.draft" in notice
          and not re.search(r"NSPasteboard|UserDefaults|SCStream|NSWorkspace|sqlite3|URLSession",notice)
          and "draft.clear()" in f["PulseFeed.swift"] and "entry.compact(model.ru)" in f["WorkIsland.swift"],
          "Local crop OCR, explicit text confirmation, private host-only copy and no notification database")
    pulses = f["PulseFeed.swift"]
    check("hideAt=now+20" in pulses and "PulseFeed.mayCopy(items)" in pulses
          and "let general=matches.filter{$0.source != .notice}" in pulses and "didResignActiveNotification" in notice
          and "Pulse.redactDigits(text)" in notice and ".privacySensitive()" in notice,
          "Imported messages are hidden, single-copy only, with bounded redaction and reveal lifetime")
    svc = f["SelectionService.swift"]
    check("![" in svc and "NSPasteboard.Name.general,.find,.font,.ruler,.drag" in svc
          and "case plain,tracking,list,unique" in svc and "board.changeCount==generation" in svc
          and not re.search(r"EdgeModel|NSWorkspace|NSOpenPanel|URLSession|FileManager|UserDefaults|NSPasteboard\.general", svc),
          "Selection service denies shared boards, contains no project, filesystem or launcher access")
    finder = f["FinderRequest.swift"]
    check("FinderRequest.parse(paths" in svc and "item.string(forType:.fileURL)" in svc
          and "request.valid()" in finder and "parts[1]==user" in finder
          and "directory:target" in finder and "NSWorkspace" not in finder and "FileManager" not in finder
          and "selectLocal(folder:true" in finder and "access.url.path.precomposedStringWithCanonicalMapping==request.path" in finder
          and "Set(request.names)" in finder and "hits.count==requested.count" in f["BatchFiles.swift"],
          "Finder proposals require a local home selection, review, powerbox approval and exact file match")
    check("NSDragOperation {.copy}" in src and "static let lifetime:TimeInterval=15*60" in f["Transit.swift"]
          and "Self.check(row.access)==row.node" in src and "transit.clear()" in src,
          "Transfer shelf expires, validates identities and requests copy-only drag")
    check("value.encode()==data" in src and "imported.favoriteTools?.allSatisfy" in src
          and "bookmark:" not in f["ProjectPacket.swift"] and "shelf:" not in f["ProjectPacket.swift"],
          "Portable project schema excludes stored grants")
    check(src.count("NSOpenPanel()") == 2 and src.count("NSSavePanel()") == 1 and ".securityScopeAllowOnlyReadAccess" in src
          and ".withoutMounting" in src and "url.stopAccessingSecurityScopedResource()" in src
          and "info.isExecutable != true" in src and "info.isSymbolicLink != true" in src and "mode & 0o111 == 0" in src,
          "Powerbox dialogs, read-only scoped bookmarks and executable filtering")
    check('c.scheme?.lowercased() == "https"' in src and "c.user == nil, c.password == nil" in src
          and "CleanInput.web(material.content)" in src, "Stored web targets revalidated before opening")
    check("SecStaticCodeCheckValidity" in src and ".noNetworkAccess" in src and "SecRequirementCreateWithString" in src
          and "kSecCSCheckNestedCode" in src and "trust == .notarized" in src and "mounterTrusted()" in src
          and "volumeIsReadOnly==true" in src, "Offline code validity, nested seal, mounter and local install boundaries")
    packages = f["AppReview.swift"]
    check("visited.count<32" in packages and "here.path != root.path" in packages
          and "containedLink(file,within:root,volume:baseline.volume,budget:&linkBudget)" in packages
          and "guard boundedBundle(pending)" in packages and "final.node.sameObject(copied.node)" in packages
          and "SoftwareReview.boundedBundle(old.url),SoftwareReview.boundedBundle(staged.url)" in exchange,
          "Verify internal framework links with fixed bounds and validate both sides before exchanging")
    images = f["ImageVolumes.swift"]
    virtual = f["DiskImageID.swift"]
    only("DADisk|DASession", "DiskImageID.swift DeviceVitals.swift", "Virtual media and read-only boot volume identification")
    only(r"\bIOPMAssertion(?:Create\w*|Release|Set\w*)\(", "MacServices.swift",
         "Idle sleep assertions confined to the power driver")
    check(set(re.findall(r"\bkIOPMAssertionType\w+",src)) == {"kIOPMAssertionTypePreventUserIdleSystemSleep"}
          and "model.stopAwake()" in f["Application.swift"]
          and "awakeBatteryWarning" in f["StayAwakeControl.swift"]
          and "kIOPMAssertionTimeoutActionTurnOff" in f["MacServices.swift"],
          "System idle only, visible warning, finite requests expire in powerd")
    only(r"\bDarwin\.sysctl\(", "Peripherals.swift", "Interface totals read in a single adapter")
    check("IFMIB_IFALLDATA, 0, IFDATA_GENERAL" in f["Peripherals.swift"]
          and "rows.baseAddress, &length, nil, 0" in f["Peripherals.swift"]
          and "bytes % stride == 0" in f["LinkTotals.swift"],
          "Network read-only, whole counters, no write payload")
    only(r"YSKReadNVMeHealth\(", "DeviceVitals.swift DeviceVitalsNVMe.h", "System drive adapter and single Swift caller")
    check("guard includeSMART else" in f["DeviceVitals.swift"]
          and "if supportsSMART(" in f["DeviceVitals.swift"]
          and "sample?.cancel()" in f["OverviewStore.swift"]
          and "overview.reset()" in f["SessionPolicy.swift"]
          and "overview.clearFolder()" in f["Model.swift"]
          and "access.close()" in f["OverviewStore.swift"],
          "Opt-in drive sample, closed grants and session cleanup")
    vitals = f["DeviceVitals.swift"]
    adapter = f["DeviceVitalsNVMe.h"]
    check(sorted(re.findall(r"\b(?:DADisk|DASession)\w+", vitals)) ==
          ["DADiskCopyIOMedia", "DADiskCreateFromVolumePath", "DASessionCreate"]
          and 'URL(fileURLWithPath: "/", isDirectory: true)' in vitals,
          "Boot media look-up restricted to read-only APIs")
    only("IOCreatePlugInInterfaceForService|SMARTReadData", "DeviceVitalsNVMe.h", "Single NVMe health adapter")
    check(adapter.count("->SMARTReadData(smart, &data)") == 1
          and "IODestroyPlugInInterface(plugin)" in adapter
          and set(re.findall(r"->(\w+)", adapter)) == {"QueryInterface","SMARTReadData","Release"}
          and "includeSMART: Bool = false" in vitals and "YSKReadNVMeHealth(node)" in vitals,
          "Read-only system NVMe SMART request with no arbitrary commands")
    inventory = f["StorageMap.swift"]
    check("O_NOFOLLOW_ANY" in inventory and "AT_SYMLINK_NOFOLLOW" in inventory
          and "O_DIRECTORY | O_NOFOLLOW" in inventory and "state.st_dev == device" in inventory
          and not re.search(r"\b(read|write|unlink|remove|rename|mmap|pread)\(|O_RDWR|O_WRONLY|O_CREAT",inventory),
          "Folder totals only from bounded, local metadata walks")
    only("unmountAndEjectDevice|didMountNotification", "ImageVolumes.swift", "No forced unmount or volume enumeration")
    check(images.count("unmountAndEjectDevice(at:root)") == 1 and "Self.inspect(source)==self" in images
          and "volumeIsEjectable==true" in images and "kDADiskDescriptionDeviceInternalKey" in virtual
          and "kDADiskDescriptionMediaWritableKey" in virtual and "DiskImageID.identify(root)" in images
          and "IOHDIXController/IOHDIXHDDrive" in virtual and "internalDrive != true,!writable,ejectable,!network" in virtual and "app.mayInstall" in images
          and "self.choices.count<3" in images and "sleep(for:.seconds(90))" in images and "discovery.clear()" in src
          and "ejectable==image" in src and "installed != nil" in src and "mountedVolumeURLs" not in src,
          "Time-limited DMG hints and confirmed read-only disk image ejection after placing the app")
    check("guard !busy,request==issued" in f["SoftwareDesk.swift"] and "let id=UUID()" in f["SoftwareDesk.swift"]
          and "if epoch==ticket,image===selection" in src and "desk.commit(request)" in f["SoftwareView.swift"],
          "Confirmation is single-use, session-specific and tied to app/image selection")
    updates = f["LocalUpdates.swift"]
    check("next.otherDeveloper" in updates and "urlsForApplications(withBundleIdentifier:next.identifier)" in updates
          and "installedLocation(item.url)" in updates and "item.identifier==next.identifier" in updates
          and "SoftwareReview.inspect" in updates and "numeric(row.offered)" in updates
          and "static let cap=16" in updates and "updates.reset()" in f["MacDesk.swift"]
          and not re.search(r"\.open\(|UserDefaults|FileManager|SoftwareReview\.(install|remove)\(",updates),
          "Only signed local matches, bounded review, no update launch or persistent inventory")
    check("NSColorSampler().show" in src, "System color sampler")
    check("kSecCSCheckAllArchitectures | kSecCSStrictValidate" in src and "SHA256.hash(data:data)" in src
          and "let ok=await Task.detached" in f["AppSwitch.swift"] and "sums.count==3" in f["AppSwitch.swift"]
          and "Contents/_CodeSignature/CodeResources" in src, "Executable, metadata and resource seal verified before opening companion")
    targets = set(re.findall(r'"([^"\n]*\/[^"\n]*\.app)"', src))
    check(targets == {"/System/Applications/" + name + ".app" for name in
                      ["Calendar", "Calculator", "System Settings", "Utilities/Activity Monitor",
                       "Notes","Reminders","Freeform","QuickTime Player","Preview","TextEdit","Mail","Clock","Shortcuts","Photos"]}
          | {"/Applications/" + item + ".app" for item in ["Safari","Google Chrome","ChatGPT","Telegram"]}
          | {"/System/Library/CoreServices/DiskImageMounter.app"}
          | {"/Applications/" + item + ".app" for item in ["Final Cut Pro","Final Cut Pro Trial","DaVinci Resolve/DaVinci Resolve",
                 "DaVinci Resolve","DaVinci Resolve Studio","DaVinci Resolve/DaVinci Resolve Studio","Figma",
                 "Adobe Premiere Pro","Adobe Premiere",r"\(name)/\(name)",r"\(name)"]},
          "Fixed app targets, signed mounter and bounded editor paths")
    editors = f["Editors.swift"]
    check("for year in (2021...2027).reversed()" in editors
          and 'for title in ["Adobe Premiere Pro","Adobe Premiere"]' in editors
          and "SecStaticCodeCheckValidity(code,flags,requirement)" in editors and ".noNetworkAccess" in editors
          and "editorIDs.contains(id)" in editors and "target.valid,folder.valid" in editors
          and "kSecCodeInfoPList" in editors and "expected.safeDocument" in editors
          and "kSecCodeInfoMainExecutable" in editors and "bound.valid" in editors
          and "LocalNode.at(codeFile)==codeState" in editors and "file.lastPathComponent" in editors
          and "urlsForApplications(toOpen:access.url)" in editors and "verified.valid,ShelfAccess.classify" in editors
          and "alert.runModal() == .alertSecondButtonReturn" in editors and "config.addsToRecentItems=false" in editors
          and "withApplicationAt:verified.url" in editors and "self.fileSession==epoch" in editors,
          "Editor launch policy and explicit document sharing, stale-session and handler checks")
    profile = f["WorkProfiles.swift"]
    only("NSWorkspace.didActivateApplicationNotification", "WorkProfiles.swift", "Foreground change limited to app profiles")
    check("table.enabled && ready && !table.items.isEmpty" in profile
          and "workspace.removeObserver" in profile and "private actor ProfileValidation" in profile
          and "request==self.generation" in profile and "self.table.match(path)==rule" in profile
          and not re.search(r"runningApplications|localizedName|CGWindowList|AXUIElement|UserDefaults.standard", profile),
          "Opt-in foreground rules, serial validation, discard stale decisions")
    sharing = f["Application.swift"]
    check("!model.presenting" in sharing and "model.concealPersonalUI()" in sharing
          and "NSApp.servicesProvider=nil" in sharing and "alert.runModal() == .alertSecondButtonReturn" in sharing
          and "model.leavePresentation()" in sharing and "protectedWindow?.contentView?.isHidden=true" in sharing
          and "button.title=\"\"" in sharing and "defaults?.set(true,forKey:Self.coverKey)" in f["Model.swift"]
          and "deskSheet==nil,!mac.cleaning.active,!work.live.busy" in f["Model.swift"],
          "Screen-sharing latch, blocked capture paths, private window and restore confirmation")
    plan = f["PlanTemplate.swift"]
    check("packet.form == .plan" in plan and "privateNotes:false" in plan and "entry.make(" in plan
          and "static let maxBytes=320*1024" in plan and "static let limit=24" in plan
          and not re.search(r"NSWorkspace|NSAppleScript|launch\(|\.open\(|FileManager|UserDefaults",plan),
          "Bounded library uses inert single plans with no launch or file-access primitives")
    brew = (ROOT / "Tools/brew_plan.py").read_text()
    check("ysklanet.brew.1" in brew and "sys.flags.isolated" in brew and "os.getuid() == os.geteuid() != 0" in brew
          and "sys.stdin.isatty()" in brew and 'plan["kind"] == "Cellar"' in brew
          and "checked_brew() == (prefix, program, baseline)" in brew and "time.monotonic() - stamp <= 120" in brew
          and "match_report(current.get(" in brew and 'object_pairs_hook=exact_object' in brew
          and brew.count("subprocess.run(")==2 and brew.count("subprocess.Popen(")==1
          and "reviewed == live_versions(prefix, program, env, names, plan)" in brew
          and "len(data) <= MAX_REPORT" in brew and "allow_abbrev=False" in brew and '"--dry-run", "--formula", *names' in brew
          and "shell=" not in brew and "brew_plan.py" not in f["BrewIndex.swift"] and "subprocess" not in src,
          "Brew terminal tool separate, offline by default, fixed argv, reviewed formulae with interactive confirmation")
    bridge = (ROOT / "Tools/codex_status.py").read_text()
    check("?mode=ro" in bridge and "set_authorizer" in bridge and "sqlite3.SQLITE_DENY" in bridge
          and "O_NOFOLLOW" in bridge and not re.search(r"import (?:socket|requests|urllib|subprocess)",bridge)
          and "state_5.sqlite" not in src, "External optional bridge is read-only and stays outside the app")


def helper_scope(check):
    f = source_tree(True)
    src = check_common(f, check, "Companion")

    def only(pattern, where, label):
        scope(f, check, label, pattern, set(where.split()))

    only(r"\b(NSPasteboard|NSOpenPanel|NSSavePanel|AVCapture\w*|CommandLine|FileManager|NSFileCoordinator|"
         r"AXObserverCreate|kAXValueAttribute|NSApplicationServices|NSAppleEventManager|SMAppService)\b", "",
         "Companion has no clipboard, user-file manager, incoming URL dispatch, camera, AX value or observer calls")
    only(r"AXUIElementSetAttributeValue\(", "Move.swift", "AX setters confined to window geometry")
    keys = re.findall(r"AXUIElementSetAttributeValue\([^,]+,(\w+)", src)
    check(len(keys) == src.count("AXUIElementSetAttributeValue(") and set(keys) == {"kAXSizeAttribute","kAXPositionAttribute"}
          and "kAXStandardWindowSubrole" in src and "pid == selected.processIdentifier" in src,
          "Only size and position AX writes with owner and standard-window checks")
    only(r"kAXTitleAttribute|AXUIElementPerformAction", "WindowIndex.swift", "Only the window index accesses command menu labels")
    check(src.count("AXUIElementPerformAction(") == 3 and src.count("kAXRaiseAction") == 1
          and src.count("kAXPressAction") == 2 and src.count("kAXMenuItemCmdModifiersAttribute") == 2
          and "WindowIndex.owner(command)==app" in src and "HistoryMenu.supports(app.bundleIdentifier)" in src,
          "Raise and whitelisted zoom and history commands, no keyboard injection")
    check(src.count("AXIsProcessTrustedWithOptions(") == 1 and src.count("mover.showPermissionPrompt()") == 1
          and "AXIsProcessTrusted()" in src, "Explicit permission prompt distinct from trust check")
    only("CGEvent|NSEvent", "WheelEngine.swift WheelOptions.swift HoverDesk.swift MediaLaunch.swift", "Mouse hooks and optional media signal only")
    media = f["MediaLaunch.swift"]
    check(media.count("addGlobalMonitorForEvents(matching:.systemDefined)") == 1 and "NSEvent.removeMonitor" in media
          and "event.subtype.rawValue==8" in media and "raw==((16 << 16) | (10 << 8))" in media
          and "private static let range:TimeInterval=2.0" in media and "media.stop()" in src
          and not re.search("CGEvent|UserDefaults|FileHandle|print\\(",media),
          "Opt-in playback hint is transient, time-bounded and limited to system events")
    check(src.count("CGEvent.tapCreate(") == 1 and src.count("addGlobalMonitorForEvents") == 2
          and "NSEvent.addGlobalMonitorForEvents(matching:.leftMouseDown)" in src
          and "events += [.leftMouseDown,.leftMouseUp]" in src
          and "events += [.otherMouseDown,.otherMouseUp]" in src and "events.append(.scrollWheel)" in src
          and not re.search(r"\.(?:keyDown|keyUp|flagsChanged)\b|\.characters\b|keyCode\b",src),
          "No keyboard event masks or characters in companion")
    check("min(3600,seconds)" in f["WheelEngine.swift"] and "CFMachPortInvalidate" in src
          and "tapDisabledByTimeout" in src and "tapDisabledByUserInput" in src and "wheel.stop()" in src
          and src.count(".post(tap:") == 1 and "CGEvent(scrollWheelEvent2Source:nil" in src and "NSEvent.removeMonitor" in src,
          "Session timeouts, disabled tap cleanup and tagged scroll events only")
    options = f["WheelOptions.swift"]
    check(src.count("event.type = .otherMouse")==3 and "event.flags.subtract(chord.flags)" in options
          and "event.setIntegerValueField(.mouseEventButtonNumber,value:2)" in options
          and "event.location=" not in options and ".post(" not in options and "CGEvent(mouseEventSource:" not in src
          and "chosen.matches(flags)" in src and "pairing.down" in src and "installed.middleChord" in src,
          "Opt-in one-to-one middle-button chord, no synthesized clicks or pointer movement")
    only(r"\b(SCShareableContent|SCStream\w*|SCScreenshotManager|SCContentFilter)\b", "DockGallery.swift",
         "Only Dock gallery accesses on-screen thumbnails")
    gallery = f["DockGallery.swift"]
    check(src.count("CGRequestScreenCaptureAccess()") == 1 and "CGPreflightScreenCaptureAccess()" in gallery
          and "owningApplication?.processID == candidate.processIdentifier" in gallery and "candidates.count==1" in gallery
          and "desktopIndependentWindow:match" in gallery and "images=[:]" in gallery and "config.capturesAudio=false" in gallery
          and "SCRecordingOutput" not in src and "SCStream(" not in src, "Matched PID, one-to-one thumbnail geometry and immediate release")
    only("CATapDescription|AudioHardwareCreateProcessTap|AudioHardwareCreateAggregateDevice", "MixSession.swift",
         "Core Audio tap creation isolated to selected-app mixer")
    check("stereoMixdownOfProcesses:[object]" in src and "!request.isExclusive,request.isPrivate" in src
          and "request.processes == [object]" in src and "kAudioAggregateDeviceIsPrivateKey:true" in src
          and "static let capacity=3" in src and "AudioHardwareDestroyProcessTap" in src
          and "AudioHardwareDestroyAggregateDevice" in src, "Private, non-exclusive, single-process tap, capacity and teardown")
    check("sampleCapacity = 4096" in src and "maxSlice = 2048" in src and "isfinite(value)" in src
          and not re.search(r"\b(fopen|fwrite|write|open|socket|connect)\s*\(",f["MixCore.c"]),
          "Bounded stereo processing without file or network output calls")
    only("IOHIDSetCFTypeParameter", "PointerMode.h", "Only the pointer scaling adapter writes HID settings")
    only("IOCreatePlugInInterfaceForService|SMARTReadData", "DeviceVitalsNVMe.h", "Shared NVMe adapter only")
    only("DADisk|DASession|YSKReadNVMeHealth", "DeviceVitals.swift DeviceVitalsNVMe.h", "Fixed boot drive read-only adapter")
    only(r"DeviceVitals\.readDriveHealth\(", "DriveHealth.swift", "Manual companion SMART action only")
    check("DeviceVitals.read(" not in src and "DeviceVitals.readDriveHealth()" in f["DriveHealth.swift"]
          and 'URL(fileURLWithPath: "/", isDirectory:true)' in f["DeviceVitals.swift"]
          and 'includeSMART:true' in f["DeviceVitals.swift"] and 'guard NSApp.isActive' in f["DriveHealth.swift"]
          and 'self.generation == token' in f["DriveHealth.swift"] and 'drive.clear()' in f["WindowApp.swift"],
          "Manual companion boot-drive check, foreground gating and cleanup")
    only("IOServiceOpen", "PointerMode.h FanReadings.h", "IOKit adapters for pointer scaling and optional tachometer")
    only(r"IOConnectCall\w+|AppleSMC", "FanReadings.h", "SMC structure adapter isolated from UI")
    only(r"planetFanReadings", "FanReadings.h Cooling.swift", "Single caller in cooling desk")
    fan = f["FanReadings.h"]
    keys = "FNum F0Ac F0Mn F0Mx F1Ac F1Mn F1Mx".split()
    check(re.findall(r"request\.operation=(\d+)",fan) == ["9","5"]
          and fan.count("IOConnectCallStructMethod(channel,2,") == 2
          and fan.count("IOServiceOpen(") == fan.count("IOServiceClose(") == 1
          and all("0x"+key.encode().hex()+"u" in fan for key in keys)
          and hashlib.sha256(fan.encode()).hexdigest() == "880045c696f7ef8126feca4efc1308f47cb725dc1428c0d4d91751f92b463b30",
          "Pinned read-only sensor adapter, seven fixed keys, metadata and reads only")
    cooling = f["Cooling.swift"]
    links = f["SettingsLink.swift"]
    only(r"NSWorkspace\.shared\.open\(|x-apple\.systempreferences:", "SettingsLink.swift", "Fixed Apple settings targets only")
    check(links.count("NSWorkspace.shared.open([address]") == 1 and 'URL(string:rawValue)' in links
          and set(re.findall(r'case \w+="([^"]+)"',links)) ==
              ({"x-apple.systempreferences:com.apple."+name+"-Settings.extension" for name in ["Battery","Mouse","Desktop","Sound"]}
               | {"x-apple.systempreferences:com.apple.BluetoothSettings"})
          and '"/System/Applications/System Settings.app"' in links and "ContinuousClock.now<deadline" in cooling
          and "Task.sleep(for:.seconds(3))" in cooling and "NSApp.isActive" in cooling and "cooling.stop()" in src,
          "Pinned System Settings links, active-window sample budget and teardown")
    only(r"CFPreferencesSetValue\(", "MacPreference.swift", "One Dock preference implementation")
    check(src.count("IOHIDSetCFTypeParameter(") == 1 and "kIOHIDUseLinearScalingMouseAccelerationKey" in src
          and "current == expected" in src and src.count("CFPreferencesSetValue(") == 1
          and '"mru-spaces"' in src and "CFPreferencesAppValueIsForced" in src and "read()==expected" in src,
          "Mouse and Spaces writes are explicitly scoped and compare the prior value")
    only(r"IOBluetooth|\.closeConnection\(", "SleepAudio.swift", "Only headset rule uses Bluetooth")
    check("wanted.sameHeadset(choice)" in src and "Self.current()==self" in src and "budget.take()" in src
          and "awaitingWake" in src and "Self.defaultInputIdle()" in src and "desk.headset.wake()" in src
          and "HeadsetOutcome.barrier(output:active,inputIdle:Self.defaultInputIdle())" in src
          and src.count("device.closeConnection()") == 1 and not re.search(r"setPowerState|IOBluetoothDevicePair|\.openConnection\(", src),
          "Bounded sleep rule for one idle headset, no pairing or radio switch")
    check("item.owner.observe(\\.isActive,options:[.new])" in f["AppInspection.swift"]
          and "focus?.invalidate()" in f["AppInspection.swift"] and "current==generation,let pending" in src
          and "NSWorkspace.didActivateApplicationNotification" not in src,
          "Only observe focus of a pending quit target and cancel the matching countdown")
    only("insi_laddr|getifaddrs|freeifaddrs", "TrafficInterface.h", "Local interface match only in transient C adapter")
    check("begin.pbi_start_tvsec != end.pbi_start_tvsec" in f["LocalPorts.h"]
          and "maxSockets = 256" in f["LocalPorts.h"] and "files[2048]" in f["LocalPorts.h"]
          and "maxApps = 48" in f["TrafficMonitor.swift"] and "reader?.cancel()" in f["TrafficMonitor.swift"]
          and "desk.traffic.stop()" in f["WindowApp.swift"] and "traffic.stop()" in f["ConsoleModel.swift"],
          "Foreground-only app network summary with PID recheck, bounded work and explicit teardown")
    only("planetConnectionCounts", "LocalPorts.h TrafficPanel.swift", "Bounded counts for user-selected traffic view")
    only("proc_pidinfo|proc_pidfdinfo", "LocalPorts.h", "Process metadata limited to local PID helper")
    check("info.pbi_uid == getuid()" in src and "info.pbi_ruid == getuid()" in src and "getuid() != 0" in src
          and "TSI_S_LISTEN" in src and "insi_lport" in src and "insi_faddr" not in src and "insi_fport" not in src
          and "capacity>128" in f["LocalPorts.h"] and "AF_INET6" in f["LocalPorts.h"],
          "Current user only, local listeners and counts, no remote addresses or ports")
    only(r"\.forceTerminate\(", "AppInspection.swift", "Single-app escalation only")
    check(src.count(".forceTerminate(") == 1 and "confirmPID==String(intended.id)" in src and "(8..<60)" in src
          and "owner.launchDate==launched" in src and "intended.canQuit" in src
          and "proposal.members==chosen" in src and "chosen.allSatisfy(allowed)" in src and "roster.clear()" in src,
          "Identity checks, timed PID confirmation and separate short-lived group request")
    only(r"DistributedNotificationCenter", "WindowApp.swift", "Lock observation scoped to lifecycle")
    check(src.count("com.apple.screenIsLocked") == 1 and "com.apple.screenIsUnlocked" not in src
          and "NSWorkspace.sessionDidResignActiveNotification" in src and "desk.clear()" in src,
          "No unlock messages, active sessions clear on lock or session change")
