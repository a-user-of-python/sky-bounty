import Foundation

// Sky Bounty — settings + save state, ported 1:1 from the web build
// (v2.9.1): SET defaults, freshState, sanitizeSettings,
// sanitizeSaveData, applySaveData migrations, and the base64 save
// codes (saveCode / parseSaveCode). Save JSON is the same payload as
// the web schema v2, so web save codes import here and vice versa.

// MARK: - Flexible decoding helpers
//
// Web saves are JSON written by JS, and older/corrupt saves may carry
// numbers as strings, bools as 0/1, or miss newer keys entirely. These
// helpers mirror the JS parseFloat / !! coercions in sanitizeSaveData
// and sanitizeSettings instead of failing the whole decode.

private func flexDouble<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K, _ def: Double) -> Double {
    if let v = try? c.decode(Double.self, forKey: key) { return v }
    if let s = try? c.decode(String.self, forKey: key), let v = Double(s) { return v }
    return def
}

private func flexInt<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K, _ def: Int) -> Int {
    if let v = try? c.decode(Int.self, forKey: key) { return v }
    let d = flexDouble(c, key, Double(def))
    return d.isFinite ? Int(d.rounded()) : def
}

private func flexBool<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K, _ def: Bool) -> Bool {
    if let v = try? c.decode(Bool.self, forKey: key) { return v }
    if let v = try? c.decode(Double.self, forKey: key) { return v != 0 }
    if let s = try? c.decode(String.self, forKey: key) { return s == "true" || s == "1" }
    return def
}

private func flexString<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K, _ def: String) -> String {
    if let v = try? c.decode(String.self, forKey: key) { return v }
    // JS coerces e.g. fpsCap/hudScale with String(...): 60 -> "60".
    if let v = try? c.decode(Double.self, forKey: key) {
        return v == v.rounded() && abs(v) < 1e15 ? String(Int(v)) : String(v)
    }
    return def
}

private func flexBoolDict<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> [String: Bool] {
    if let v = try? c.decode([String: Bool].self, forKey: key) { return v }
    if let v = try? c.decode([String: Double].self, forKey: key) { return v.mapValues { $0 != 0 } }
    return [:]
}

private func flexIntDict<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> [String: Int] {
    if let v = try? c.decode([String: Int].self, forKey: key) { return v }
    if let v = try? c.decode([String: Double].self, forKey: key) {
        return v.mapValues { $0.isFinite ? Int($0.rounded()) : 0 }
    }
    if let v = try? c.decode([String: String].self, forKey: key) {
        return v.mapValues { Int(Double($0)?.rounded() ?? 0) }
    }
    return [:]
}

private func flexDoubleDict<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> [String: Double] {
    if let v = try? c.decode([String: Double].self, forKey: key) { return v }
    if let v = try? c.decode([String: String].self, forKey: key) {
        return v.compactMapValues { Double($0) }
    }
    return [:]
}

/// Decodes to nil for non-string elements (JS eliteTitles filter).
private struct LossyString: Decodable {
    var value: String?
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        value = try? c.decode(String.self)
    }
}

// MARK: - Settings (JS SET)

struct Settings: Codable, Equatable {
    var quality: String = "auto"
    var deviceTier: String = "auto"
    var difficulty: String = "normal"
    var aiScale: Double = 50
    var peacefulFree: Bool = false
    var realism: [String: String] = Settings.defaultRealism
    var touchSens: Double = 1
    var padSens: Double = 1
    var invertY: Bool = false
    var fpsCap: String = "auto"
    var muted: Bool = false
    var autoLevel: Bool = true
    var music: Bool = true
    var aimAssist: Double = 0.6
    var rumble: Bool = true
    var padDeadzone: Double = 0.12
    var controlUi: String = "auto"
    var touchControls: String = "auto"
    var padPrompts: String = "auto"
    var hudScale: String = "auto"
    var hudOpacity: String = "100"
    var controlHintShown: Bool = false
    var hullRegen: Bool = false
    var fpsOverlay: Bool = true
    var fpsDiag291: Bool = true
    var gunCooldown: Bool = true
    /// Not in JS SET defaults; sanitizeSettings adds/clamps it (0-3),
    /// so web save codes carry it. Kept for round-trip fidelity.
    var perfTuneStep: Int = 0

    static let defaultRealism: [String: String] = [
        "stall": "auto", "gloc": "auto", "energy": "auto",
        "missiles": "auto", "damage": "auto", "assist": "auto",
    ]
    /// JS DIFF_PRESETS.
    static let diffPresets: [String: Double] = [
        "easy": 25, "normal": 50, "hard": 75, "ace": 100,
    ]

