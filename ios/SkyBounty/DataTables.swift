import Foundation

// Sky Bounty — data tables, ported 1:1 from the web build (v2.9.1,
// index.html game script, data section). Values are exact: the tables
// below were extracted by evaluating the JS data section in node and
// embedding the resulting JSON, parsed once at first access.
// Counts: 6 jets, 6 upgrades, 9 skins, 10 ranks, 16 bounties,
// 6 chapters, 10 mission types, 65 missions (m1-m65; chapter 6 is
// m51-m65, expanded from the JS CHAPTER6 table).

struct JetDef: Codable, Identifiable, Equatable {
    struct Shape: Codable, Equatable {
        var sweep: Double
        var span: Double
        var twin: Bool
        var delta: Bool
        var canard: Bool
        var scale: Double
    }
    var id: String
    var name: String
    var price: Double
    var color: Int
    var accent: Int
    var desc: String
    var speed: Double
    var agility: Double
    var armor: Double
    var cannon: Double
    var missiles: Double
    var radar: Double
    var shape: Shape
}

struct UpgradeDef: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var desc: String
    var base: Double
}

struct SkinDef: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var stars: Int
    var body: Int?
    var accent: Int?
    /// Set on skins earned from an elite bounty instead of stars
    /// (JS `bountyUnlock`); nil for star-unlocked skins.
    var bountyUnlock: String?
    var desc: String
}

struct BountyDef: Codable, Identifiable, Equatable {
    struct Condition: Codable, Equatable {
        var type: String
        var label: String
        var seconds: Double?
    }
    var id: String
    var name: String
    var jet: String
    var payout: Double
    var hp: Double
    var speed: Double
    var agility: Double
    var color: Int
    var elite: Bool?
    var threat: Int?
    var wingmen: Int?
    var unlockClaimed: Int?
    var title: String?
    var skinId: String?
    var condition: Condition?
    var desc: String
}

struct ChapterDef: Codable, Identifiable, Equatable {
    var name: String
    var biome: String
    var blurb: String
    var id: String { name }
}

struct MissionTypeDef: Codable, Identifiable, Equatable {
    var type: String
    var verb: String
    var brief: String
    var id: String { type }
}

struct MissionDef: Codable, Identifiable, Equatable {
    var id: String
    var num: Int
    var chapter: Int
    var index: Int
    var type: String
    var name: String
    var short: String
    var desc: String
    var brief: String
    var biome: String
    var seed: Double
    var time: String
    var weather: String
    var reward: Double
    var count: Int
    var scale: Double
    var spread: Double?
    var aceId: String?
    var daily: Bool?
    var dailyKey: String?
}

/// JS RANKS is [[xp, name], ...]; stored here as {xp, name} objects.
struct Rank: Codable, Identifiable, Equatable {
    var xp: Double
    var name: String
    var id: String { name }
}

/// Typed view of JS ECONOMY (which nests killCash inside the flat table).
struct EconomyDef: Codable, Equatable {
    var startingCash: Double
    var upgradeGrowth: Double
    var dailyBonus: Double
    var dailyReward: Double
    var rankBonusBase: Double
    var rankBonusStep: Double
    var killCash: [String: Double]
    var endlessWaveBase: Double
    var endlessWaveStep: Double
    var missionRewardBase: Double
    var missionRewardChapter: Double
    var missionRewardIndex: Double
}

enum DataTables {
    static let APP_VERSION = "2.9.1"

    private struct Payload: Decodable {
        var ECONOMY: EconomyDef
        var JETS: [JetDef]
        var UPGRADES: [UpgradeDef]
        var SKINS: [SkinDef]
        var RANKS: [Rank]
        var BOUNTIES: [BountyDef]
        var CHAPTERS: [ChapterDef]
        var MISSION_TYPES: [MissionTypeDef]
        var MISSION_NAMES: [[String]]
        var TIMES: [String]
        var MISSIONS: [MissionDef]
    }

    private static let payload: Payload = {
        do {
            return try JSONDecoder().decode(Payload.self, from: Data(json.utf8))
        } catch {
            fatalError("DataTables: embedded JSON failed to decode: \(error)")
        }
    }()

    /// Flat economy constants (JS ECONOMY minus the nested killCash).
    static let ECONOMY: [String: Double] = [
        "startingCash": payload.ECONOMY.startingCash,
        "upgradeGrowth": payload.ECONOMY.upgradeGrowth,
        "dailyBonus": payload.ECONOMY.dailyBonus,
        "dailyReward": payload.ECONOMY.dailyReward,
        "rankBonusBase": payload.ECONOMY.rankBonusBase,
        "rankBonusStep": payload.ECONOMY.rankBonusStep,
        "endlessWaveBase": payload.ECONOMY.endlessWaveBase,
        "endlessWaveStep": payload.ECONOMY.endlessWaveStep,
        "missionRewardBase": payload.ECONOMY.missionRewardBase,
        "missionRewardChapter": payload.ECONOMY.missionRewardChapter,
        "missionRewardIndex": payload.ECONOMY.missionRewardIndex,
    ]
    /// JS ECONOMY.killCash, kept separate because it is nested.
    static let killCash: [String: Double] = payload.ECONOMY.killCash
    /// Typed economy table (same values as ECONOMY + killCash).
    static let economy: EconomyDef = payload.ECONOMY

    static let JETS: [JetDef] = payload.JETS
    static let UPGRADES: [UpgradeDef] = payload.UPGRADES
    static let SKINS: [SkinDef] = payload.SKINS
    static let RANKS: [Rank] = payload.RANKS
    static let BOUNTIES: [BountyDef] = payload.BOUNTIES
    static let CHAPTERS: [ChapterDef] = payload.CHAPTERS
    static let MISSION_TYPES: [MissionTypeDef] = payload.MISSION_TYPES
    static let MISSION_NAMES: [[String]] = payload.MISSION_NAMES
    static let TIMES: [String] = payload.TIMES
    static let MISSIONS: [MissionDef] = payload.MISSIONS

