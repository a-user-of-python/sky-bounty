# Sky Bounty native Swift + Metal port — parity plan

Commissioned by Sean 2026-12-26, starts after v2.9 ships. Sean's six rules:
1. Every function identical to its JS counterpart.
2. Each function does the exact same thing as the JavaScript.
3. Metal renders the game.
4. Real GPU/CPU used for their dependent tasks.
5. Map, structures, weapons, fighting IDENTICAL.
6. AI behavior almost identical.

## Additional requirements (assistant, approved by Sean "any more you think are necessary")
- Deterministic RNG: same algorithm + seed sequence as JS so map gen, spawns, drops match.
- Fixed-timestep simulation identical to JS tick rate; render interpolation for 120Hz.
- Golden tests: JS headless with fixed seeds/inputs records outputs (terrain, spawns, damage, AI traces, economy); Swift must match within FP tolerance before a function counts as ported.
- Function ledger: every JS function mapped 1:1 to Swift, same name/inputs/outputs/constants; no silent merges or improvements.
- Save compatibility: same save schema/codes, progress carries web -> native (and codes import both ways); corrupted-save sanitization from v2.9 included.
- Input parity: GCController native (GameSir X5 Lite), touch controls identical layout, keyboard; input latency measured, no added buffering.
- Haptics parity: same events/intensities as v2.7 bridge, plus controller rumble if hardware supports.
- Audio parity: same synthesized sounds/music parameters (AVAudioEngine), same mixing/ducking behavior.
- HUD/menus identical layout, high contrast/low clutter, controller auto-hide, fullscreen, safe areas, Display Zoom Larger respected.
- Deployment floor DECIDED 2026-12-26: iPhone 11 / A13 / iOS 26 — lowest device with modern kits; optimize for it first, scale up.
- Performance governor (Sean 2026-12-26): detect phone, apply per-device patches/profiles to hit native refresh rate. If 1% lows drop to 70% or lower of native refresh (Sean revised 55→70 same night), pause + performance menu with graphics settings and an auto-tune button applying phone-specific graphics/simulation changes; re-measure and step down if needed; dismiss respected, no nagging. Applies to v2.9 web and native port.
- Performance budgets per tier: iPhone 11 floor at native 60, mid 60/90, A20 Pro 120; thermal/battery behavior, Low Power Mode graceful step-down.
- Memory caps + resident-around-player streaming with eviction, same culling/LOD design as v2.9.
- Screenshot comparison: same camera/seed scenes JS vs Swift side by side each stage.
- Crash safety: autosave atomic writes, no progress loss on kill.
- Offline, no WebView, no network dependency; signing via Sean's membership, IPA naming "Sky Bounty v<version>.ipa".
- Stages: (1) engine+terrain+flight playable checkpoint, (2) combat/AI, (3) missions/economy/menus, (4) polish/parity audit. Web stays live throughout; native replaces shell IPA at parity.
- Device verdict gates each stage; CI green is not device proof.