    init(quality: String = "auto", deviceTier: String = "auto",
         difficulty: String = "normal", aiScale: Double = 50,
         peacefulFree: Bool = false,
         realism: [String: String] = Settings.defaultRealism,
         touchSens: Double = 1, padSens: Double = 1, invertY: Bool = false,
         fpsCap: String = "auto", muted: Bool = false, autoLevel: Bool = true,
         music: Bool = true, aimAssist: Double = 0.6, rumble: Bool = true,
         padDeadzone: Double = 0.12, controlUi: String = "auto",
         touchControls: String = "auto", padPrompts: String = "auto",
         hudScale: String = "auto", hudOpacity: String = "100",
         controlHintShown: Bool = false, hullRegen: Bool = false,
         fpsOverlay: Bool = true, fpsDiag291: Bool = true,
         gunCooldown: Bool = true, perfTuneStep: Int = 0) {
        self.quality = quality
        self.deviceTier = deviceTier
        self.difficulty = difficulty
        self.aiScale = aiScale
        self.peacefulFree = peacefulFree
        self.realism = realism
        self.touchSens = touchSens
        self.padSens = padSens
        self.invertY = invertY
        self.fpsCap = fpsCap
        self.muted = muted
        self.autoLevel = autoLevel
        self.music = music
        self.aimAssist = aimAssist
        self.rumble = rumble
        self.padDeadzone = padDeadzone
        self.controlUi = controlUi
        self.touchControls = touchControls
        self.padPrompts = padPrompts
        self.hudScale = hudScale
        self.hudOpacity = hudOpacity
        self.controlHintShown = controlHintShown
        self.hullRegen = hullRegen
        self.fpsOverlay = fpsOverlay
        self.fpsDiag291 = fpsDiag291
        self.gunCooldown = gunCooldown
        self.perfTuneStep = perfTuneStep
    }

    enum CodingKeys: String, CodingKey {
        case quality, deviceTier, difficulty, aiScale, peacefulFree, realism
        case touchSens, padSens, invertY, fpsCap, muted, autoLevel, music
        case aimAssist, rumble, padDeadzone, controlUi, touchControls
        case padPrompts, hudScale, hudOpacity, controlHintShown, hullRegen
        case fpsOverlay, fpsDiag291, gunCooldown, perfTuneStep
    }

    /// Missing keys fill from SET defaults (web save compat: v1 saves
    /// and pre-toggle saves). Range/enum validation is sanitize's job,
    /// exactly as JS splits applySaveData -> sanitizeSettings.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        quality = flexString(c, .quality, "auto")
        deviceTier = flexString(c, .deviceTier, "auto")
        difficulty = flexString(c, .difficulty, "normal")
        // applySaveData: aiScale missing -> difficulty preset.
        aiScale = flexDouble(c, .aiScale, Settings.diffPresets[difficulty] ?? 50)
        peacefulFree = flexBool(c, .peacefulFree, false)
        var mergedRealism = Settings.defaultRealism
        if let saved = try? c.decode([String: String].self, forKey: .realism) {
            for (k, v) in saved { mergedRealism[k] = v }
        }
        realism = mergedRealism
        touchSens = flexDouble(c, .touchSens, 1)
        padSens = flexDouble(c, .padSens, 1)
        invertY = flexBool(c, .invertY, false)
        fpsCap = flexString(c, .fpsCap, "auto")
        muted = flexBool(c, .muted, false)
        autoLevel = flexBool(c, .autoLevel, true)
        music = flexBool(c, .music, true)
        aimAssist = flexDouble(c, .aimAssist, 0.6)
        rumble = flexBool(c, .rumble, true)
        padDeadzone = flexDouble(c, .padDeadzone, 0.12)
        controlUi = flexString(c, .controlUi, "auto")
        touchControls = flexString(c, .touchControls, "auto")
        padPrompts = flexString(c, .padPrompts, "auto")
        hudScale = flexString(c, .hudScale, "auto")
        hudOpacity = flexString(c, .hudOpacity, "100")
        controlHintShown = flexBool(c, .controlHintShown, false)
        // Pre-toggle saves have no hullRegen key and land on Off.
        hullRegen = flexBool(c, .hullRegen, false)
        fpsOverlay = flexBool(c, .fpsOverlay, true)
        // v2.9.1 migration (applySaveData): a save written before the
        // diagnostic flag existed gets the FPS counter turned ON once.
        // Detect that here (flag absent but overlay key present) so
        // sanitize can apply the same one-time force-on as the web.
        if c.contains(.fpsDiag291) {
            fpsDiag291 = flexBool(c, .fpsDiag291, true)
        } else {
            fpsDiag291 = !c.contains(.fpsOverlay)
        }
        gunCooldown = flexBool(c, .gunCooldown, true)
        perfTuneStep = flexInt(c, .perfTuneStep, 0)
    }
}

