import AVFoundation
import AudioToolbox
import CoreLocation
import UIKit

struct Cue {
    let at: Double // milliseconds since 1970
    let sounds: [String]
    let buzz: Int
}

struct Point {
    let lat, lon, accuracy, time: Double
}

/// Runs a workout without the screen. Everything here happens on the main thread.
///
/// Continuous GPS keeps the app awake while the phone is locked, which is what lets the
/// timer fire and the sounds play. It all stops shortly after the workout's end time, so a
/// forgotten workout can't drain the battery.
final class WorkoutEngine: NSObject, CLLocationManagerDelegate {
    private(set) var session = ""
    private(set) var active = false
    private(set) var points: [Point] = []

    private let gps = CLLocationManager()
    private let speaker = Speaker()
    private var cues: [Cue] = []
    private var endAt = 0.0
    private var timer: DispatchSourceTimer?

    private static var now: Double { Date().timeIntervalSince1970 * 1000 }

    override init() {
        super.init()
        gps.delegate = self
        gps.desiredAccuracy = kCLLocationAccuracyBest
        gps.activityType = .fitness
        gps.distanceFilter = kCLDistanceFilterNone
        gps.pausesLocationUpdatesAutomatically = false
    }

    var auth: String {
        switch gps.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: return "ok"
        case .notDetermined: return "waiting"
        default: return "denied"
        }
    }
    var precise: Bool { gps.accuracyAuthorization == .fullAccuracy }

    func start(session: String, cues: [Cue], endAt: Double) {
        self.session = session
        points = []
        active = true
        UIApplication.shared.isIdleTimerDisabled = true
        if gps.authorizationStatus == .notDetermined { gps.requestWhenInUseAuthorization() }
        startGPS()
        log("start")
        replan(cues: cues, endAt: endAt)
    }

    func replan(cues: [Cue], endAt: Double) {
        guard active else { return }
        self.cues = cues
        self.endAt = endAt
        schedule()
    }

    func stop() {
        guard active else { return }
        active = false
        timer?.cancel()
        timer = nil
        cues = []
        gps.stopUpdatingLocation()
        gps.allowsBackgroundLocationUpdates = false
        UIApplication.shared.isIdleTimerDisabled = false
        log("stop")
    }

    func cue(sounds: [String], buzz: Int) {
        if !sounds.isEmpty { speaker.play(sounds) }
        for i in 0..<max(0, min(buzz, 4)) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55 * Double(i)) {
                AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
            }
        }
    }

    // MARK: Timing

    private func schedule() {
        timer?.cancel()
        timer = nil
        guard active else { return }
        let next = min(cues.first?.at ?? .infinity, endAt + 4000)
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        t.schedule(wallDeadline: .now() + max(0, (next - Self.now) / 1000), leeway: .milliseconds(20))
        t.setEventHandler { [weak self] in
            self?.check()
            self?.schedule()
        }
        t.resume()
        timer = t
    }

    /// Plays whatever is due. Also called on every GPS update, in case the timer was held up.
    private func check() {
        guard active else { return }
        let now = Self.now
        while let c = cues.first, c.at <= now + 5 {
            cues.removeFirst()
            log("cue \(c.sounds.joined(separator: "+")) late=\(Int(now - c.at))ms")
            if now - c.at < 8000 { cue(sounds: c.sounds, buzz: c.buzz) } // too old to be useful otherwise
        }
        // Leaves a few seconds for the last cue to finish.
        if now >= endAt + 4000 { stop() }
    }

    // MARK: GPS

    private func startGPS() {
        guard active, auth == "ok" else { return }
        gps.allowsBackgroundLocationUpdates = true
        gps.showsBackgroundLocationIndicator = true
        gps.startUpdatingLocation()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { startGPS() }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard active else { return }
        for l in locations where l.horizontalAccuracy >= 0 && -l.timestamp.timeIntervalSinceNow < 10 {
            points.append(Point(lat: l.coordinate.latitude, lon: l.coordinate.longitude,
                                accuracy: l.horizontalAccuracy, time: l.timestamp.timeIntervalSince1970 * 1000))
        }
        check()
    }

    // GPS often reports a brief failure before its first fix. It keeps trying on its own.
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    // MARK: Test log, left out of the real app

    private func log(_ text: String) {
        #if DEBUG
        let states = [0: "active", 1: "inactive", 2: "background"]
        let line = "\(Int(Self.now)) \(states[UIApplication.shared.applicationState.rawValue] ?? "?") \(text) points=\(points.count)\n"
        guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let url = dir.appendingPathComponent("workout-log.txt")
        let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        try? (old + line).write(to: url, atomically: true, encoding: .utf8)
        #endif
    }
}

/// Plays cue recordings one after another. Music from other apps gets quieter for a moment
/// and is never paused.
final class Speaker: NSObject, AVAudioPlayerDelegate {
    private var queue: [String] = []
    private var player: AVAudioPlayer?

    func play(_ names: [String]) {
        // A phone call can cut a sound off without telling us it ended.
        if let p = player, !p.isPlaying { player = nil; queue = [] }
        queue += names
        if player == nil { next() }
    }

    private func next() {
        let audio = AVAudioSession.sharedInstance()
        while !queue.isEmpty {
            let name = queue.removeFirst()
            guard let url = Self.url(name) else { continue }
            do {
                try audio.setCategory(.playback, mode: .default, options: [.duckOthers])
                try audio.setActive(true)
                let p = try AVAudioPlayer(contentsOf: url)
                p.delegate = self
                player = p
                if p.play() { return }
            } catch {
                CAPLogError("PaceUp sound \(name): \(error.localizedDescription)")
            }
            player = nil
        }
        // Lets the music come back to full volume.
        try? audio.setActive(false, options: .notifyOthersOnDeactivation)
    }

    private static func url(_ name: String) -> URL? {
        for ext in ["mp3", "wav"] {
            if let u = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "public/sounds") { return u }
        }
        return nil
    }

    private func done(_ p: AVAudioPlayer) {
        DispatchQueue.main.async {
            guard self.player === p else { return }
            self.player = nil
            self.next()
        }
    }

    func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully flag: Bool) { done(p) }
    func audioPlayerDecodeErrorDidOccur(_ p: AVAudioPlayer, error: Error?) { done(p) }
}

private func CAPLogError(_ text: String) { NSLog("%@", text) }