    // JS lookup helpers (bountyById / missionById / rankFor), 1:1.
    static func bountyById(_ id: String) -> BountyDef? {
        BOUNTIES.first { $0.id == id }
    }
    static func missionById(_ id: String) -> MissionDef? {
        MISSIONS.first { $0.id == id }
    }
    static func jetById(_ id: String) -> JetDef? {
        JETS.first { $0.id == id }
    }
    static func rankFor(xp: Double) -> Rank {
        var r = RANKS[0]
        for x in RANKS where xp >= x.xp { r = x }
        return r
    }

    private static let json = #"""
{"ECONOMY":{"startingCash":750,"upgradeGrowth":2.05,"dailyBonus":1100,"dailyReward":1400,"rankBonusBase":600,"rankBonusStep":350,
"killCash":{"drone":65,"aceRepeat":400,"turret":110,"sam":110,"depot":150,"gate":60,"ring":240,"lowGate":350},"endlessWaveBase":180,
"endlessWaveStep":65,"missionRewardBase":420,"missionRewardChapter":380,"missionRewardIndex":120},"JETS":[{"id":"kestrel",
"name":"Kestrel K-1","price":0,"color":11452370,"accent":16761942,"desc":"The trainer that grew teeth. Balanced in everything, master of nothing.",
"speed":62,"agility":1,"armor":100,"cannon":10,"missiles":4,"radar":900,"shape":{"sweep":0.55,"span":1,"twin":false,
"delta":false,"canard":false,"scale":1}},{"id":"viper","name":"Viper V-9","price":4200,"color":4160078,"accent":14217838,
"desc":"Light, twitchy, and very fast in a turn. Thin skin — don't get hit.","speed":72,"agility":1.35,"armor":75,
"cannon":9,"missiles":4,"radar":950,"shape":{"sweep":0.95,"span":0.85,"twin":false,"delta":false,"canard":true,
"scale":0.92}},{"id":"hammer","name":"Hammer H-4","price":8000,"color":8014382,"accent":16747586,"desc":"A flying anvil with a cannon to match. Slow to turn, hard to kill.",
"speed":56,"agility":0.78,"armor":170,"cannon":17,"missiles":6,"radar":850,"shape":{"sweep":0.35,"span":1.15,"twin":true,
"delta":false,"canard":false,"scale":1.12}},{"id":"spectre","name":"Spectre S-7","price":14000,"color":2303791,
"accent":7268351,"desc":"Angular and quiet. Long-range radar and a deep missile rack.","speed":68,"agility":1.1,
"armor":95,"cannon":11,"missiles":10,"radar":1500,"shape":{"sweep":1.15,"span":1.05,"twin":true,"delta":true,"canard":false,
"scale":1}},{"id":"titan","name":"Titan T-X","price":23000,"color":5989490,"accent":16733000,"desc":"Twin-engine heavy interceptor. Brings everything, including the kitchen sink.",
"speed":66,"agility":0.85,"armor":210,"cannon":15,"missiles":12,"radar":1200,"shape":{"sweep":0.6,"span":1.3,"twin":true,
"delta":false,"canard":true,"scale":1.28}},{"id":"aurora","name":"Aurora A-12","price":38000,"color":14278374,"accent":11832575,
"desc":"Experimental dart. The fastest thing in the sky and it turns like it means it.","speed":92,"agility":1.45,
"armor":85,"cannon":13,"missiles":8,"radar":1300,"shape":{"sweep":1.5,"span":0.8,"twin":false,"delta":true,"canard":true,
"scale":0.95}}],"UPGRADES":[{"id":"engine","name":"Engine","desc":"+8% top speed and stronger afterburner per level.",
"base":450},{"id":"armor","name":"Armor Plating","desc":"+18% hull strength per level.","base":450},{"id":"missiles",
"name":"Missile Rack","desc":"+2 missiles and faster lock-on per level.","base":520},{"id":"cannon","name":"Cannon",
"desc":"+22% cannon damage, faster fire rate, +12% heat capacity and faster cooling per level.","base":520},{"id":"radar",
"name":"Radar","desc":"+25% lock range and a wider lock cone per level.","base":380},{"id":"flares","name":"Countermeasures",
"desc":"+3 flares per mission per level. Flares break incoming missile locks.","base":420}],"SKINS":[{"id":"factory",
"name":"Factory","stars":0,"body":null,"accent":null,"desc":"The paint it rolled out with."},{"id":"sunset","name":"Sunset Patrol",
"stars":8,"body":14248506,"accent":16767370,"desc":"Warm orange over the coast at golden hour."},{"id":"forest",
"name":"Forest Ghost","stars":20,"body":3033652,"accent":8315552,"desc":"Pine green for valley ambushes."},{"id":"desert",
"name":"Desert Fox","stars":35,"body":12755301,"accent":9067054,"desc":"Sand and rust, mesa-proof."},{"id":"frost",
"name":"Frostbite","stars":55,"body":14674418,"accent":7268351,"desc":"Ice white with a glacier stripe."},{"id":"midnight",
"name":"Midnight Ace","stars":80,"body":1580070,"accent":11832575,"desc":"For pilots the bounty board fears."},
{"id":"gold","name":"Golden Legend","stars":120,"body":14263361,"accent":16773570,"desc":"195 stars exist. This is most of them."},
{"id":"vandal","name":"Vandal Matte","stars":0,"bountyUnlock":"vandal","body":1909030,"accent":16733000,"desc":"Taken from the Vandal. Matte black, warning red."},
{"id":"landlord","name":"Landlord White","stars":0,"bountyUnlock":"landlord","body":15922422,"accent":1119516,"desc":"The Landlord's own paint. Rent is due."}],
"RANKS":[{"xp":0,"name":"Cadet"},{"xp":300,"name":"Wingman"},{"xp":800,"name":"Pilot"},{"xp":1600,"name":"Flight Lead"},
{"xp":2800,"name":"Squadron Lead"},{"xp":4500,"name":"Ace"},{"xp":7000,"name":"Double Ace"},{"xp":10500,"name":"Legend"},
{"xp":15000,"name":"Sky Bounty"},{"xp":22000,"name":"Living Legend"}],"BOUNTIES":[{"id":"vex","name":"“Vex”","jet":"Viper V-9",
"payout":1100,"hp":90,"speed":64,"agility":1.2,"color":14217838,"desc":"Joyrider turned pirate. Fast hands, faster mouth."},
{"id":"marrow","name":"“Marrow”","jet":"Hammer H-4","payout":1600,"hp":190,"speed":58,"agility":0.85,"color":16747586,
"desc":"Flies a gun truck and dares you to scratch it."},{"id":"sable","name":"“Sable”","jet":"Spectre S-7","payout":2200,
"hp":130,"speed":70,"agility":1.15,"color":7268351,"desc":"You will hear the lock tone before you see her."},{"id":"rook",
"name":"“Rook”","jet":"Titan T-X","payout":4800,"hp":260,"speed":66,"agility":0.95,"color":16733000,"desc":"Ex-squadron leader. Fights like a chess problem."},
{"id":"havoc","name":"“Havoc”","jet":"Aurora A-12","payout":3000,"hp":170,"speed":88,"agility":1.5,"color":11832575,
"desc":"The fastest pilot alive. Bring a fast jet or a friend. You have neither."},{"id":"gull","name":"“Gull”",
"jet":"Kestrel K-1","payout":700,"hp":70,"speed":56,"agility":1,"color":16767370,"desc":"Harbour smuggler who outruns coastguard cutters for fun."},
{"id":"briar","name":"“Briar”","jet":"Viper V-9","payout":1350,"hp":95,"speed":66,"agility":1.3,"color":8315552,
"desc":"Hides in the forest valleys and ambushes from the treeline."},{"id":"dune","name":"“Dune”","jet":"Hammer H-4",
"payout":1900,"hp":220,"speed":60,"agility":0.9,"color":16761942,"desc":"Desert raider. His cannon has ended three convoys this month."},
{"id":"frost","name":"“Frost”","jet":"Spectre S-7","payout":2600,"hp":145,"speed":74,"agility":1.2,"color":12575743,
"desc":"Alpine ghost. Flies the passes at night without lights."},{"id":"static","name":"“Static”","jet":"Titan T-X",
"payout":3600,"hp":300,"speed":70,"agility":1,"color":16747744,"desc":"Jams your radar, then introduces himself at cannon range."},
{"id":"widow","name":"“Widow”","jet":"Spectre S-7","payout":6500,"hp":210,"speed":78,"agility":1.35,"color":9234687,
"elite":true,"threat":4,"wingmen":2,"unlockClaimed":4,"title":"Widowmaker","condition":{"type":"cannonOnly","label":"Cannon only — no missiles"},
"desc":"Elite. Two wingmen, no mercy. Bonus pays for a guns-only kill."},{"id":"baron","name":"“Baron”","jet":"Titan T-X",
"payout":7800,"hp":380,"speed":72,"agility":1.05,"color":16757596,"elite":true,"threat":4,"wingmen":2,"unlockClaimed":4,
"title":"Baron Slayer","condition":{"type":"noDamage","label":"Take no hull damage"},"desc":"Elite. A flying fortress with an honour guard. Touch nothing."},
{"id":"sirocco","name":"“Sirocco”","jet":"Aurora A-12","payout":9800,"hp":240,"speed":94,"agility":1.55,"color":16767370,
"elite":true,"threat":5,"wingmen":3,"unlockClaimed":7,"title":"Storm Chaser","condition":{"type":"time","seconds":100,
"label":"Kill within 100 seconds"},"desc":"Elite. Desert wind with three escorts. The clock is the weapon."},{"id":"vandal",
"name":"“Vandal”","jet":"Hammer H-4","payout":11200,"hp":460,"speed":68,"agility":1,"color":16733000,"elite":true,
"threat":5,"wingmen":3,"unlockClaimed":7,"title":"Vandal's Bane","skinId":"vandal","condition":{"type":"lowAlt",
"label":"Kill from below 1,000 ft AGL"},"desc":"Elite. He craters runways for fun. Meet him in the dirt, take his paint."},
{"id":"nightjar","name":"“Nightjar”","jet":"Spectre S-7","payout":13800,"hp":300,"speed":86,"agility":1.6,"color":11832575,
"elite":true,"threat":6,"wingmen":4,"unlockClaimed":10,"title":"Nightjar Hunter","condition":{"type":"cannonOnly",
"label":"Cannon only — no missiles"},"desc":"Elite. Four wingmen and a radar shadow. Guns only, if you dare."},
{"id":"landlord","name":"“The Landlord”","jet":"Aurora A-12","payout":17500,"hp":340,"speed":96,"agility":1.65,
"color":15922422,"elite":true,"threat":6,"wingmen":4,"unlockClaimed":10,"title":"Sky Landlord","skinId":"landlord",
"condition":{"type":"noDamage","label":"Take no hull damage"},"desc":"Elite. Owns every sky he flies in. Evict him untouched, keep the paint."}],
"CHAPTERS":[{"name":"Training Coast","biome":"coast","blurb":"Sea cliffs, harbour towns and forgiving skies."},
{"name":"Forest Valleys","biome":"forest","blurb":"Dense pine forests and river valleys to thread."},{"name":"Desert Canyons",
"biome":"desert","blurb":"Mesas, dry canyons and heat-haze ambushes."},{"name":"Frozen Peaks","biome":"frozen",
"blurb":"Alpine ridges, frozen lakes, thin cold air."},{"name":"City Siege","biome":"city","blurb":"The Meridian sprawl under full-scale attack."},
{"name":"Shattered Frontier","biome":"forest","blurb":"The big map fights back: long intercepts, breached levees, cratered runways."}],
"MISSION_TYPES":[{"type":"drones","verb":"Drone Sweep","brief":"Destroy every drone"},{"type":"strike","verb":"Ground Strike",
"brief":"Destroy every ground target"},{"type":"rings","verb":"Gate Run","brief":"Fly through every gate"},{"type":"escort",
"verb":"Escort","brief":"Keep the transport alive to the drop zone"},{"type":"lowalt","verb":"Low Run","brief":"Thread the low gates under the ridges"},
{"type":"missile","verb":"Missile Drill","brief":"Missiles only — splash every drone"},{"type":"defense","verb":"Hold the Line",
"brief":"Defend the tower until the waves break"},{"type":"cannon","verb":"Guns Only","brief":"Cannon only — no missiles"},
{"type":"ace","verb":"Ace Duel","brief":"Shoot down the ace and wingmen"},{"type":"finale","verb":"Finale","brief":"Clear the sky, then take down the ace"}],
"MISSION_NAMES":[["First Patrol","Harbour Guns","Cliff Gates","Ferry Escort","Wave Topper","Lock-On Lesson","Lighthouse Line",
"Guns Over Water","Gull's Shadow","Storm Over the Bay"],["Valley Buzz","Logging Camp Raid","River Gates","Supply Run",
"Treetop Run","Canopy Locks","Ranger Station","Guns in the Pines","Briar's Ambush","Heart of the Forest"],["Dune Patrol",
"Mesa Batteries","Canyon Gates","Water Convoy","Slot Canyon Run","Heat-Seekers","Oasis Defense","Guns at Noon",
"Dune's Reckoning","Sandstorm Finale"],["Peak Patrol","Glacier Guns","Summit Gates","Rescue Escort","Icefall Run",
"Cold Locks","Observatory Line","Guns in the Snow","Frost's Domain","Avalanche Finale"],["City Patrol","Rooftop Batteries",
"Avenue Gates","Evac Escort","Street-Level Run","Skyline Locks","Meridian Defense","Guns Downtown","Static's Challenge",
"Siege of Meridian"]],"TIMES":["day","golden","day","dawn","golden","day","dusk","day","golden","dusk"],"MISSIONS":[{"id":"m1",
"num":1,"chapter":0,"index":0,"type":"drones","name":"1 · First Patrol","short":"First Patrol","desc":"Sea cliffs, harbour towns and forgiving skies. Destroy every drone.",
"brief":"Destroy every drone","biome":"coast","seed":1137,"time":"day","weather":"clear","reward":420,"count":3,
"scale":1},{"id":"m2","num":2,"chapter":0,"index":1,"type":"strike","name":"2 · Harbour Guns","short":"Harbour Guns",
"desc":"Sea cliffs, harbour towns and forgiving skies. Destroy every ground target.","brief":"Destroy every ground target",
"biome":"coast","seed":1274,"time":"golden","weather":"clear","reward":540,"count":3,"scale":1.035},{"id":"m3",
"num":3,"chapter":0,"index":2,"type":"rings","name":"3 · Cliff Gates","short":"Cliff Gates","desc":"Sea cliffs, harbour towns and forgiving skies. Fly through every gate.",
"brief":"Fly through every gate","biome":"coast","seed":1411,"time":"day","weather":"clear","reward":660,"count":4,
"scale":1.07},{"id":"m4","num":4,"chapter":0,"index":3,"type":"escort","name":"4 · Ferry Escort","short":"Ferry Escort",
"desc":"Sea cliffs, harbour towns and forgiving skies. Keep the transport alive to the drop zone.","brief":"Keep the transport alive to the drop zone",
"biome":"coast","seed":1548,"time":"dawn","weather":"clear","reward":780,"count":5,"scale":1.105},{"id":"m5","num":5,
"chapter":0,"index":4,"type":"lowalt","name":"5 · Wave Topper","short":"Wave Topper","desc":"Sea cliffs, harbour towns and forgiving skies. Thread the low gates under the ridges.",
"brief":"Thread the low gates under the ridges","biome":"coast","seed":1685,"time":"golden","weather":"haze","reward":900,
"count":5,"scale":1.1400000000000001},{"id":"m6","num":6,"chapter":0,"index":5,"type":"missile","name":"6 · Lock-On Lesson",
"short":"Lock-On Lesson","desc":"Sea cliffs, harbour towns and forgiving skies. Missiles only — splash every drone.",
"brief":"Missiles only — splash every drone","biome":"coast","seed":1822,"time":"day","weather":"clear","reward":1020,
"count":6,"scale":1.175},{"id":"m7","num":7,"chapter":0,"index":6,"type":"defense","name":"7 · Lighthouse Line",
"short":"Lighthouse Line","desc":"Sea cliffs, harbour towns and forgiving skies. Defend the tower until the waves break.",
"brief":"Defend the tower until the waves break","biome":"coast","seed":1959,"time":"dusk","weather":"clear","reward":1140,
"count":7,"scale":1.21},{"id":"m8","num":8,"chapter":0,"index":7,"type":"cannon","name":"8 · Guns Over Water","short":"Guns Over Water",
"desc":"Sea cliffs, harbour towns and forgiving skies. Cannon only — no missiles.","brief":"Cannon only — no missiles",
"biome":"coast","seed":2096,"time":"day","weather":"clear","reward":1260,"count":7,"scale":1.245},{"id":"m9","num":9,
"chapter":0,"index":8,"type":"ace","name":"9 · Gull's Shadow","short":"Gull's Shadow","desc":"Sea cliffs, harbour towns and forgiving skies. Shoot down the ace and wingmen.",
"brief":"Shoot down the ace and wingmen","biome":"coast","seed":2233,"time":"golden","weather":"clear","reward":1380,
"count":8,"scale":1.28},{"id":"m10","num":10,"chapter":0,"index":9,"type":"finale","name":"10 · Storm Over the Bay",
"short":"Storm Over the Bay","desc":"Sea cliffs, harbour towns and forgiving skies. Clear the sky, then take down the ace.",
"brief":"Clear the sky, then take down the ace","biome":"coast","seed":2370,"time":"dusk","weather":"haze","reward":1500,
"count":9,"scale":1.315},{"id":"m11","num":11,"chapter":1,"index":0,"type":"drones","name":"11 · Valley Buzz","short":"Valley Buzz",
"desc":"Dense pine forests and river valleys to thread. Destroy every drone.","brief":"Destroy every drone","biome":"forest",
"seed":2507,"time":"day","weather":"clear","reward":800,"count":4,"scale":1.16},{"id":"m12","num":12,"chapter":1,
"index":1,"type":"strike","name":"12 · Logging Camp Raid","short":"Logging Camp Raid","desc":"Dense pine forests and river valleys to thread. Destroy every ground target.",
"brief":"Destroy every ground target","biome":"forest","seed":2644,"time":"golden","weather":"clear","reward":920,
"count":4,"scale":1.1949999999999998},{"id":"m13","num":13,"chapter":1,"index":2,"type":"rings","name":"13 · River Gates",
"short":"River Gates","desc":"Dense pine forests and river valleys to thread. Fly through every gate.","brief":"Fly through every gate",
"biome":"forest","seed":2781,"time":"day","weather":"clear","reward":1040,"count":5,"scale":1.23},{"id":"m14","num":14,
"chapter":1,"index":3,"type":"escort","name":"14 · Supply Run","short":"Supply Run","desc":"Dense pine forests and river valleys to thread. Keep the transport alive to the drop zone.",
"brief":"Keep the transport alive to the drop zone","biome":"forest","seed":2918,"time":"dawn","weather":"clear",
"reward":1160,"count":6,"scale":1.265},{"id":"m15","num":15,"chapter":1,"index":4,"type":"lowalt","name":"15 · Treetop Run",
"short":"Treetop Run","desc":"Dense pine forests and river valleys to thread. Thread the low gates under the ridges.",
"brief":"Thread the low gates under the ridges","biome":"forest","seed":3055,"time":"golden","weather":"haze","reward":1280,
"count":6,"scale":1.2999999999999998},{"id":"m16","num":16,"chapter":1,"index":5,"type":"missile","name":"16 · Canopy Locks",
"short":"Canopy Locks","desc":"Dense pine forests and river valleys to thread. Missiles only — splash every drone.",
"brief":"Missiles only — splash every drone","biome":"forest","seed":3192,"time":"day","weather":"clear","reward":1400,
"count":7,"scale":1.335},{"id":"m17","num":17,"chapter":1,"index":6,"type":"defense","name":"17 · Ranger Station",
"short":"Ranger Station","desc":"Dense pine forests and river valleys to thread. Defend the tower until the waves break.",
"brief":"Defend the tower until the waves break","biome":"forest","seed":3329,"time":"dusk","weather":"clear","reward":1520,
"count":8,"scale":1.3699999999999999},{"id":"m18","num":18,"chapter":1,"index":7,"type":"cannon","name":"18 · Guns in the Pines",
"short":"Guns in the Pines","desc":"Dense pine forests and river valleys to thread. Cannon only — no missiles.",
"brief":"Cannon only — no missiles","biome":"forest","seed":3466,"time":"day","weather":"clear","reward":1640,"count":8,
"scale":1.405},{"id":"m19","num":19,"chapter":1,"index":8,"type":"ace","name":"19 · Briar's Ambush","short":"Briar's Ambush",
"desc":"Dense pine forests and river valleys to thread. Shoot down the ace and wingmen.","brief":"Shoot down the ace and wingmen",
"biome":"forest","seed":3603,"time":"golden","weather":"clear","reward":1760,"count":9,"scale":1.44},{"id":"m20",
"num":20,"chapter":1,"index":9,"type":"finale","name":"20 · Heart of the Forest","short":"Heart of the Forest",
"desc":"Dense pine forests and river valleys to thread. Clear the sky, then take down the ace.","brief":"Clear the sky, then take down the ace",
"biome":"forest","seed":3740,"time":"dusk","weather":"haze","reward":1880,"count":10,"scale":1.475},{"id":"m21",
"num":21,"chapter":2,"index":0,"type":"drones","name":"21 · Dune Patrol","short":"Dune Patrol","desc":"Mesas, dry canyons and heat-haze ambushes. Destroy every drone.",
"brief":"Destroy every drone","biome":"desert","seed":3877,"time":"day","weather":"clear","reward":1180,"count":5,
"scale":1.32},{"id":"m22","num":22,"chapter":2,"index":1,"type":"strike","name":"22 · Mesa Batteries","short":"Mesa Batteries",
"desc":"Mesas, dry canyons and heat-haze ambushes. Destroy every ground target.","brief":"Destroy every ground target",
"biome":"desert","seed":4014,"time":"golden","weather":"clear","reward":1300,"count":5,"scale":1.355},{"id":"m23",
"num":23,"chapter":2,"index":2,"type":"rings","name":"23 · Canyon Gates","short":"Canyon Gates","desc":"Mesas, dry canyons and heat-haze ambushes. Fly through every gate.",
"brief":"Fly through every gate","biome":"desert","seed":4151,"time":"day","weather":"clear","reward":1420,"count":6,
"scale":1.3900000000000001},{"id":"m24","num":24,"chapter":2,"index":3,"type":"escort","name":"24 · Water Convoy",
"short":"Water Convoy","desc":"Mesas, dry canyons and heat-haze ambushes. Keep the transport alive to the drop zone.",
"brief":"Keep the transport alive to the drop zone","biome":"desert","seed":4288,"time":"dawn","weather":"clear",
"reward":1540,"count":7,"scale":1.425},{"id":"m25","num":25,"chapter":2,"index":4,"type":"lowalt","name":"25 · Slot Canyon Run",
"short":"Slot Canyon Run","desc":"Mesas, dry canyons and heat-haze ambushes. Thread the low gates under the ridges.",
"brief":"Thread the low gates under the ridges","biome":"desert","seed":4425,"time":"golden","weather":"haze","reward":1660,
"count":7,"scale":1.46},{"id":"m26","num":26,"chapter":2,"index":5,"type":"missile","name":"26 · Heat-Seekers",
"short":"Heat-Seekers","desc":"Mesas, dry canyons and heat-haze ambushes. Missiles only — splash every drone.",
"brief":"Missiles only — splash every drone","biome":"desert","seed":4562,"time":"day","weather":"clear","reward":1780,
"count":8,"scale":1.495},{"id":"m27","num":27,"chapter":2,"index":6,"type":"defense","name":"27 · Oasis Defense",
"short":"Oasis Defense","desc":"Mesas, dry canyons and heat-haze ambushes. Defend the tower until the waves break.",
"brief":"Defend the tower until the waves break","biome":"desert","seed":4699,"time":"dusk","weather":"clear","reward":1900,
"count":9,"scale":1.53},{"id":"m28","num":28,"chapter":2,"index":7,"type":"cannon","name":"28 · Guns at Noon","short":"Guns at Noon",
"desc":"Mesas, dry canyons and heat-haze ambushes. Cannon only — no missiles.","brief":"Cannon only — no missiles",
"biome":"desert","seed":4836,"time":"day","weather":"clear","reward":2020,"count":9,"scale":1.5650000000000002},
{"id":"m29","num":29,"chapter":2,"index":8,"type":"ace","name":"29 · Dune's Reckoning","short":"Dune's Reckoning",
"desc":"Mesas, dry canyons and heat-haze ambushes. Shoot down the ace and wingmen.","brief":"Shoot down the ace and wingmen",
"biome":"desert","seed":4973,"time":"golden","weather":"clear","reward":2140,"count":10,"scale":1.6},{"id":"m30",
"num":30,"chapter":2,"index":9,"type":"finale","name":"30 · Sandstorm Finale","short":"Sandstorm Finale","desc":"Mesas, dry canyons and heat-haze ambushes. Clear the sky, then take down the ace.",
"brief":"Clear the sky, then take down the ace","biome":"desert","seed":5110,"time":"dusk","weather":"haze","reward":2260,
"count":11,"scale":1.6350000000000002},{"id":"m31","num":31,"chapter":3,"index":0,"type":"drones","name":"31 · Peak Patrol",
"short":"Peak Patrol","desc":"Alpine ridges, frozen lakes, thin cold air. Destroy every drone.","brief":"Destroy every drone",
"biome":"frozen","seed":5247,"time":"day","weather":"clear","reward":1560,"count":6,"scale":1.48},{"id":"m32","num":32,
"chapter":3,"index":1,"type":"strike","name":"32 · Glacier Guns","short":"Glacier Guns","desc":"Alpine ridges, frozen lakes, thin cold air. Destroy every ground target.",
"brief":"Destroy every ground target","biome":"frozen","seed":5384,"time":"golden","weather":"clear","reward":1680,
"count":6,"scale":1.515},{"id":"m33","num":33,"chapter":3,"index":2,"type":"rings","name":"33 · Summit Gates","short":"Summit Gates",
"desc":"Alpine ridges, frozen lakes, thin cold air. Fly through every gate.","brief":"Fly through every gate","biome":"frozen",
"seed":5521,"time":"day","weather":"clear","reward":1800,"count":7,"scale":1.55},{"id":"m34","num":34,"chapter":3,
"index":3,"type":"escort","name":"34 · Rescue Escort","short":"Rescue Escort","desc":"Alpine ridges, frozen lakes, thin cold air. Keep the transport alive to the drop zone.",
"brief":"Keep the transport alive to the drop zone","biome":"frozen","seed":5658,"time":"dawn","weather":"clear",
"reward":1920,"count":8,"scale":1.585},{"id":"m35","num":35,"chapter":3,"index":4,"type":"lowalt","name":"35 · Icefall Run",
"short":"Icefall Run","desc":"Alpine ridges, frozen lakes, thin cold air. Thread the low gates under the ridges.",
"brief":"Thread the low gates under the ridges","biome":"frozen","seed":5795,"time":"golden","weather":"haze","reward":2040,
"count":8,"scale":1.62},{"id":"m36","num":36,"chapter":3,"index":5,"type":"missile","name":"36 · Cold Locks","short":"Cold Locks",
"desc":"Alpine ridges, frozen lakes, thin cold air. Missiles only — splash every drone.","brief":"Missiles only — splash every drone",
"biome":"frozen","seed":5932,"time":"day","weather":"clear","reward":2160,"count":9,"scale":1.655},{"id":"m37",
"num":37,"chapter":3,"index":6,"type":"defense","name":"37 · Observatory Line","short":"Observatory Line","desc":"Alpine ridges, frozen lakes, thin cold air. Defend the tower until the waves break.",
"brief":"Defend the tower until the waves break","biome":"frozen","seed":6069,"time":"dusk","weather":"clear","reward":2280,
"count":10,"scale":1.69},{"id":"m38","num":38,"chapter":3,"index":7,"type":"cannon","name":"38 · Guns in the Snow",
"short":"Guns in the Snow","desc":"Alpine ridges, frozen lakes, thin cold air. Cannon only — no missiles.","brief":"Cannon only — no missiles",
"biome":"frozen","seed":6206,"time":"day","weather":"clear","reward":2400,"count":10,"scale":1.725},{"id":"m39",
"num":39,"chapter":3,"index":8,"type":"ace","name":"39 · Frost's Domain","short":"Frost's Domain","desc":"Alpine ridges, frozen lakes, thin cold air. Shoot down the ace and wingmen.",
"brief":"Shoot down the ace and wingmen","biome":"frozen","seed":6343,"time":"golden","weather":"clear","reward":2520,
"count":11,"scale":1.76},{"id":"m40","num":40,"chapter":3,"index":9,"type":"finale","name":"40 · Avalanche Finale",
"short":"Avalanche Finale","desc":"Alpine ridges, frozen lakes, thin cold air. Clear the sky, then take down the ace.",
"brief":"Clear the sky, then take down the ace","biome":"frozen","seed":6480,"time":"dusk","weather":"haze","reward":2640,
"count":12,"scale":1.795},{"id":"m41","num":41,"chapter":4,"index":0,"type":"drones","name":"41 · City Patrol",
"short":"City Patrol","desc":"The Meridian sprawl under full-scale attack. Destroy every drone.","brief":"Destroy every drone",
"biome":"city","seed":6617,"time":"day","weather":"clear","reward":1940,"count":7,"scale":1.6400000000000001},{"id":"m42",
"num":42,"chapter":4,"index":1,"type":"strike","name":"42 · Rooftop Batteries","short":"Rooftop Batteries","desc":"The Meridian sprawl under full-scale attack. Destroy every ground target.",
"brief":"Destroy every ground target","biome":"city","seed":6754,"time":"golden","weather":"clear","reward":2060,
"count":7,"scale":1.675},{"id":"m43","num":43,"chapter":4,"index":2,"type":"rings","name":"43 · Avenue Gates","short":"Avenue Gates",
"desc":"The Meridian sprawl under full-scale attack. Fly through every gate.","brief":"Fly through every gate",
"biome":"city","seed":6891,"time":"day","weather":"clear","reward":2180,"count":8,"scale":1.7100000000000002},{"id":"m44",
"num":44,"chapter":4,"index":3,"type":"escort","name":"44 · Evac Escort","short":"Evac Escort","desc":"The Meridian sprawl under full-scale attack. Keep the transport alive to the drop zone.",
"brief":"Keep the transport alive to the drop zone","biome":"city","seed":7028,"time":"dawn","weather":"clear",
"reward":2300,"count":9,"scale":1.745},{"id":"m45","num":45,"chapter":4,"index":4,"type":"lowalt","name":"45 · Street-Level Run",
"short":"Street-Level Run","desc":"The Meridian sprawl under full-scale attack. Thread the low gates under the ridges.",
"brief":"Thread the low gates under the ridges","biome":"city","seed":7165,"time":"golden","weather":"haze","reward":2420,
"count":9,"scale":1.7800000000000002},{"id":"m46","num":46,"chapter":4,"index":5,"type":"missile","name":"46 · Skyline Locks",
"short":"Skyline Locks","desc":"The Meridian sprawl under full-scale attack. Missiles only — splash every drone.",
"brief":"Missiles only — splash every drone","biome":"city","seed":7302,"time":"day","weather":"clear","reward":2540,
"count":10,"scale":1.8150000000000002},{"id":"m47","num":47,"chapter":4,"index":6,"type":"defense","name":"47 · Meridian Defense",
"short":"Meridian Defense","desc":"The Meridian sprawl under full-scale attack. Defend the tower until the waves break.",
"brief":"Defend the tower until the waves break","biome":"city","seed":7439,"time":"dusk","weather":"clear","reward":2660,
"count":11,"scale":1.85},{"id":"m48","num":48,"chapter":4,"index":7,"type":"cannon","name":"48 · Guns Downtown",
"short":"Guns Downtown","desc":"The Meridian sprawl under full-scale attack. Cannon only — no missiles.","brief":"Cannon only — no missiles",
"biome":"city","seed":7576,"time":"day","weather":"clear","reward":2780,"count":11,"scale":1.8850000000000002},
{"id":"m49","num":49,"chapter":4,"index":8,"type":"ace","name":"49 · Static's Challenge","short":"Static's Challenge",
"desc":"The Meridian sprawl under full-scale attack. Shoot down the ace and wingmen.","brief":"Shoot down the ace and wingmen",
"biome":"city","seed":7713,"time":"golden","weather":"clear","reward":2900,"count":12,"scale":1.9200000000000002},
{"id":"m50","num":50,"chapter":4,"index":9,"type":"finale","name":"50 · Siege of Meridian","short":"Siege of Meridian",
"desc":"The Meridian sprawl under full-scale attack. Clear the sky, then take down the ace.","brief":"Clear the sky, then take down the ace",
"biome":"city","seed":7850,"time":"dusk","weather":"haze","reward":3020,"count":13,"scale":1.955},{"id":"m51","num":51,
"chapter":5,"index":0,"type":"intercept","name":"51 · Long Intercept","short":"Long Intercept","desc":"He is 9 km out and running. Intercept course, not a tail-chase — cut him off.",
"brief":"Run down the ace across the coast","biome":"coast","seed":19761,"time":"dawn","weather":"clear","reward":2800,
"count":3,"scale":1.25,"spread":1,"aceId":"rook"},{"id":"m52","num":52,"chapter":5,"index":1,"type":"breach","name":"52 · Breach the Levee",
"short":"Breach the Levee","desc":"Blow the depots on the levee. The craters must connect to the sea and flood.",
"brief":"Destroy the levee depots and flood the basin","biome":"coast","seed":19972,"time":"day","weather":"clear",
"reward":3200,"count":3,"scale":1.25,"spread":1,"aceId":null},{"id":"m53","num":53,"chapter":5,"index":2,"type":"runway",
"name":"53 · Crater the Runway","short":"Crater the Runway","desc":"Stray bullets won't do it. Missiles and falling wreckage crater deep enough.",
"brief":"Put 4 missile-or-bigger craters in the enemy runway","biome":"forest","seed":20183,"time":"golden","weather":"clear",
"reward":3000,"count":3,"scale":1.25,"spread":1,"aceId":null},{"id":"m54","num":54,"chapter":5,"index":3,"type":"bridge",
"name":"54 · Bridge Down","short":"Bridge Down","desc":"Three depots hold the deck up. Drop them and the bridge follows.",
"brief":"Collapse the river bridge","biome":"forest","seed":20394,"time":"day","weather":"clear","reward":3400,
"count":3,"scale":1.3,"spread":1,"aceId":null},{"id":"m55","num":55,"chapter":5,"index":4,"type":"flood","name":"55 · Flood the Crater",
"short":"Flood the Crater","desc":"Find the shoreline marker, crater through it, and let the sea in.","brief":"Dig a crater below sea level and flood it",
"biome":"coast","seed":20605,"time":"golden","weather":"clear","reward":3100,"count":2,"scale":1.25,"spread":1,
"aceId":null},{"id":"m56","num":56,"chapter":5,"index":5,"type":"lowalt","name":"56 · Canyon Chase","short":"Canyon Chase",
"desc":"A gate run stretched across the whole desert at last light.","brief":"Thread the long canyon gates","biome":"desert",
"seed":20816,"time":"dusk","weather":"clear","reward":3600,"count":8,"scale":1.3,"spread":1.6,"aceId":null},{"id":"m57",
"num":57,"chapter":5,"index":6,"type":"escort","name":"57 · Cross-Country Escort","short":"Cross-Country Escort",
"desc":"The long haul: home field to the far drop zone, drones all the way.","brief":"Escort the transport across the map",
"biome":"forest","seed":21027,"time":"dawn","weather":"clear","reward":3800,"count":4,"scale":1.3,"spread":1,"aceId":null},
{"id":"m58","num":58,"chapter":5,"index":7,"type":"drones","name":"58 · Whiteout Sweep","short":"Whiteout Sweep",
"desc":"They will come to you out of the haze. Let them.","brief":"Destroy every drone in the whiteout","biome":"frozen",
"seed":21238,"time":"day","weather":"haze","reward":3900,"count":7,"scale":1.35,"spread":1.8,"aceId":null},{"id":"m59",
"num":59,"chapter":5,"index":8,"type":"strike","name":"59 · Frontier Batteries","short":"Frontier Batteries","desc":"Batteries scattered across the frontier. Follow the marker, crater what you kill.",
"brief":"Destroy every ground target","biome":"desert","seed":21449,"time":"day","weather":"clear","reward":4000,
"count":6,"scale":1.35,"spread":1.7,"aceId":null},{"id":"m60","num":60,"chapter":5,"index":9,"type":"defense","name":"60 · Meridian Last Stand",
"short":"Meridian Last Stand","desc":"One more night over the sprawl. The tower stands or the city falls.","brief":"Defend the Meridian Tower",
"biome":"city","seed":21660,"time":"dusk","weather":"clear","reward":4200,"count":4,"scale":1.4,"spread":1,"aceId":null},
{"id":"m61","num":61,"chapter":5,"index":10,"type":"intercept","name":"61 · Ghost Over the Peaks","short":"Ghost Over the Peaks",
"desc":"Frost is fleeing for the high passes. Head him off before the rim.","brief":"Run down the ace over the peaks",
"biome":"frozen","seed":21871,"time":"day","weather":"haze","reward":4400,"count":3,"scale":1.4,"spread":1,"aceId":"frost"},
{"id":"m62","num":62,"chapter":5,"index":11,"type":"missile","name":"62 · Harbour Lockdown","short":"Harbour Lockdown",
"desc":"Lock, launch, watch them tumble into the harbour.","brief":"Missiles only — splash every drone","biome":"coast",
"seed":22082,"time":"day","weather":"haze","reward":4300,"count":7,"scale":1.4,"spread":1.5,"aceId":null},{"id":"m63",
"num":63,"chapter":5,"index":12,"type":"cannon","name":"63 · Guns in the Dark","short":"Guns in the Dark","desc":"Burst discipline in the dark. Overheat and you are blind.",
"brief":"Cannon only — no missiles","biome":"forest","seed":22293,"time":"dusk","weather":"clear","reward":4500,
"count":7,"scale":1.45,"spread":1.4,"aceId":null},{"id":"m64","num":64,"chapter":5,"index":13,"type":"breach","name":"64 · Oasis Breach",
"short":"Oasis Breach","desc":"Desert water is precious. Take theirs.","brief":"Breach the oasis levee and flood the basin",
"biome":"desert","seed":22504,"time":"golden","weather":"clear","reward":4700,"count":3,"scale":1.45,"spread":1,
"aceId":null},{"id":"m65","num":65,"chapter":5,"index":14,"type":"finale","name":"65 · Shattered Frontier","short":"Shattered Frontier",
"desc":"Everything at once: drones, batteries, then an elite ace with his honour guard.","brief":"Clear the sky, then evict The Landlord",
"biome":"city","seed":22715,"time":"dusk","weather":"haze","reward":6200,"count":6,"scale":1.5,"spread":1,"aceId":"landlord"}]}
"""#
}