// MARK: - Save state (JS freshState / schema v2)

struct SaveState: Codable, Equatable {
    struct Stats: Codable, Equatable {
        var shots: Int = 0
        var hits: Int = 0
        var flightTime: Double = 0

        init(shots: Int = 0, hits: Int = 0, flightTime: Double = 0) {
            self.shots = shots
            self.hits = hits
            self.flightTime = flightTime
        }

        enum CodingKeys: String, CodingKey { case shots, hits, flightTime }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            shots = flexInt(c, .shots, 0)
            hits = flexInt(c, .hits, 0)
            flightTime = flexDouble(c, .flightTime, 0)
        }
    }

    var schema: Int = 2
    var cash: Double
    var owned: [String: Bool]
    var jet: String
    var upgrades: [String: Int]
    var missionsDone: [String: Bool]
    var stars: [String: Int]
    var bestTimes: [String: Double]
    var bountiesClaimed: [String: Bool]
    var bountyConditions: [String: Bool]
    var trackedBounty: String?
    var eliteTitles: [String]
    var kills: Int
    var xp: Double
    var skin: String
    var dailyDone: String?
    var bestWave: Int
    var bestScore: Int
    var ngPlus: Bool
    var stats: Stats
    var settings: Settings

    init(schema: Int = 2,
         cash: Double = DataTables.economy.startingCash,
         owned: [String: Bool] = ["kestrel": true],
         jet: String = "kestrel",
         upgrades: [String: Int] = ["engine": 0, "armor": 0, "missiles": 0,
                                     "cannon": 0, "radar": 0, "flares": 0],
         missionsDone: [String: Bool] = [:],
         stars: [String: Int] = [:],
         bestTimes: [String: Double] = [:],
         bountiesClaimed: [String: Bool] = [:],
         bountyConditions: [String: Bool] = [:],
         trackedBounty: String? = nil,
         eliteTitles: [String] = [],
         kills: Int = 0,
         xp: Double = 0,
         skin: String = "factory",
         dailyDone: String? = nil,
         bestWave: Int = 0,
         bestScore: Int = 0,
         ngPlus: Bool = false,
         stats: Stats = Stats(),
         settings: Settings = Settings()) {
        self.schema = schema
        self.cash = cash
        self.owned = owned
        self.jet = jet
        self.upgrades = upgrades
        self.missionsDone = missionsDone
        self.stars = stars
        self.bestTimes = bestTimes
        self.bountiesClaimed = bountiesClaimed
        self.bountyConditions = bountyConditions
        self.trackedBounty = trackedBounty
        self.eliteTitles = eliteTitles
        self.kills = kills
        self.xp = xp
        self.skin = skin
        self.dailyDone = dailyDone
        self.bestWave = bestWave
        self.bestScore = bestScore
        self.ngPlus = ngPlus
        self.stats = stats
        self.settings = settings
    }

    /// JS freshState(): starting cash (750), Kestrel owned/selected,
    /// all upgrades level 0, default settings.
    static func fresh() -> SaveState { SaveState() }

    enum CodingKeys: String, CodingKey {
        case schema, cash, owned, jet, upgrades, missionsDone, stars
        case bestTimes, bountiesClaimed, bountyConditions, trackedBounty
        case eliteTitles, kills, xp, skin, dailyDone, bestWave, bestScore
        case ngPlus, stats, settings
    }

    /// Missing keys fill from freshState (schema v1 -> v2 migration:
    /// owned jets/upgrades/cash are grandfathered exactly as saved).
    /// Validation/clamping happens in SaveManager.sanitize, as in JS.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schema = flexInt(c, .schema, 2)
        cash = flexDouble(c, .cash, DataTables.economy.startingCash)
        owned = flexBoolDict(c, .owned)
        jet = flexString(c, .jet, "kestrel")
        upgrades = flexIntDict(c, .upgrades)
        missionsDone = flexBoolDict(c, .missionsDone)
        stars = flexIntDict(c, .stars)
        bestTimes = flexDoubleDict(c, .bestTimes)
        bountiesClaimed = flexBoolDict(c, .bountiesClaimed)
        bountyConditions = flexBoolDict(c, .bountyConditions)
        trackedBounty = try? c.decode(String.self, forKey: .trackedBounty)
        if let titles = try? c.decode([LossyString].self, forKey: .eliteTitles) {
            eliteTitles = titles.compactMap { $0.value }
        } else {
            eliteTitles = []
        }
        kills = flexInt(c, .kills, 0)
        xp = flexDouble(c, .xp, 0)
        skin = flexString(c, .skin, "factory")
        dailyDone = try? c.decode(String.self, forKey: .dailyDone)
        bestWave = flexInt(c, .bestWave, 0)
        bestScore = flexInt(c, .bestScore, 0)
        ngPlus = flexBool(c, .ngPlus, false)
        stats = (try? c.decode(Stats.self, forKey: .stats)) ?? Stats()
        settings = (try? c.decode(Settings.self, forKey: .settings)) ?? Settings()
    }
}

