import Capacitor
import UIKit

/// The bridge between PaceUp's screens (index.html) and the phone.
/// The screens can be frozen by iOS once the phone locks. WorkoutEngine is not, so it does the
/// work that must not stop, and the screens catch up by calling `pull`.
@objc(WorkoutPlugin)
public class WorkoutPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "WorkoutPlugin"
    public let jsName = "Workout"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "start", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "replan", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "stop", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "pull", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "play", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "saveCopy", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "loadCopies", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "shareFile", returnType: CAPPluginReturnPromise)
    ]

    private let engine = WorkoutEngine()

    /// { session, cues: [{ at, sounds, buzz }], endAt } with times in milliseconds since 1970.
    @objc func start(_ call: CAPPluginCall) {
        let session = call.getString("session") ?? ""
        let cues = Self.cues(call), end = call.getDouble("endAt") ?? 0
        DispatchQueue.main.async {
            self.engine.start(session: session, cues: cues, endAt: end)
            call.resolve()
        }
    }

    /// Same as start, but keeps the points recorded so far. Used after Skip, Easier and Harder.
    @objc func replan(_ call: CAPPluginCall) {
        let cues = Self.cues(call), end = call.getDouble("endAt") ?? 0
        DispatchQueue.main.async {
            self.engine.replan(cues: cues, endAt: end)
            call.resolve()
        }
    }

    @objc func stop(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            self.engine.stop()
            call.resolve()
        }
    }

    /// Returns every GPS point after number `after`, so nothing is lost or counted twice.
    @objc func pull(_ call: CAPPluginCall) {
        let after = max(0, call.getInt("after") ?? 0)
        DispatchQueue.main.async {
            let all = self.engine.points
            let fresh = after < all.count ? Array(all[after...]) : []
            call.resolve([
                "session": self.engine.session,
                "active": self.engine.active,
                "auth": self.engine.auth,
                "precise": self.engine.precise,
                "after": after,
                "next": max(after, all.count),
                "points": fresh.map { [$0.lat, $0.lon, $0.accuracy, $0.time] }
            ])
        }
    }

    @objc func play(_ call: CAPPluginCall) {
        let sounds = (call.getArray("sounds") ?? []).compactMap { $0 as? String }
        let buzz = call.getInt("buzz") ?? 0
        DispatchQueue.main.async {
            self.engine.cue(sounds: sounds, buzz: buzz)
            call.resolve()
        }
    }

    // iOS can clear a web page's storage when space is low, so run history is also kept as files.

    private static let copyNames = ["prog", "prefs", "routes"]

    private static func copyURL(_ name: String) throws -> URL {
        let dir = try FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("PaceUp", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(name + ".json")
    }

    @objc func saveCopy(_ call: CAPPluginCall) {
        do {
            for name in Self.copyNames {
                guard let text = call.getString(name) else { continue }
                try Data(text.utf8).write(
                    to: Self.copyURL(name),
                    options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
            call.resolve()
        } catch {
            call.reject("Could not save a copy of your runs", nil, error)
        }
    }

    @objc func loadCopies(_ call: CAPPluginCall) {
        var out: [String: Any] = [:]
        for name in Self.copyNames {
            if let url = try? Self.copyURL(name), let text = try? String(contentsOf: url, encoding: .utf8) {
                out[name] = text
            }
        }
        call.resolve(out)
    }

    /// Opens the share sheet with a small text file, used by Back up.
    @objc func shareFile(_ call: CAPPluginCall) {
        guard let name = call.getString("name"), let text = call.getString("text") else {
            call.reject("Missing file")
            return
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent((name as NSString).lastPathComponent)
        do {
            try Data(text.utf8).write(to: url, options: .atomic)
        } catch {
            call.reject("Could not make the file", nil, error)
            return
        }
        DispatchQueue.main.async {
            guard let host = self.bridge?.viewController else {
                call.reject("No screen to show the share sheet on")
                return
            }
            let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            sheet.popoverPresentationController?.sourceView = host.view
            sheet.completionWithItemsHandler = { _, done, _, _ in
                try? FileManager.default.removeItem(at: url)
                call.resolve(["done": done])
            }
            host.present(sheet, animated: true)
        }
    }

    private static func cues(_ call: CAPPluginCall) -> [Cue] {
        (call.getArray("cues") ?? []).compactMap { item in
            guard let o = item as? [String: Any], let at = (o["at"] as? NSNumber)?.doubleValue else { return nil }
            return Cue(at: at,
                       sounds: (o["sounds"] as? [Any])?.compactMap { $0 as? String } ?? [],
                       buzz: (o["buzz"] as? NSNumber)?.intValue ?? 0)
        }.sorted { $0.at < $1.at }
    }
}
