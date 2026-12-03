import CoreGraphics
import Foundation

@main
enum TestRunner {
    static var failures = 0
    static var passes = 0

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String, file: String = #file, line: Int = #line) {
        if condition() {
            passes += 1
        } else {
            failures += 1
            print("FAIL \(URL(fileURLWithPath: file).lastPathComponent):\(line) \(message)")
        }
    }

    static func expectEqual<T: Equatable>(_ a: T, _ b: T, _ message: String = "", file: String = #file, line: Int = #line) {
        expect(a == b, "\(message) expected \(b), got \(a)", file: file, line: line)
    }

    static func close(_ a: CGFloat, _ b: CGFloat, _ eps: CGFloat = 0.001) -> Bool { abs(a - b) < eps }

    static func main() {
        geometry()
        colors()
        keyCombos()
        filenames()
        history()
        annotations()
        sigV4()
        s3URLs()
        settingsCoding()
        cloudRequests()
        cloudResponses()
        deviceFlow()
        cloudPass()
        cloudSession()
        urlCommands()
        updates()
        agentRequests()
        cliParsing()
        agentSkill()
        skillInstaller()
        commandLineTool()
        rendering()
        shapeFills()
        shadow()
        print("\(passes) passed, \(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }

    static func geometry() {
        expectEqual(Geometry.rect(from: CGPoint(x: 10, y: 10), to: CGPoint(x: 2, y: 4)), CGRect(x: 2, y: 4, width: 8, height: 6), "rect normalizes")
        expectEqual(Geometry.rect(from: .zero, to: CGPoint(x: -5, y: 10), square: true), CGRect(x: -10, y: 0, width: 10, height: 10), "square keeps direction")
        expectEqual(
            Geometry.pixelRect(forViewRect: CGRect(x: 10, y: 20, width: 100, height: 50), viewHeight: 900, scale: 2),
            CGRect(x: 20, y: 1660, width: 200, height: 100), "view rect flips to top-left pixels"
        )
        expectEqual(
            Geometry.pixelRect(forImagePointRect: CGRect(x: -5, y: 10, width: 100, height: 100), scale: 2, imagePixelSize: CGSize(width: 150, height: 150)),
            CGRect(x: 0, y: 20, width: 150, height: 130), "crop clamps to image"
        )
        expectEqual(Geometry.cocoaRect(fromQuartz: CGRect(x: 0, y: 0, width: 100, height: 40), primaryScreenHeight: 1000), CGRect(x: 0, y: 960, width: 100, height: 40), "quartz to cocoa")
        expect(close(Geometry.fitZoom(content: CGSize(width: 2000, height: 1000), viewport: CGSize(width: 1048, height: 800)), 0.5), "fit zoom shrinks")
        expectEqual(Geometry.fitZoom(content: CGSize(width: 100, height: 100), viewport: CGSize(width: 1000, height: 800)), 1, "fit never enlarges")
        let snapped = Geometry.snapAngle(from: .zero, to: CGPoint(x: 10, y: 1))
        expect(close(snapped.y, 0) && close(snapped.x, hypot(10, 1)), "snaps to horizontal")
        expect(close(Geometry.distance(from: CGPoint(x: 5, y: 3), toSegment: .zero, CGPoint(x: 10, y: 0)), 3), "segment distance")
        expect(close(Geometry.distance(from: CGPoint(x: -3, y: 4), toSegment: .zero, CGPoint(x: 10, y: 0)), 5), "segment distance clamps to end")
    }

    static func colors() {
        expectEqual(RGBA(hex: "#14191F")?.hex, "#14191F", "hex roundtrip")
        expectEqual(RGBA(hex: "22d3ee")?.hex, "#22D3EE", "hex without hash")
        expect(RGBA(hex: "#12") == nil, "invalid hex")
        expect(RGBA(hex: "#FFFFFF")!.isLight, "white is light")
        expect(!RGBA(hex: "#0F172A")!.isLight, "navy is dark")
        expectEqual(RGBA(bytes: 255, 0, 128).hex, "#FF0080", "bytes init")
    }

    static func keyCombos() {
        let area = AppSettings.defaultShortcuts[.area]!
        expectEqual(area.displayString, "⇧⌘2", "default area combo")
        expectEqual(KeyCombo(keyCode: 0x00, modifiers: KeyCombo.control | KeyCombo.option).displayString, "⌃⌥A", "modifier order")
        expect(!KeyCombo(keyCode: 0x00, modifiers: KeyCombo.shift).isValidGlobalShortcut, "shift alone is not enough")
        expect(KeyCombo(keyCode: 0x78, modifiers: 0).isValidGlobalShortcut, "bare function key is fine")
        expectEqual(KeyCombo.keyName(0x31), "Space", "space name")
    }

    static func filenames() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let date = Date(timeIntervalSince1970: 1_764_700_245)
        expectEqual(Filename.render(Filename.defaultTemplate, date: date, calendar: cal), "Amazshot 2025-12-02 at 18.30.45", "default template")
        expectEqual(Filename.render("{yyyy}/{MM}:x", date: date, calendar: cal), "2025-12-x", "slashes and colons sanitized")
        expectEqual(Filename.render("   ", date: date, calendar: cal), "Amazshot 2025-12-02 at 18.30.45", "blank falls back")
        expectEqual(Filename.uploadKey(prefix: "/shots/", date: date, random: "abc", calendar: cal), "shots/20251202-183045-abc.png", "upload key")
        expectEqual(Filename.uploadKey(prefix: "", date: date, random: "abc", calendar: cal), "20251202-183045-abc.png", "upload key without prefix")
        let taken: Set<String> = ["/tmp/a.png", "/tmp/a (2).png"]
        let url = Filename.uniqueURL(in: URL(fileURLWithPath: "/tmp"), base: "a", ext: "png") { taken.contains($0.path) }
        expectEqual(url.lastPathComponent, "a (3).png", "unique name")
        expectEqual(Filename.randomID().count, 8, "random id length")
    }

    static func history() {
        var h = History<Int>(limit: 3)
        h.record(1); h.record(2); h.record(3); h.record(4)
        expectEqual(h.undoStack, [2, 3, 4], "history limit")
        expectEqual(h.undo(current: 5), 4, "undo returns previous")
        expectEqual(h.redo(current: 4), 5, "redo returns next")
        h.record(9)
        expect(!h.canRedo, "record clears redo")
        h.record(10)
        h.discardLast()
        expectEqual(h.undoStack.last, 9, "discard drops the newest entry")
        var empty = History<Int>()
        expect(empty.undo(current: 1) == nil, "undo on empty")
    }

    static func annotations() {
        var rect = Annotation(kind: .rectangle, points: [CGPoint(x: 50, y: 50), CGPoint(x: 10, y: 20)], color: .red, lineWidth: 4)
        expectEqual(rect.rect, CGRect(x: 10, y: 20, width: 40, height: 30), "rect from points")
        expect(rect.hitTest(CGPoint(x: 30, y: 30)), "rect hit inside")
        expect(!rect.hitTest(CGPoint(x: 100, y: 100)), "rect miss")
        rect.moveHandle(2, to: CGPoint(x: 80, y: 90))
        expectEqual(rect.rect, CGRect(x: 10, y: 20, width: 70, height: 70), "bottom-right handle keeps top-left")
        rect.translate(dx: 5, dy: -5)
        expectEqual(rect.rect.origin, CGPoint(x: 15, y: 15), "translate")

        var arrow = Annotation(kind: .arrow, points: [.zero, CGPoint(x: 100, y: 0)], color: .red, lineWidth: 4)
        expect(arrow.hitTest(CGPoint(x: 50, y: 3)), "arrow hit near shaft")
        expect(!arrow.hitTest(CGPoint(x: 50, y: 30)), "arrow miss")
        arrow.moveHandle(1, to: CGPoint(x: 0, y: 100))
        expectEqual(arrow.points[1], CGPoint(x: 0, y: 100), "arrow handle moves end")
        expect(Annotation(kind: .arrow, points: [.zero, CGPoint(x: 1, y: 1)], color: .red, lineWidth: 4).isDegenerate, "tiny arrow is degenerate")

        let counter = Annotation(kind: .counter, points: [CGPoint(x: 100, y: 100)], color: .red, lineWidth: 4, number: 3)
        expect(counter.hitTest(CGPoint(x: 105, y: 105)), "counter hit")
        expectEqual(AnnotationList.nextCounterNumber(in: [counter, rect]), 4, "next counter")
        expectEqual(AnnotationList.nextCounterNumber(in: []), 1, "first counter")

        let text = Annotation(kind: .text, points: [CGPoint(x: 10, y: 10)], color: .red, lineWidth: 4, text: "Hello\nworld")
        expect(text.bounds.height > text.fontSize * 2, "two lines are taller than two font sizes")
        expect(text.hitTest(CGPoint(x: 15, y: 15)), "text hit")
        expect(Annotation(kind: .text, points: [.zero], color: .red, lineWidth: 4, text: "  ").isDegenerate, "blank text is degenerate")

        let pencil = Annotation(kind: .pencil, points: [.zero, CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 10)], color: .red, lineWidth: 4)
        expect(pencil.hitTest(CGPoint(x: 11, y: 5)), "pencil hit second segment")

        expectEqual(AnnotationList.topmost(at: CGPoint(x: 100, y: 100), in: [rect, counter])?.kind, .counter, "topmost wins")
        expectEqual(AnnotationList.cropped([counter], to: CGRect(x: 40, y: 50, width: 10, height: 10))[0].points[0], CGPoint(x: 60, y: 50), "crop shifts annotations")
        expectEqual(Tool.forShortcut("A"), .arrow, "tool shortcut case-insensitive")
    }

    static func sigV4() {
        let signer = S3Signer(accessKeyID: "AKIAIOSFODNN7EXAMPLE", secretAccessKey: "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY", region: "us-east-1")
        let date = Date(timeIntervalSince1970: 1_369_353_600)
        let headers = signer.signedHeaders(
            method: "GET",
            url: URL(string: "https://examplebucket.s3.amazonaws.com/test.txt")!,
            headers: ["Range": "bytes=0-9"],
            payloadHash: S3Signer.emptyPayloadHash,
            date: date
        )
        let auth = headers["Authorization"] ?? ""
        expect(auth.contains("Credential=AKIAIOSFODNN7EXAMPLE/20130524/us-east-1/s3/aws4_request"), "credential scope: \(auth)")
        expect(auth.contains("SignedHeaders=host;range;x-amz-content-sha256;x-amz-date"), "signed headers: \(auth)")
        expect(auth.hasSuffix("Signature=f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41"), "AWS GET example signature: \(auth)")
        expectEqual(headers["x-amz-date"], "20130524T000000Z", "amz date")
        expectEqual(S3Signer.encodePath("a b/ç+x.png"), "a%20b/%C3%A7%2Bx.png", "path encoding keeps slashes")
        expectEqual(S3Signer.hostHeader(URL(string: "http://localhost:9000/x")!), "localhost:9000", "host keeps custom port")
        expectEqual(S3Signer.canonicalQuery(URL(string: "https://h/x?b=2&a=1&a=0")!), "a=0&a=1&b=2", "canonical query sorted")
    }

    static func s3URLs() {
        var c = S3Config()
        c.bucket = "shots"
        c.region = "eu-west-1"
        expectEqual(c.objectURL(key: "a/b.png")?.absoluteString, "https://shots.s3.eu-west-1.amazonaws.com/a/b.png", "aws virtual host")
        c.pathStyle = true
        expectEqual(c.objectURL(key: "b.png")?.absoluteString, "https://s3.eu-west-1.amazonaws.com/shots/b.png", "aws path style")
        c.endpoint = "http://127.0.0.1:9000/"
        expectEqual(c.objectURL(key: "b.png")?.absoluteString, "http://127.0.0.1:9000/shots/b.png", "custom endpoint path style")
        c.pathStyle = false
        c.endpoint = "acct.r2.cloudflarestorage.com"
        expectEqual(c.objectURL(key: "b.png")?.absoluteString, "https://shots.acct.r2.cloudflarestorage.com/b.png", "custom endpoint virtual host")
        expectEqual(c.publicURL(key: "b.png")?.absoluteString, c.objectURL(key: "b.png")?.absoluteString, "public url falls back to object url")
        c.publicBaseURL = "cdn.example.com/"
        expectEqual(c.publicURL(key: "x/b.png")?.absoluteString, "https://cdn.example.com/x/b.png", "public base url")
        expect(!S3Config().isComplete, "empty config incomplete")
    }

    static func settingsCoding() {
        var s = AppSettings()
        s.afterCapture = .editor
        s.shortcuts[.delayedArea] = KeyCombo(keyCode: 0x02, modifiers: KeyCombo.command | KeyCombo.option)
        s.s3.bucket = "b"
        s.closeEditorOnCopy = false
        let data = try! JSONEncoder().encode(s)
        let back = try! JSONDecoder().decode(AppSettings.self, from: data)
        expectEqual(back, s, "settings roundtrip")
        let partial = try! JSONDecoder().decode(AppSettings.self, from: Data(#"{"afterCapture":"editor","s3":{"bucket":"x"},"unknown":1}"#.utf8))
        expectEqual(partial.afterCapture, .editor, "partial keeps known key")
        expectEqual(partial.shortcuts, AppSettings.defaultShortcuts, "partial uses default shortcuts")
        expectEqual(partial.closeEditorOnCopy, true, "close editor on copy defaults on")
        expectEqual(partial.s3.region, "us-east-1", "partial s3 default region")
        expectEqual(partial.uploadDestination, .s3, "destination defaults to s3")
        expectEqual(partial.cloudLinkKind, .page, "cloud link defaults to the page")
        expect(partial.cloudAskBeforeReplacing, "asks before replacing the oldest link by default")
        var cloud = AppSettings()
        cloud.uploadDestination = .cloud
        cloud.cloudLinkKind = .image
        cloud.cloudAskBeforeReplacing = false
        expectEqual(try! JSONDecoder().decode(AppSettings.self, from: try! JSONEncoder().encode(cloud)), cloud, "cloud settings roundtrip")
        let raw = String(decoding: try! JSONEncoder().encode(cloud), as: UTF8.self)
        expect(!raw.contains("cloudRetention"), "retention no longer stored")
        let odd = try! JSONDecoder().decode(AppSettings.self, from: Data(#"{"uploadDestination":"ftp","cloudLinkKind":"x","cloudAskBeforeReplacing":"no","s3":{"bucket":"k"}}"#.utf8))
        expectEqual(odd.uploadDestination, .s3, "unknown destination falls back")
        expectEqual(odd.cloudLinkKind, .page, "unknown link kind falls back")
        expect(odd.cloudAskBeforeReplacing, "bad ask flag falls back to asking")
        let old = try! JSONDecoder().decode(AppSettings.self, from: Data(#"{"uploadDestination":"cloud","cloudLinkKind":"image","cloudRetention":"12m","afterCapture":"editor"}"#.utf8))
        expectEqual(old.uploadDestination, .cloud, "old retention settings keep the destination")
        expectEqual(old.cloudLinkKind, .image, "old retention settings keep the link kind")
        expectEqual(old.afterCapture, .editor, "old retention settings keep the rest")
        expect(old.cloudAskBeforeReplacing, "old settings ask before replacing")
        expectEqual(odd.s3.bucket, "k", "bad cloud fields keep s3")
        expect(partial.checkForUpdates, "old settings check for updates")
        expect(!partial.installUpdatesAutomatically, "old settings do not install updates by themselves")
        let badUpdates = try! JSONDecoder().decode(AppSettings.self, from: Data(#"{"checkForUpdates":"yes","installUpdatesAutomatically":3,"afterCapture":"editor"}"#.utf8))
        expect(badUpdates.checkForUpdates && !badUpdates.installUpdatesAutomatically, "bad update fields fall back")
        expectEqual(badUpdates.afterCapture, .editor, "bad update fields keep the rest")
        var updating = AppSettings()
        updating.checkForUpdates = false
        updating.installUpdatesAutomatically = true
        expectEqual(try! JSONDecoder().decode(AppSettings.self, from: try! JSONEncoder().encode(updating)), updating, "update settings roundtrip")
        let bogus = try! JSONDecoder().decode(AppSettings.self, from: Data(#"{"afterCapture":"nope","shortcuts":{"area":{"keyCode":1,"modifiers":256},"ghost":{"keyCode":2,"modifiers":256}}}"#.utf8))
        expectEqual(bogus.afterCapture, .thumbnail, "unknown enum falls back")
        expectEqual(bogus.shortcuts[.area], KeyCombo(keyCode: 1, modifiers: 256), "known shortcut kept")
        expectEqual(Set(bogus.shortcuts.keys), [.area, .uploadLast], "unknown shortcut dropped, upload shortcut added to old settings")
        expectEqual(s.conflictingAction(for: AppSettings.defaultShortcuts[.area]!, excluding: .window), .area, "conflict found")
        expectEqual(CaptureAction.forHotKeyID(CaptureAction.window.hotKeyID), .window, "hotkey id roundtrip")
        expectEqual(CaptureAction.forHotKeyID(CaptureAction.uploadLast.hotKeyID), .uploadLast, "upload hotkey id roundtrip")
        expectEqual(CaptureAction.window.hotKeyID, 3, "existing hotkey ids keep their numbers")

        let upload = KeyCombo(keyCode: 0x20, modifiers: KeyCombo.command | KeyCombo.shift)
        expectEqual(upload.displayString, "⇧⌘U", "upload shortcut label")
        expectEqual(AppSettings.defaultShortcuts[.uploadLast], upload, "upload shortcut default")
        expectEqual(Set(AppSettings.defaultShortcuts.values).count, AppSettings.defaultShortcuts.count, "default shortcuts don't clash")
        expect(upload.isValidGlobalShortcut, "upload shortcut is a valid global shortcut")
        expectEqual(AppSettings().conflictingAction(for: upload, excluding: .area), .uploadLast, "upload shortcut shows up as a conflict")

        let olderSettings = Data(#"{"shortcuts":{"area":{"keyCode":19,"modifiers":768}}}"#.utf8)
        expectEqual(try! JSONDecoder().decode(AppSettings.self, from: olderSettings).shortcuts[.uploadLast], upload, "old settings get the upload shortcut")
        let taken = Data(#"{"shortcuts":{"area":{"keyCode":32,"modifiers":768}}}"#.utf8)
        expectEqual(try! JSONDecoder().decode(AppSettings.self, from: taken).shortcuts[.uploadLast], nil, "upload shortcut skipped when the keys are taken")
        var cleared = AppSettings()
        cleared.shortcuts[.uploadLast] = nil
        let reloaded = try! JSONDecoder().decode(AppSettings.self, from: try! JSONEncoder().encode(cleared))
        expectEqual(reloaded.shortcuts[.uploadLast], nil, "a cleared upload shortcut stays cleared")
        expectEqual(URLCommand.parse(URL(string: "amazshot://capture/uploadlast")!), nil, "links can't trigger an upload")
    }

    static func cloudRequests() {
        expectEqual(CloudAPI().base.absoluteString, "https://api.amazshot.cloud", "default base")
        expectEqual(CloudAPI(override: "  ").base.absoluteString, "https://api.amazshot.cloud", "blank override ignored")
        let api = CloudAPI(override: "http://localhost:8787/")
        expectEqual(api.base.absoluteString, "http://localhost:8787", "override trims slash")
        let start = api.startRequest(name: "Djalma's Mac")
        expectEqual(start.url?.absoluteString, "http://localhost:8787/v1/device/start", "start url")
        expectEqual(start.httpMethod, "POST", "start is POST")
        expectEqual(start.value(forHTTPHeaderField: "Content-Type"), "application/json", "start sends json")
        expectEqual(start.httpBody.map { String(decoding: $0, as: UTF8.self) }, #"{"name":"Djalma's Mac"}"#, "start body")
        let token = api.tokenRequest(deviceCode: "dc1")
        expectEqual(token.url?.absoluteString, "http://localhost:8787/v1/device/token", "token url")
        expectEqual(token.httpBody.map { String(decoding: $0, as: UTF8.self) }, #"{"device_code":"dc1"}"#, "token body")
        let me = api.meRequest(token: "t0k")
        expectEqual(me.url?.absoluteString, "http://localhost:8787/v1/me", "me url")
        expectEqual(me.httpMethod, "GET", "me is GET")
        expectEqual(me.value(forHTTPHeaderField: "Authorization"), "Bearer t0k", "me bearer")
        let upload = api.uploadRequest(token: "t0k", contentType: "image/jpeg")
        expectEqual(upload.url?.absoluteString, "http://localhost:8787/v1/images", "upload url has no retention")
        expectEqual(upload.httpMethod, "POST", "upload is POST")
        expectEqual(upload.value(forHTTPHeaderField: "Content-Type"), "image/jpeg", "upload content type")
        expectEqual(upload.value(forHTTPHeaderField: "Authorization"), "Bearer t0k", "upload bearer")
        expectEqual(CloudAPI().uploadRequest(token: "t", contentType: "image/png").url?.absoluteString, "https://api.amazshot.cloud/v1/images", "default upload url")
        let list = api.linksRequest(token: "t0k")
        expectEqual(list.url?.absoluteString, "http://localhost:8787/v1/images?limit=50", "first page")
        expectEqual(list.httpMethod, "GET", "list is GET")
        expectEqual(list.value(forHTTPHeaderField: "Authorization"), "Bearer t0k", "list bearer")
        expectEqual(api.linksRequest(token: "t", limit: 20, before: "k3x9").url?.absoluteString, "http://localhost:8787/v1/images?limit=20&before=k3x9", "next page")
        let disable = api.linkStateRequest(token: "t", id: "k3x9", disabled: true)
        expectEqual(disable.url?.absoluteString, "http://localhost:8787/v1/images/k3x9/disable", "disable url")
        expectEqual(disable.httpMethod, "POST", "disable is POST")
        expectEqual(api.linkStateRequest(token: "t", id: "k3x9", disabled: false).url?.absoluteString, "http://localhost:8787/v1/images/k3x9/enable", "enable url")
        let delete = api.deleteLinkRequest(token: "t", id: "a/b")
        expectEqual(delete.url?.absoluteString, "http://localhost:8787/v1/images/a%2Fb", "delete escapes the id")
        expectEqual(delete.httpMethod, "DELETE", "delete is DELETE")
        let activation = api.activationStartRequest(email: "d@x.com", deviceName: "Mac", challenge: "ch")
        expectEqual(activation.url?.absoluteString, "http://localhost:8787/v1/activation/start", "activation start url")
        expectEqual(activation.httpBody.map { String(decoding: $0, as: UTF8.self) }, #"{"challenge":"ch","device_name":"Mac","email":"d@x.com"}"#, "activation start body")
        expectEqual(activation.value(forHTTPHeaderField: "Authorization"), nil, "activation start has no bearer")
        expectEqual(api.activationCompleteRequest(activationID: "a1", verifier: "v", token: "t").httpBody.map { String(decoding: $0, as: UTF8.self) },
                    #"{"activation_id":"a1","token":"t","verifier":"v"}"#, "complete with the email token")
        expectEqual(api.activationCompleteRequest(activationID: "a1", verifier: "v", code: "123456").httpBody.map { String(decoding: $0, as: UTF8.self) },
                    #"{"activation_id":"a1","code":"123456","verifier":"v"}"#, "complete with the code")
        let username = api.usernameRequest(token: "t", username: "djalma")
        expectEqual(username.url?.absoluteString, "http://localhost:8787/v1/me/username", "username url")
        expectEqual(username.httpBody.map { String(decoding: $0, as: UTF8.self) }, #"{"username":"djalma"}"#, "username body")
        expectEqual(username.value(forHTTPHeaderField: "Authorization"), "Bearer t", "username bearer")
        let renewal = api.renewalRequest(token: "t", renews: false)
        expectEqual(renewal.url?.absoluteString, "http://localhost:8787/v1/me/renewal", "renewal url")
        expectEqual(renewal.httpMethod, "POST", "renewal is POST")
        expectEqual(renewal.httpBody.map { String(decoding: $0, as: UTF8.self) }, #"{"renews":false}"#, "renewal sends a JSON bool")
        expectEqual(renewal.value(forHTTPHeaderField: "Content-Type"), "application/json", "renewal sends json")
        let session = api.webSessionRequest(token: "t", next: "/billing")
        expectEqual(session.url?.absoluteString, "http://localhost:8787/v1/web-session", "web session url")
        expectEqual(session.httpBody.map { String(decoding: $0, as: UTF8.self) }, #"{"next":"\/billing"}"#, "web session body")
    }

    static func cloudResponses() {
        let startJSON = #"{"device_code":"dc","user_code":"ABCD-EFGH","verification_uri":"https://app.amazshot.cloud/link","verification_uri_complete":"https://app.amazshot.cloud/link?code=ABCD-EFGH","interval":5,"expires_in":600}"#
        let code = try? CloudAPI.decode(CloudDeviceCode.self, status: 200, data: Data(startJSON.utf8))
        expectEqual(code?.userCode, "ABCD-EFGH", "start user code")
        expectEqual(code?.verificationURIComplete, "https://app.amazshot.cloud/link?code=ABCD-EFGH", "start complete uri")
        expectEqual(code?.interval, 5, "start interval")
        let meJSON = #"{"username":"djalma","email":"d@x.com","pass_active":true,"renews":true,"pass_expires_at":"2028-12-03T12:00:00Z","grace_ends_at":null,"active_links":312,"link_limit":500}"#
        let me = try? CloudAPI.decode(CloudAccount.self, status: 200, data: Data(meJSON.utf8))
        expectEqual(me, CloudAccount(username: "djalma", email: "d@x.com", passActive: true, renews: true, passExpiresAt: "2028-12-03T12:00:00Z", activeLinks: 312, linkLimit: 500), "me parsed")
        let fresh = try? CloudAPI.decode(CloudAccount.self, status: 200, data: Data(#"{"username":null,"email":"d@x.com","pass_active":false,"pass_expires_at":null,"grace_ends_at":null,"active_links":0,"link_limit":500}"#.utf8))
        expectEqual(fresh?.username, nil, "no username yet")
        expectEqual(fresh?.renews, false, "renews defaults off")
        expectEqual(fresh?.launcherPerk, false, "launch perk defaults off")
        let supporter = try? CloudAPI.decode(CloudAccount.self, status: 200, data: Data(#"{"username":"d","email":"d@x.com","pass_active":true,"launcher_perk":true}"#.utf8))
        expectEqual(supporter?.launcherPerk, true, "launch perk parsed")
        expectEqual(try? JSONDecoder().decode(CloudAccount.self, from: JSONEncoder().encode(supporter!)), supporter, "launch perk survives the cache")
        expectEqual((try? CloudAPI.decode(CloudAccount.self, status: 200, data: Data(#"{"username":"d","launcher_perk":"yes"}"#.utf8)))?.launcherPerk, false, "bad launch perk falls back")
        let cached = try? JSONDecoder().decode(CloudAccount.self, from: Data(#"{"username":"djalma","email":"d@x.com","credits":995,"dashboard":"https://app.amazshot.cloud"}"#.utf8))
        expectEqual(cached, CloudAccount(username: "djalma", email: "d@x.com"), "old cached account still decodes")
        expectEqual(try? JSONDecoder().decode(CloudAccount.self, from: JSONEncoder().encode(me!)), me, "account cache roundtrip")
        expectEqual(try? JSONDecoder().decode(CloudAccount.self, from: Data(#"{"username":"  ","link_limit":0,"active_links":-3}"#.utf8)),
                    CloudAccount(username: nil), "blank username and bad counts fall back")
        let imageJSON = #"{"id":"k3x9","url":"https://djalma.amazshot.cloud/k3x9","image_url":"https://djalma.amazshot.cloud/k3x9.png","active_links":500,"link_limit":500,"replaced":{"id":"old1","url":"https://djalma.amazshot.cloud/old1"}}"#
        let image = try? CloudAPI.decode(CloudImage.self, status: 201, data: Data(imageJSON.utf8))
        expectEqual(image?.link(.page)?.absoluteString, "https://djalma.amazshot.cloud/k3x9", "page link")
        expectEqual(image?.link(.image)?.absoluteString, "https://djalma.amazshot.cloud/k3x9.png", "image link")
        expectEqual(image?.replaced, CloudReplaced(id: "old1", url: "https://djalma.amazshot.cloud/old1"), "replaced link")
        expectEqual(image?.activeLinks, 500, "active links after upload")
        let plain = try? CloudAPI.decode(CloudImage.self, status: 201, data: Data(#"{"id":"a","url":"u","image_url":"i","active_links":3,"link_limit":500,"replaced":null}"#.utf8))
        expectEqual(plain?.replaced, nil, "nothing replaced")
        let pageJSON = #"{"images":[{"id":"b","url":"https://d.amazshot.cloud/b","image_url":"https://d.amazshot.cloud/b.png","created_at":"2026-12-03T10:00:00.250Z","disabled":true,"bytes":2048},{"id":"a","url":"https://d.amazshot.cloud/a","image_url":"https://d.amazshot.cloud/a.png","created_at":"2026-12-02T10:00:00Z","disabled":false,"bytes":10}],"next":"a"}"#
        let page = try? CloudAPI.decode(CloudLinkPage.self, status: 200, data: Data(pageJSON.utf8))
        expectEqual(page?.images.map(\.id), ["b", "a"], "page keeps order")
        expectEqual(page?.images.first?.disabled, true, "disabled flag")
        expectEqual(page?.next, "a", "next cursor")
        expectEqual(page?.images.first?.createdDate, Date(timeIntervalSince1970: 1_796_292_000.25), "fractional created_at")
        expectEqual(page?.images.last?.createdDate, Date(timeIntervalSince1970: 1_796_205_600), "plain created_at")
        expectEqual((try? CloudAPI.decode(CloudLinkPage.self, status: 200, data: Data(#"{"images":[],"next":null}"#.utf8)))?.next, nil, "last page")
        expectEqual(try? CloudAPI.decode(CloudLinkState.self, status: 200, data: Data(#"{"id":"b","disabled":false}"#.utf8)), CloudLinkState(id: "b", disabled: false), "link state")
        let done = try? CloudAPI.decode(CloudActivationResult.self, status: 200, data: Data(#"{"api_token":"tok","me":{"username":null,"email":"d@x.com","pass_active":false,"active_links":0,"link_limit":500}}"#.utf8))
        expectEqual(done?.apiToken, "tok", "activation token")
        expectEqual(done?.me.email, "d@x.com", "activation account")
        expectEqual(try? CloudAPI.decode(CloudActivation.self, status: 200, data: Data(#"{"activation_id":"a1","expires_in":900}"#.utf8)), CloudActivation(activationID: "a1", expiresIn: 900), "activation start")
        expectEqual((try? CloudAPI.decode(CloudWebSession.self, status: 200, data: Data(#"{"url":"https://app.amazshot.cloud/s/x"}"#.utf8)))?.url, "https://app.amazshot.cloud/s/x", "web session")
        func error(_ status: Int, _ body: String) -> CloudError? {
            do { _ = try CloudAPI.decode(CloudImage.self, status: status, data: Data(body.utf8)); return nil } catch { return error as? CloudError }
        }
        expectEqual(error(401, #"{"error":"bad token"}"#), .unauthorized("bad token"), "401 maps")
        expectEqual(error(400, #"{"error":"bad"}"#), .badRequest("bad"), "400 maps")
        expectEqual(error(402, #"{"error":"no pass"}"#), .noPass("no pass"), "402 maps")
        expectEqual(error(403, #"{"error":"no username"}"#), .noUsername("no username"), "403 maps")
        expectEqual(error(404, "{}"), .notFound(""), "404 maps")
        expectEqual(error(409, #"{"error":"taken"}"#), .conflict("taken"), "409 maps")
        expectEqual(error(413, #"{"error":"too big"}"#), .tooLarge("too big"), "413 maps")
        expectEqual(error(415, #"{"error":"type"}"#), .unsupportedType("type"), "415 maps")
        expectEqual(error(500, "oops"), .server(500, ""), "non-json error keeps status")
        expectEqual(error(201, "{}"), .badResponse, "missing fields is a bad response")
        expectEqual(CloudError.noPass("no pass").localizedDescription, "no pass", "server message shown")
        expectEqual(CloudError.noPass("").localizedDescription, "Your Amazshot Cloud pass is not active.", "no pass fallback")
        expect(CloudError.server(502, "").localizedDescription.contains("502"), "empty message falls back to status")
        expectEqual(CloudAPI.errorMessage(Data(#"{"error":" slow_down "}"#.utf8)), "slow_down", "error message trimmed")
    }

    static func cloudSession() {
        let revoked = CloudError.from(status: 401, data: Data(#"{"error":"signed_out","message":"Amazshot Cloud was activated on another computer."}"#.utf8))
        expect(CloudSession.signsOut(revoked), "401 signs this Mac out")
        expect(CloudSession.signsOut(CloudError.unauthorized("")), "any 401 signs out")
        expect(!CloudSession.signsOut(CloudError.noPass("")), "402 keeps the Mac signed in")
        expect(!CloudSession.signsOut(URLError(.notConnectedToInternet)), "offline keeps the Mac signed in")
        expect(CloudSession.signsOut(status: 401) && !CloudSession.signsOut(status: 403), "status check")
        expectEqual(CloudError.unauthorized("").localizedDescription, CloudSession.signedOutNotice, "signed-out text by default")
        let now = CloudDate.parse("2026-12-03T12:00:00Z")!
        expect(CloudSession.shouldCheck(lastCheck: nil, now: now), "check without a previous check")
        expect(!CloudSession.shouldCheck(lastCheck: now.addingTimeInterval(-599), now: now), "no check within 10 min")
        expect(CloudSession.shouldCheck(lastCheck: now.addingTimeInterval(-600), now: now), "check after 10 min")
        expect(CloudSession.shouldCheck(lastCheck: now.addingTimeInterval(60), now: now), "check when the clock went back")
        expectEqual(CloudSession.bearerToken(CloudAPI().meRequest(token: "tok-1")), "tok-1", "token read back from a request")
        expectEqual(CloudSession.bearerToken(CloudAPI().pricingRequest()), nil, "public request has no token")
    }

    static func cloudPass() {
        let utc = TimeZone(identifier: "UTC")!
        let now = CloudDate.parse("2026-12-03T12:00:00Z")!
        var account = CloudAccount(username: "djalma", passActive: true, renews: true, passExpiresAt: "2028-12-03T12:00:00Z", activeLinks: 312)
        expectEqual(CloudPassStatus(account, now: now).title(timeZone: utc), "Active until 3 Dec 2028", "active pass")
        expectEqual(CloudOffer.renewalPrice(account), nil, "no renewal price without the server")
        account.renewalPriceCents = 1200
        expectEqual(CloudPassStatus(account, now: now).renewal(price: CloudOffer.renewalPrice(account), timeZone: utc), "Renews on 3 Dec 2028 for US$12", "renewing pass")
        account.renewalPriceCents = 1950
        expectEqual(CloudOffer.renewalPrice(account), "US$19.50", "renewal price with cents")
        expectEqual(CloudOffer.renewalPrice(account, currency: "EUR"), "EUR 19.50", "renewal price in the pricing currency")
        account.renewalPriceCents = nil
        expectEqual(CloudPassStatus(account, now: now).renewal(price: nil, timeZone: utc), "Renews on 3 Dec 2028", "renewal without a price")
        account.renews = false
        expectEqual(CloudPassStatus(account, now: now).renewal(price: "US$12", timeZone: utc), "Ends on 3 Dec 2028 — links deleted 30 days later", "auto-renew off")
        expect(CloudPassStatus(account, now: now).isActive, "pass without renewal still active")
        expectEqual(CloudPassStatus(CloudAccount(username: "d"), now: now).renewal(price: "US$12"), nil, "no renewal line without a pass")
        let ended = CloudAccount(username: "djalma", passActive: false, passExpiresAt: "2026-11-30T00:00:00Z", graceEndsAt: "2026-12-30T00:00:00Z")
        expectEqual(CloudPassStatus(ended, now: now).title(timeZone: utc), "Ended — links deleted on 30 Dec 2026", "grace period")
        expectEqual(CloudPassStatus(ended, now: CloudDate.parse("2027-01-01T00:00:00Z")!), .none, "grace over")
        expectEqual(CloudPassStatus(CloudAccount(username: nil), now: now).title(), "No pass", "never paid")
        expectEqual(CloudPassStatus(CloudAccount(username: "d", passActive: true), now: now).title(), "Active", "active without a date")
        expectEqual(CloudLimits.usage(CloudAccount(username: "d", activeLinks: 312, linkLimit: 500)), "312 of 500 links", "usage line")

        let launch = CloudOffer.current(nil, now: now)
        expectEqual(launch.headline, "US$0.50/month", "bundled launch headline")
        expectEqual(launch.summary, "US$0.50/month · billed US$12 every 2 years", "launch summary")
        expectEqual(launch.regularPrice, "US$19", "regular price struck through")
        expectEqual(launch.note, "Launch price until March 31, 2027", "launch note")
        expectEqual(launch.linkLimit, 100, "bundled link limit")
        let lastMinute = CloudOffer.current(nil, now: CloudDate.parse("2027-03-31T23:59:58Z")!)
        expectEqual(lastMinute.regularPrice, "US$19", "launch lasts through March 31")
        let afterLaunch = CloudOffer.current(nil, now: CloudDate.parse("2027-04-01T00:00:00Z")!)
        expectEqual(afterLaunch.regularPrice, nil, "no strike-through once the bundled launch date passed")
        expectEqual(afterLaunch.note, nil, "no launch line once the bundled launch date passed")
        expectEqual(afterLaunch.headline, "US$0.50/month", "bundled price stays until the server says otherwise")

        let served = try? CloudAPI.decode(CloudPricing.self, status: 200, data: Data(#"{"currency":"USD","price_cents":1900,"regular_price_cents":1900,"monthly_cents":79,"launch":false,"launch_ends_at":null,"interval_months":24,"link_limit":250}"#.utf8))
        expect(served != nil, "pricing parsed")
        let regular = CloudOffer(served!, now: now)
        expectEqual(regular.summary, "US$0.79/month · billed US$19 every 2 years", "regular summary")
        expectEqual(regular.regularPrice, nil, "no strike-through when launch is false")
        expectEqual(regular.note, nil, "no launch line when launch is false")
        expectEqual(regular.linkLimit, 250, "served link limit")
        let yearly = CloudOffer(CloudPricing(currency: "EUR", priceCents: 1000, launch: true, intervalMonths: 12), now: now)
        expectEqual(yearly.summary, "EUR 10 every year", "no monthly price, other currency, no end date")
        expectEqual(yearly.regularPrice, nil, "no regular price to strike")
        expectEqual(CloudMoney.interval(months: 6), "every 6 months", "odd interval")
        let sparse = try? CloudAPI.decode(CloudPricing.self, status: 200, data: Data(#"{"price_cents":1200,"interval_months":0,"link_limit":-1,"launch":"yes"}"#.utf8))
        expectEqual(sparse, CloudPricing(priceCents: 1200), "tolerant pricing defaults")
        expect((try? CloudAPI.decode(CloudPricing.self, status: 200, data: Data(#"{"price_cents":0}"#.utf8))) == nil, "zero price rejected")
        expect((try? CloudAPI.decode(CloudPricing.self, status: 200, data: Data(#"{"currency":"USD"}"#.utf8))) == nil, "missing price rejected")
        expectEqual(try? JSONDecoder().decode(CloudPricing.self, from: JSONEncoder().encode(served!)), served, "pricing survives the cache")
        expect(CloudPricing.needsRefresh(fetchedAt: nil, now: now), "refresh without a cache")
        expect(!CloudPricing.needsRefresh(fetchedAt: now.addingTimeInterval(-5 * 3600), now: now), "fresh cache kept")
        expect(CloudPricing.needsRefresh(fetchedAt: now.addingTimeInterval(-6 * 3600), now: now), "6 h old cache refreshed")
        expect(CloudPricing.needsRefresh(fetchedAt: now.addingTimeInterval(3600), now: now), "cache from the future refreshed")
        expectEqual(CloudAPI().pricingRequest().url?.absoluteString, "https://api.amazshot.cloud/v1/pricing", "pricing request")
        expectEqual(CloudAPI().pricingRequest().value(forHTTPHeaderField: "Authorization"), nil, "pricing is public")

        func decide(_ links: Int, uploads: Int = 1, ask: Bool = true, shown: Bool = false, active: Bool = true, user: String? = "d") -> CloudUploadDecision {
            CloudLimits.decide(CloudAccount(username: user, passActive: active, activeLinks: links, linkLimit: 500), uploads: uploads, askBeforeReplacing: ask, nearLimitNoticeShown: shown)
        }
        expectEqual(decide(10), .upload(nearLimitNotice: false), "plenty of room")
        expectEqual(decide(448), .upload(nearLimitNotice: false), "449th upload stays quiet")
        expectEqual(decide(449), .upload(nearLimitNotice: true), "450th upload warns")
        expectEqual(decide(470, shown: true), .upload(nearLimitNotice: false), "warns once")
        expectEqual(decide(499), .upload(nearLimitNotice: true), "500th upload fits")
        expectEqual(decide(500), .confirmReplace(count: 1), "501st upload asks")
        expectEqual(decide(500, ask: false), .upload(nearLimitNotice: false), "don't ask again")
        expectEqual(decide(498, uploads: 5), .confirmReplace(count: 3), "batch replaces the overflow")
        expectEqual(decide(500, uploads: 3), .confirmReplace(count: 3), "batch at the limit replaces each")
        expectEqual(decide(10, active: false), .noPass, "no pass")
        expectEqual(decide(10, active: false, user: nil), .noUsername, "username first")
        expectEqual(CloudLimits.nearLimitThreshold(500), 450, "90 percent of 500")
        expectEqual(CloudLimits.nearLimitThreshold(100), 90, "90 percent of 100")
        expectEqual(CloudLimits.decide(CloudAccount(username: "d", passActive: true, activeLinks: 89, linkLimit: 100), askBeforeReplacing: true, nearLimitNoticeShown: false),
                    .upload(nearLimitNotice: true), "90th of 100 warns")
        expectEqual(CloudLimits.decide(CloudAccount(username: "d", passActive: true, activeLinks: 100, linkLimit: 100), askBeforeReplacing: true, nearLimitNoticeShown: false),
                    .confirmReplace(count: 1), "101st of 100 asks")
        expectEqual(CloudAccount(username: "d").linkLimit, 100, "new accounts default to 100 links")
        expectEqual(CloudLimits.nearLimitThreshold(7), 7, "threshold rounds up")
        expect(CloudLimits.isNearLimit(CloudAccount(username: "d", activeLinks: 450, linkLimit: 500)), "450 is near")
        expect(!CloudLimits.isNearLimit(CloudAccount(username: "d", activeLinks: 449, linkLimit: 500)), "449 is not near")

        let known = CloudPKCE(verifier: "dBjftJeZ4CVP-mJrUzWPF9RJ8yUyx9e-8XcUhs0NYB0")
        expectEqual(known.challenge, "7_aows-DK7I_Vfd1JYg4ldfV3bK_3-uvWo1itbvm5PQ", "challenge is base64url SHA-256 of the verifier")
        let random = CloudPKCE.random()
        expectEqual(random.verifier.count, 43, "32 random bytes make 43 characters")
        expect(!random.verifier.contains("=") && !random.verifier.contains("+") && !random.verifier.contains("/"), "verifier is base64url")
        expect(CloudPKCE.random().verifier != random.verifier, "verifiers differ")
        expectEqual(CloudPKCE.base64URL(Data([0xfb, 0xff])), "-_8", "base64url alphabet")

        expectEqual(CloudActivationInput.code(" 123 456 "), "123456", "code with spaces")
        expectEqual(CloudActivationInput.code("123-456"), "123456", "code with a dash")
        expectEqual(CloudActivationInput.code("12345"), nil, "short code")
        expectEqual(CloudActivationInput.code("12345a6"), nil, "letters rejected")
        expectEqual(CloudActivationInput.code("١٢٣٤٥٦"), nil, "only ASCII digits")
        expectEqual(CloudActivationInput.email("  d@x.com "), "d@x.com", "email trimmed")
        expectEqual(CloudActivationInput.email("d@x"), nil, "email needs a domain")
        expectEqual(CloudActivationInput.email("d x@y.com"), nil, "email has no spaces")
        expectEqual(CloudActivationInput.email("@y.com"), nil, "email needs a name")
        expectEqual(CloudActivationInput.username(" Djalma "), "djalma", "username lowercased")
        let sent = Date(timeIntervalSince1970: 0)
        expect(!CloudActivationInput.canResend(sentAt: sent, now: sent.addingTimeInterval(29)), "resend waits 30 s")
        expect(CloudActivationInput.canResend(sentAt: sent, now: sent.addingTimeInterval(30)), "resend after 30 s")
    }

    static func deviceFlow() {
        func poll(_ status: Int, _ body: String) -> DevicePoll { DevicePoll.from(status: status, data: Data(body.utf8)) }
        expectEqual(poll(400, #"{"error":"authorization_pending"}"#), .pending, "pending")
        expectEqual(poll(400, #"{"error":"slow_down"}"#), .slowDown, "slow down")
        expectEqual(poll(400, #"{"error":"expired_token"}"#), .expired, "expired")
        expectEqual(poll(400, #"{"error":"access_denied"}"#), .denied, "denied")
        expectEqual(poll(200, #"{"access_token":"tok","username":"djalma"}"#), .approved(CloudToken(accessToken: "tok", username: "djalma")), "approved")
        expectEqual(poll(500, #"{"error":"database down"}"#), .failed("database down"), "other error keeps message")
        expectEqual(poll(200, "{}"), .failed(CloudError.badResponse.localizedDescription), "approved without token fails")

        let code = try! JSONDecoder().decode(CloudDeviceCode.self, from: Data(#"{"device_code":"d","user_code":"U","verification_uri":"v","verification_uri_complete":"vc","interval":5,"expires_in":20}"#.utf8))
        let t0 = Date(timeIntervalSince1970: 1_000)
        var flow = DeviceFlow(code, now: t0)
        expectEqual(flow.next(.pending, now: t0), .wait(5), "pending waits the interval")
        expectEqual(flow.next(.slowDown, now: t0), .wait(10), "slow down adds 5 s")
        expectEqual(flow.next(.pending, now: t0), .wait(10), "slow down sticks")
        expectEqual(flow.next(.pending, now: t0.addingTimeInterval(15)), .fail(DeviceFlow.expiredMessage), "stops past the expiry")
        expectEqual(flow.next(.expired, now: t0), .fail(DeviceFlow.expiredMessage), "expired fails")
        expectEqual(flow.next(.denied, now: t0), .fail(DeviceFlow.deniedMessage), "denied fails")
        expectEqual(flow.next(.approved(CloudToken(accessToken: "a", username: "u")), now: t0), .done(CloudToken(accessToken: "a", username: "u")), "approved finishes")
    }

    static func urlCommands() {
        expectEqual(URLCommand.parse(URL(string: "amazshot://capture/area")!), .capture(.area), "capture area")
        expectEqual(URLCommand.parse(URL(string: "amazshot://grab/fullscreen")!), .capture(.fullscreen), "grab alias")
        expectEqual(URLCommand.parse(URL(string: "amazshot://capture/delayed/5")!), .delayed(seconds: 5), "delayed seconds")
        expectEqual(URLCommand.parse(URL(string: "amazshot://capture/delayed")!), .capture(.delayedArea), "delayed default")
        expectEqual(URLCommand.parse(URL(string: "amazshot://open/clipboard")!), .openClipboard, "open clipboard")
        expectEqual(URLCommand.parse(URL(string: "amazshot://settings")!), .settings, "settings")
        expectEqual(URLCommand.parse(URL(string: "amazshot://cloud/activate?id=a1&t=Tok_9")!), .cloudActivate(id: "a1", token: "Tok_9"), "cloud activation link")
        expectEqual(URLCommand.parse(URL(string: "amazshot://cloud/activate?id=a1")!), nil, "activation needs a token")
        expectEqual(URLCommand.parse(URL(string: "amazshot://cloud/activate?id=&t=x")!), nil, "activation needs an id")
        expectEqual(URLCommand.parse(URL(string: "amazshot://cloud/other?id=a&t=x")!), nil, "unknown cloud path")
        expectEqual(URLCommand.parse(URL(string: "amazshot://setup")!), .setup, "permission setup")
        expectEqual(URLCommand.parse(URL(string: "amazshot://update")!), .checkForUpdates, "check for updates")
        expectEqual(URLCommand.parse(URL(string: "amazshot://updates/check")!), .checkForUpdates, "check for updates alias")
        expect(URLCommand.parse(URL(string: "amazshot://update/now")!) == nil, "unknown update action")
        expect(URLCommand.parse(URL(string: "other://capture/area")!) == nil, "wrong scheme")
        expect(URLCommand.parse(URL(string: "amazshot://capture/nope")!) == nil, "unknown capture")
    }

    static func updates() {
        expectEqual(SemVer("v1.4.0"), SemVer(major: 1, minor: 4, patch: 0), "tag with v")
        expectEqual(SemVer("1.5"), SemVer(major: 1, minor: 5, patch: 0), "missing patch is zero")
        expectEqual(SemVer("2"), SemVer(major: 2, minor: 0, patch: 0), "major only")
        expectEqual(SemVer("V2.0.1-beta.1"), SemVer(major: 2, minor: 0, patch: 1), "suffix dropped")
        expect(SemVer("") == nil && SemVer("v") == nil && SemVer("1..2") == nil && SemVer("1.2.3.4") == nil && SemVer("a.b") == nil && SemVer("1.-2") == nil, "bad versions rejected")
        expect(SemVer("1.10.0")! > SemVer("1.9.9")!, "numeric, not text, compare")
        expect(SemVer("2.0.0")! > SemVer("1.99.99")!, "major wins")
        expect(SemVer("1.4.1")! > SemVer("1.4.0")!, "patch bump")
        expect(!(SemVer("1.4.0")! < SemVer("v1.4")!), "equal versions")
        expectEqual(SemVer("v1.5.0")!.description, "1.5.0", "description")

        let json = #"""
        {"tag_name":"v1.5.0","html_url":"https://github.com/djalmaaraujo/amaz-shot/releases/tag/v1.5.0","draft":false,"prerelease":false,
         "assets":[{"name":"Amazshot.dmg","browser_download_url":"https://example.com/Amazshot.dmg","size":1},
                   {"name":"Amazshot.app.zip","browser_download_url":"https://example.com/Amazshot.app.zip","size":2}],"body":"x"}
        """#
        let release = try! Updates.parse(Data(json.utf8))
        expectEqual(release.tagName, "v1.5.0", "tag parsed")
        expectEqual(release.assetURL(named: "Amazshot.app.zip")?.absoluteString, "https://example.com/Amazshot.app.zip", "asset by name")
        expect(release.assetURL(named: "Amazshot.zip") == nil, "missing asset")
        let update = Updates.available(in: release, current: "1.4.0")
        expectEqual(update?.version, SemVer("1.5.0"), "newer release found")
        expectEqual(update?.download.absoluteString, "https://example.com/Amazshot.app.zip", "update downloads the zip")
        expectEqual(update?.page.absoluteString, "https://github.com/djalmaaraujo/amaz-shot/releases/tag/v1.5.0", "update page")
        expect(Updates.available(in: release, current: "1.5.0") == nil, "same version is not an update")
        expect(Updates.available(in: release, current: "1.6") == nil, "older release is not an update")
        expect(Updates.available(in: release, current: "dev") == nil, "unknown current version never updates")
        let noZip = GitHubRelease(tagName: "v9.0.0", htmlURL: "https://x", assets: [.init(name: "Amazshot.dmg", browserDownloadURL: "https://x/d")])
        expect(Updates.available(in: noZip, current: "1.0.0") == nil, "release without the zip is skipped")
        let pre = GitHubRelease(tagName: "v9.0.0", htmlURL: "https://x", prerelease: true, assets: release.assets)
        expect(Updates.available(in: pre, current: "1.0.0") == nil, "prerelease skipped")
        let minimal = try! Updates.parse(Data(#"{"tag_name":"v2.0.0"}"#.utf8))
        expect(minimal.assets.isEmpty && !minimal.draft, "minimal release parses")
        expectEqual(minimal.page.absoluteString, Updates.releasesPage, "missing page falls back")
        expect((try? Updates.parse(Data(#"{"message":"Not Found"}"#.utf8))) == nil, "API error is not a release")

        expectEqual(Updates.apiURL(override: nil).absoluteString, Updates.defaultAPI, "default API")
        expectEqual(Updates.apiURL(override: "  ").absoluteString, Updates.defaultAPI, "blank override ignored")
        expectEqual(Updates.apiURL(override: "http://127.0.0.1:8000/latest.json").absoluteString, "http://127.0.0.1:8000/latest.json", "override used")

        let now = Date(timeIntervalSince1970: 1_000_000)
        expect(Updates.isDue(lastCheck: nil, now: now), "never checked is due")
        expect(!Updates.isDue(lastCheck: now.addingTimeInterval(-3600), now: now), "checked an hour ago")
        expect(Updates.isDue(lastCheck: now.addingTimeInterval(-Updates.checkInterval), now: now), "a day later is due")
        expect(Updates.isDue(lastCheck: now.addingTimeInterval(3600), now: now), "clock moved back is due")

        let swap = Updates.swapArguments(pid: 42, old: "/Applications/Amaz shot.app", new: "/tmp/x/Amazshot.app", backup: "/tmp/b.app")
        expectEqual(swap.first, "-c", "swap runs a script")
        expectEqual(Array(swap.suffix(4)), ["42", "/Applications/Amaz shot.app", "/tmp/x/Amazshot.app", "/tmp/b.app"], "paths passed as arguments")
        expect(!swap[1].contains("Amaz shot"), "paths never inside the script")
        expectEqual(Updates.relaunchArguments(pid: 7, app: "/A.app").suffix(2), ["7", "/A.app"], "relaunch arguments")
        expect(runSwapScript(), "swap script replaces the bundle and restores it when the new one is missing")
    }

    static func runSwapScript() -> Bool {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("amazshot-swap-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        let old = dir.appendingPathComponent("Old App.app")
        let new = dir.appendingPathComponent("new/Amazshot.app")
        let backup = dir.appendingPathComponent("previous.app")
        try? fm.createDirectory(at: new, withIntermediateDirectories: true)
        try? fm.createDirectory(at: old, withIntermediateDirectories: true)
        try? Data("new".utf8).write(to: new.appendingPathComponent("marker"))
        try? Data("old".utf8).write(to: old.appendingPathComponent("marker"))
        guard runSwap(old: old, new: new, backup: backup) else { return false }
        let marker = try? String(contentsOf: old.appendingPathComponent("marker"), encoding: .utf8)
        let swapped = marker == "new" && !fm.fileExists(atPath: new.path) && !fm.fileExists(atPath: backup.path)
            && fm.fileExists(atPath: old.path + ".opened")
        try? fm.removeItem(atPath: old.path + ".opened")
        guard runSwap(old: old, new: dir.appendingPathComponent("missing.app"), backup: backup) else { return false }
        let kept = try? String(contentsOf: old.appendingPathComponent("marker"), encoding: .utf8)
        return swapped && kept == "new" && !fm.fileExists(atPath: backup.path) && fm.fileExists(atPath: old.path + ".opened")
    }

    static func runSwap(old: URL, new: URL, backup: URL) -> Bool {
        let script = Updates.swapScript.replacingOccurrences(of: #"open "$old""#, with: #"echo "$old" > "$old.opened""#)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "test", "999999", old.path, new.path, backup.path]
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return true
    }

    static func rendering() {
        let ctx = CGContext(data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
        let base = ctx.makeImage()!
        let highlight = Annotation(kind: .rectangle, points: [CGPoint(x: 2, y: 2), CGPoint(x: 18, y: 8)], color: RGBA(hex: "#0000FF")!, lineWidth: 2)
        let out = Renderer.export(image: base, scale: 2, annotations: [highlight])!
        expectEqual(out.width, 40, "export keeps pixel width")
        expectEqual(out.height, 20, "export keeps pixel height")
        let pixel = samplePixel(out, x: 4, y: 10)
        expect(pixel.b > 200 && pixel.r < 80, "left border of rect lands at the top-left in pixels (got \(pixel))")
        let untouched = samplePixel(out, x: 39, y: 19)
        expect(untouched.r > 240 && untouched.g > 240, "far corner stays white")
        expect(Renderer.pixelated(base, scale: 2) != nil, "pixelate works")
        let stripes = CGContext(data: nil, width: 80, height: 80, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for x in 0..<80 {
            let v = CGFloat(x) / 80
            stripes.setFillColor(CGColor(srgbRed: v, green: v, blue: v, alpha: 1))
            stripes.fill(CGRect(x: x, y: 0, width: 1, height: 80))
        }
        let blurred = Renderer.export(image: stripes.makeImage()!, scale: 2, annotations: [
            Annotation(kind: .blur, points: [.zero, CGPoint(x: 40, y: 40)], color: .red, lineWidth: 4)
        ])!
        let a = samplePixel(blurred, x: 1, y: 2), b = samplePixel(blurred, x: 18, y: 2)
        expect(a == b, "a 10 pt block at 2x spans 20 px (got \(a) vs \(b))")
    }

    static func shadow() {
        let ctx = CGContext(data: nil, width: 100, height: 60, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 60))
        let out = Renderer.addingShadow(to: ctx.makeImage()!, scale: 2)!
        expectEqual(out.width, 260, "shadow pads 40 pt each side at 2x")
        expectEqual(out.height, 220, "shadow pads height")
        let center = samplePixel(out, x: 130, y: 110)
        expect(center.r > 250 && center.g < 5, "window pixels stay untouched")
        expectEqual(alpha(out, x: 0, y: 0), 0, "far corner stays transparent")
        expect(alpha(out, x: 130, y: 175) > 40, "shadow falls below the window")
    }

    static func agentRequests() {
        var request = AgentRequest(action: .captureWindow)
        request.token = "abc"
        request.key = String(repeating: "k", count: 40)
        request.output = "/tmp/a b+c.png"
        request.app = "Google Chrome"
        request.shadow = true
        request.copy = true
        expectEqual(AgentRequest(url: request.url), request, "window request survives the URL round trip")
        var rect = AgentRequest(action: .captureRect)
        rect.rect = CGRect(x: 10, y: 20.5, width: 300, height: 200)
        rect.displayID = 7
        expectEqual(AgentRequest(url: rect.url), rect, "rect request survives the URL round trip")
        expectEqual(rect.url.host, "agent", "agent host")
        expect(AgentRequest(url: URL(string: "amazshot://agent/nope?token=x")!) == nil, "unknown action")
        expect(AgentRequest(url: URL(string: "amazshot://capture/area")!) == nil, "not an agent url")
        expectEqual(URLCommand.parse(rect.url), .agent(rect), "URLCommand routes agent urls")
        expectEqual(AgentRequest.parseRect("1, 2,3,4"), CGRect(x: 1, y: 2, width: 3, height: 4), "rect with spaces")
        expect(AgentRequest.parseRect("1,2,0,4") == nil, "zero width rect")
        expect(AgentRequest.parseRect("1,2,3") == nil, "short rect")
        let reply = AgentReply(token: "t", path: "/tmp/x.png", link: "https://x/y.png")
        expectEqual(AgentReply(userInfo: reply.userInfo), reply, "reply round trip")
        let replacing = AgentReply(token: "t", link: "https://d.amazshot.cloud/new", notice: "Replaced your oldest link: https://d.amazshot.cloud/old")
        expectEqual(AgentReply(userInfo: replacing.userInfo), replacing, "notice round trip")
        expectEqual(replacing.output, "https://d.amazshot.cloud/new", "notice stays out of the printed link")
        expectEqual(AgentReply.replacedNotice(url: "https://d.amazshot.cloud/old", linkLimit: 100), "Note: this upload replaced your oldest link (https://d.amazshot.cloud/old) to stay within your 100-link limit. It stops working within an hour.", "replaced notice")
        expectEqual(reply.output, "/tmp/x.png\nhttps://x/y.png", "reply output lines")
        expect(AgentReply(userInfo: ["path": "x"]) == nil, "reply needs a token")
        let key = String(repeating: "aB3", count: 12)
        expect(AgentKey.matches(key, key), "same key matches")
        expect(!AgentKey.matches(String(key.dropLast()) + "x", key), "different key fails")
        expect(!AgentKey.matches("", key), "missing key fails")
        expect(!AgentKey.matches("short", "short"), "a weak expected key never matches")
        expect(!AgentKey.isValid("abc/def" + key), "key must be alphanumeric")
    }

    static func cliParsing() {
        func request(_ args: [String]) -> AgentRequest? {
            if case let .success(.request(r)) = CLI.parse(args) { return r }
            return nil
        }
        func fails(_ args: [String]) -> Bool {
            if case .failure = CLI.parse(args) { return true }
            return false
        }
        expectEqual(CLI.parse([]), .success(.help), "no args shows help")
        expectEqual(CLI.parse(["--version"]), .success(.version), "version flag")
        expectEqual(request(["capture", "screen"])?.action, .captureScreen, "capture screen")
        expectEqual(request(["capture", "screen", "--display", "3"])?.displayID, 3, "display id")
        let window = request(["capture", "window", "--app", "Safari", "--shadow", "-o", "out.png", "--copy"])
        expectEqual(window?.app, "Safari", "window app")
        expect(window?.shadow == true && window?.copy == true, "window flags")
        expectEqual(window?.output, "out.png", "output path")
        expectEqual(request(["capture", "window", "--id", "42"])?.windowID, 42, "window id")
        expectEqual(request(["capture", "rect", "0,0,800,600"])?.rect, CGRect(x: 0, y: 0, width: 800, height: 600), "rect")
        expectEqual(request(["capture", "area"])?.action, .captureArea, "area")
        expect(request(["capture", "area"])?.isInteractive == true, "area waits for a person")
        expectEqual(request(["edit", "a.png"])?.input, "a.png", "edit file")
        expect(request(["upload", "a.png", "--copy"])?.copy == true, "upload copy")
        expectEqual(request(["windows"])?.action, .windows, "windows")
        expectEqual(CLI.parse(["skill", "install"]), .success(.installSkill(.everyAgent)), "skill install")
        expectEqual(CLI.parse(["skill", "install", "--dir", "/x"]), .success(.installSkill(.directory("/x"))), "skill install dir")
        expectEqual(CLI.parse(["skill", "install", "--project"]), .success(.installSkill(.project)), "skill install project")
        expect({ if case .failure = CLI.parse(["skill", "install", "--nope"]) { return true }; return false }(), "skill install rejects unknown options")
        let home = "/Users/me"
        let bare = SkillTargets.resolve(.everyAgent, home: home, cwd: "/w") { _ in false }
        expectEqual(bare.map(\.path), ["/Users/me/.agents/skills", "/Users/me/.claude/skills"], "standard and Claude folders always")
        let all = SkillTargets.resolve(.everyAgent, home: home, cwd: "/w") { _ in true }
        for folder in [".config/opencode/skills", ".gemini/skills", ".copilot/skills", ".codex/skills", ".cursor/skills", ".codeium/windsurf/skills"] {
            expect(all.contains { $0.path == "/Users/me/" + folder }, "installs for \(folder) when that agent is present")
        }
        expectEqual(Set(all.map(\.path)).count, all.count, "no folder twice")
        expectEqual(SkillTargets.resolve(.project, home: home, cwd: "/w") { _ in false }.map(\.path), ["/w/.agents/skills", "/w/.claude/skills"], "project folders")
        expectEqual(SkillTargets.resolve(.directory("/x"), home: home, cwd: "/w") { _ in false }.map(\.path), ["/x"], "explicit folder")
        expectEqual(CLI.parse(["skill", "print"]), .success(.printSkill), "skill print")
        expect(fails(["capture"]), "capture needs a target")
        expect(fails(["capture", "rect"]), "rect needs a spec")
        expect(fails(["capture", "screen", "--app", "x"]), "--app only for windows")
        expect(fails(["capture", "window", "--id", "abc"]), "window id must be a number")
        expect(fails(["capture", "screen", "-o"]), "output needs a value")
        expect(fails(["edit"]), "edit needs a file")
        expect(fails(["edit", "a", "b"]), "edit takes one file")
        expect(fails(["bogus"]), "unknown command")
    }

    static func skillInstaller() {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("amazshot-skill-\(UUID().uuidString)").path
        defer { try? FileManager.default.removeItem(atPath: home) }
        try? FileManager.default.createDirectory(atPath: home + "/.gemini", withIntermediateDirectories: true)
        let results = SkillInstaller.install(.everyAgent, home: home, cwd: "/")
        expectEqual(results.map(\.target.agent), ["Agent Skills standard", "Claude Code", "Gemini CLI"], "installs for found agents")
        expect(results.allSatisfy { $0.error == nil }, "every install succeeds")
        let written = try? String(contentsOfFile: home + "/.gemini/skills/amazshot/SKILL.md", encoding: .utf8)
        expectEqual(written, AgentSkill.markdown + "\n", "writes the skill file")
        let blocked = SkillInstaller.install(.directory("/dev/null/nope"), home: home, cwd: "/")
        expect(blocked.first?.error != nil, "reports a folder it can't write")
    }

    static func commandLineTool() {
        let exe = "/Applications/Amazshot.app/Contents/MacOS/Amazshot"
        expect(CommandLineTool.isOurs(linkTarget: exe, executable: exe), "same path is ours")
        expect(!CommandLineTool.isOurs(linkTarget: "/opt/other/amazshot", executable: exe), "other target isn't ours")
        expect(!CommandLineTool.isOurs(linkTarget: nil, executable: exe), "missing link isn't ours")
        expectEqual(CommandLineTool.shellQuoted("/A b/it's"), "'/A b/it'\\''s'", "quotes for the shell")
        expectEqual(CommandLineTool.installScript(executable: exe), "mkdir -p /usr/local/bin && ln -sf '\(exe)' /usr/local/bin/amazshot", "install script")
        expectEqual(CommandLineTool.agentCommand(onPath: true, executable: exe), "amazshot skill install", "short command when on PATH")
        expectEqual(CommandLineTool.agentCommand(onPath: false, executable: exe), "'\(exe)' skill install", "full path otherwise")
    }

    static func agentSkill() {
        let md = AgentSkill.markdown
        expect(md.hasPrefix("---\nname: amazshot\ndescription: "), "skill starts with frontmatter")
        for action in ["capture screen", "capture window", "capture rect", "capture area", "windows", "edit", "pin", "upload"] {
            expect(md.contains("amazshot \(action)"), "skill documents \(action)")
        }
    }

    static func shapeFills() {
        let base = { () -> CGImage in
            let ctx = CGContext(data: nil, width: 120, height: 120, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: 120, height: 120))
            return ctx.makeImage()!
        }()
        func render(_ kind: AnnotationKind, _ fill: ShapeFill) -> CGImage {
            var a = Annotation(kind: kind, points: [CGPoint(x: 10, y: 10), CGPoint(x: 110, y: 110)], color: RGBA(hex: "#0000FF")!, lineWidth: 4)
            a.fill = fill
            return Renderer.export(image: base, scale: 1, annotations: [a])!
        }
        func blueness(_ image: CGImage, _ x: Int, _ y: Int) -> Int {
            let p = samplePixel(image, x: x, y: y)
            return p.b - p.r
        }
        expect(blueness(render(.rectangle, .outline), 60, 60) < 5, "outline leaves the inside clear")
        expect(blueness(render(.rectangle, .solid), 60, 60) > 240, "solid fills the inside")
        let tint = blueness(render(.rectangle, .tint), 60, 60)
        expect(tint > 30 && tint < 140, "tint fills the inside lightly (got \(tint))")
        expect(blueness(render(.oval, .solid), 60, 60) > 240, "solid oval fills the center")
        expect(blueness(render(.oval, .solid), 14, 14) < 5, "solid oval leaves the corners clear")
        let hatch = render(.rectangle, .hatch)
        let inside = (20..<100).map { blueness(hatch, $0, 60) }
        expect(inside.contains { $0 > 150 } && inside.contains { $0 < 20 }, "hatch has stripes and gaps")
        expect(ShapeFill.outline.next == .tint && ShapeFill.solid.next == .outline, "fill cycles")
        expect(AnnotationKind.rectangle.supportsFill && AnnotationKind.oval.supportsFill && !AnnotationKind.arrow.supportsFill, "only boxes and ovals fill")
        expectEqual(Tool.forShortcut("i"), .picker, "I picks colors")
        expect(Tool.picker.annotationKind == nil, "the picker draws nothing")
    }

    static func alpha(_ image: CGImage, x: Int, y: Int) -> Int {
        var data = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
        return Int(data[3])
    }

    static func samplePixel(_ image: CGImage, x: Int, y: Int) -> (r: Int, g: Int, b: Int) {
        var data = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
        return (Int(data[0]), Int(data[1]), Int(data[2]))
    }
}