// MARK: - Save manager

enum SaveManager {
    /// Application Support/SkyBounty/save.json
    static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("SkyBounty", isDirectory: true)
            .appendingPathComponent("save.json")
    }

    /// Load + sanitize; any failure (missing/corrupt file) falls back
    /// to a fresh state, like the web autosave load.
    static func load() -> SaveState {
        guard let data = try? Data(contentsOf: fileURL) else { return .fresh() }
        if let state = try? JSONDecoder().decode(SaveState.self, from: data) {
            return sanitize(state)
        }
        // Tolerate the web autosave wrapper {v, savedAt, code}.
        struct Wrapper: Decodable { var code: String? }
        if let wrapped = try? JSONDecoder().decode(Wrapper.self, from: data),
           let code = wrapped.code, let state = importCode(code) {
            return state
        }
        return .fresh()
    }

    /// Atomic write: encode to a temp file in the same directory,
    /// then replace the save file with it.
    static func save(_ s: SaveState) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(s) else { return }
        let url = fileURL
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let tmp = dir.appendingPathComponent("save.json.tmp-\(UUID().uuidString)")
        do {
            try data.write(to: tmp)
            if FileManager.default.fileExists(atPath: url.path) {
                _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
            } else {
                try FileManager.default.moveItem(at: tmp, to: url)
            }
        } catch {
            try? FileManager.default.removeItem(at: tmp)
            // Last resort: Foundation's own atomic write.
            try? data.write(to: url, options: [.atomic])
        }
    }

    /// JS saveCode(): btoa(unescape(encodeURIComponent(JSON))) is
    /// exactly base64 of the JSON's UTF-8 bytes.
    static func exportCode(_ s: SaveState) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(s) else { return "" }
        return data.base64EncodedString()
    }

    /// JS parseSaveCode + applySaveData: base64 -> UTF-8 JSON ->
    /// decode with defaults -> sanitize. Nil on any failure.
    static func importCode(_ code: String) -> SaveState? {
        // atob ignores ASCII whitespace; pasted codes may be wrapped.
        let cleaned = code.filter { !$0.isWhitespace }
        guard !cleaned.isEmpty,
              let data = Data(base64Encoded: cleaned),
              let state = try? JSONDecoder().decode(SaveState.self, from: data)
        else { return nil }
        return sanitize(state)
    }

    /// JS sanitizeSaveData + the applySaveData settings migrations.
    /// A corrupted value self-heals without wiping cash, jets or
    /// progress; owned jets/upgrades/cash are grandfathered.
    static func sanitize(_ s: SaveState) -> SaveState {
        var d = s
        func num(_ v: Double, _ def: Double, _ lo: Double, _ hi: Double) -> Double {
            v.isFinite ? max(lo, min(hi, v)) : def
        }
        d.cash = num(d.cash, DataTables.economy.startingCash, 0, 1e9).rounded()
        d.xp = num(d.xp, 0, 0, 1e9).rounded()
        d.kills = Int(num(Double(d.kills), 0, 0, 1e7).rounded())
        d.bestWave = Int(num(Double(d.bestWave), 0, 0, 1e5).rounded())
        d.bestScore = Int(num(Double(d.bestScore), 0, 0, 1e9).rounded())
        // ngPlus is already Bool (JS: !!d.ngPlus at decode).
        var owned: [String: Bool] = ["kestrel": true]
        for j in DataTables.JETS where d.owned[j.id] == true { owned[j.id] = true }
        d.owned = owned
        if d.owned[d.jet] != true { d.jet = "kestrel" }
        var upgrades: [String: Int] = [:]
        for u in DataTables.UPGRADES {
            // JS upgLevel: round, clamp 0-5, non-finite -> 0.
            let v = Double(d.upgrades[u.id] ?? 0)
            upgrades[u.id] = v.isFinite ? max(0, min(5, Int(v.rounded()))) : 0
        }
        d.upgrades = upgrades
        // missionsDone / bountiesClaimed / bountyConditions are
        // already [String: Bool] (JS only checks they are objects).
        d.stars = d.stars.mapValues { Int(num(Double($0), 0, 0, 3).rounded()) }
        d.bestTimes = d.bestTimes.compactMapValues { v in
            let clamped = num(v, 0, 0, 1e6)
            return clamped > 0 ? clamped : nil
        }
        // eliteTitles already filtered to strings at decode.
        if let tracked = d.trackedBounty, DataTables.bountyById(tracked) == nil {
            d.trackedBounty = nil
        }
        // skin: JS only checks it is a string (decode default covers).
        d.stats = SaveState.Stats(
            shots: Int(num(Double(d.stats.shots), 0, 0, 1e9).rounded()),
            hits: Int(num(Double(d.stats.hits), 0, 0, 1e9).rounded()),
            flightTime: num(d.stats.flightTime, 0, 0, 1e9))
        d.settings = sanitizeSettings(d.settings)
        d.schema = 2
        return d
    }

    /// JS sanitizeSettings: clamp numerics into sane ranges and reset
    /// unknown enum values to their defaults, so a corrupt or
    /// percent-stored setting can never silently kill the sticks.
    static func sanitizeSettings(_ s: Settings) -> Settings {
        var set = s
        func num(_ v: Double, _ def: Double, _ lo: Double, _ hi: Double) -> Double {
            v.isFinite ? max(lo, min(hi, v)) : def
        }
        var dz = set.padDeadzone
        if dz.isFinite && dz > 1 { dz = dz / 100 } // stored as percent: 12 -> 0.12
        set.padDeadzone = num(dz, 0.12, 0, 0.45)
        set.padSens = num(set.padSens, 1, 0.2, 2.5)
        set.touchSens = num(set.touchSens, 1, 0.2, 2.5)
        set.aimAssist = num(set.aimAssist, 0.6, 0, 1)
        set.aiScale = num(set.aiScale, 50, 0, 100)
        if !["auto", "iphone7", "mid", "pro"].contains(set.deviceTier) { set.deviceTier = "auto" }
        if !["auto", "high", "medium", "low"].contains(set.quality) { set.quality = "auto" }
        if !["auto", "30", "60", "90", "120"].contains(set.fpsCap) { set.fpsCap = "auto" }
        // muted / controlHintShown / peacefulFree are already Bool
        // (JS: !! coercion at decode).
        if !["auto", "always", "never"].contains(set.controlUi) { set.controlUi = "auto" }
        if !["auto", "always", "never"].contains(set.touchControls) { set.touchControls = "auto" }
        if !["auto", "always", "off"].contains(set.padPrompts) { set.padPrompts = "auto" }
        if !["auto", "80", "100", "120", "150"].contains(set.hudScale) { set.hudScale = "auto" }
        if !["100", "85", "70"].contains(set.hudOpacity) { set.hudOpacity = "100" }
        // hullRegen / gunCooldown / music: explicit choices preserved,
        // missing keys already landed on their defaults at decode
        // (JS hullRegen===true, gunCooldown!==false, music!==false).
        // v2.9.1 diagnostic migration (applySaveData): FPS counter
        // turns ON once for saves that predate the flag; the Settings
        // toggle persists from then on.
        if !set.fpsDiag291 {
            set.fpsOverlay = true
            set.fpsDiag291 = true
        }
        var realism = Settings.defaultRealism
        for (k, v) in set.realism { realism[k] = v }
        for k in ["stall", "gloc", "energy", "missiles", "damage"] {
            if !["auto", "on", "off"].contains(realism[k] ?? "") { realism[k] = "auto" }
        }
        if !["auto", "strong", "weak", "off"].contains(realism["assist"] ?? "") {
            realism["assist"] = "auto"
        }
        set.realism = realism
        if !["easy", "normal", "hard", "ace", "custom"].contains(set.difficulty) {
            set.difficulty = "normal"
        }
        set.perfTuneStep = max(0, min(3, set.perfTuneStep))
        return set
    }
}
