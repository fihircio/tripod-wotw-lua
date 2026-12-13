# Audio

Five sound assets, all synthesised from the repository, plus the exact steps to
get them into Roblox. The uploaded asset is the final sound; until an upload
exists the game falls back to whatever `src/shared/Sfx.luau` can find, and where
there is no substitute it is silent — see
[What you hear before uploading](#what-you-hear-before-uploading).

| File | Duration | Frames | Peak | Bytes | Used for |
|---|---|---|---|---|---|
| `assets/audio/footfall.wav` | 0.450 s | 19,845 | 0.8912 (-1.00 dBFS) | 39,734 | one-shot, each planted leg |
| `assets/audio/beam.wav` | 1.500 s | 66,150 | 0.6776 (-3.38 dBFS) | 132,344 | looped, heat-ray/beam hum |
| `assets/audio/horn.wav` | 2.500 s | 110,250 | 0.7943 (-2.00 dBFS) | 220,544 | one-shot, a new wave arriving |
| `assets/audio/awaken.wav` | 3.500 s | 154,350 | 0.8912 (-1.00 dBFS) | 308,744 | one-shot, under the 3.4 s reveal |
| `assets/audio/crash.wav` | 2.500 s | 110,250 | 0.8912 (-1.00 dBFS) | 220,544 | one-shot, under the 4.2 s collapse |

All five are 44.1 kHz, 16-bit, mono PCM — inside Roblox's import limits (≤48 kHz,
mono or stereo, ≤20 MB, ≤7 min). Nothing peaks above -1 dBFS, so nothing clips
and there is a little headroom under the -0.5 dBFS ceiling.

## What you hear before uploading

`Sfx.resolve(kind, Config.Audio)` picks, in order: an uploaded id if
`Config.Audio.<Kind>` is greater than 0; otherwise a sound bundled with every
Roblox client (`rbxasset://`) when `UseBuiltInFallback` is true; otherwise
nothing. `SfxPlayer` turns that into a `Sound`.

| Kind | Until uploaded | Bundled substitute |
|---|---|---|
| Awaken | **audible today** | `rbxasset://sounds/action_get_up.mp3`, played at 0.55× speed |
| Crash | **audible today** | `rbxasset://sounds/impact_explosion_03.mp3`, played at 0.6× speed |
| Footfall | **audible today** | `rbxasset://sounds/action_footsteps_plastic.mp3`, played at 0.7× speed |
| Beam | **silent** | none — no convincing substitute for a heat-ray hum |
| Horn | **audible today** | `rbxasset://sounds/impact_explosion_03.mp3` at 0.35× — a distant boom rather than a note, but a cue |

Plainly: **the beam is the only event that plays nothing until its WAV is uploaded.**
Everything else is **audible today** through the bundled fallbacks — the place is not
silent, it is wearing placeholders. Uploading
an id replaces the fallback for that kind; `UseBuiltInFallback = false` is the
switch that removes the placeholders entirely (and with zero ids, silences
everything).

## What each sound is

- **footfall** — a heavy impact, not a click. A sine whose pitch falls 70 → 35 Hz,
  a short band-limited dirt burst (260–1200 Hz) and a low "air" thump under
  120 Hz, all on exponential decays. Weight comes from the pitch drop, not level.
- **beam** — a sustained heat-ray hum: two detuned low saws (53.33 / 54.67 Hz), a
  220 Hz body and a slow tremolo. Every frequency is an integer harmonic of
  1/1.5 s, so the file is **seam-free when looped**; both ends are ramped to zero
  over 100 ms so the loop point can't click. That ramp is a deliberate slow
  breath at the seam, not a defect.
- **horn** — two low horn notes a fifth apart (A2 110 Hz, then E3 164.81 Hz), slow
  raised-cosine attacks, a long shared release, breath noise and a small chiff at
  each entry.
- **awaken** — the machine unfolding out of its crater: a sub-bass sine climbing
  30 → 60 Hz under a five-mode metallic resonance around 300–500 Hz that bends up
  4% as it strains, with a creaking slow AM, over a low rumble and grind; a servo
  whine enters at 1.65 s and climbs 520 → 1850 Hz. It **starts near silent**
  (-93 dBFS over its first 50 ms) and is **at full level when it ends** (last
  100 ms RMS -5.9 dBFS), because it plays under a 3.4 s reveal. The final 6 ms
  ramp to zero is only a stop guard — do not add a fade or a `FadeInTime`.
- **crash** — the hull failing: one huge impact at 55 → 32 Hz with a 1.5 ms
  attack (the file's peak sits at 0.06 s), a broadband crack, a debris tail of
  filtered noise over a low rumble, and four inharmonic metallic clanks at
  0.16 / 0.34 / 0.55 / 0.78 s, each quieter than the last. It **decays to near
  silence** (-59.6 dBFS over its last 100 ms). It is played over a 4.2 s
  collapse and may end before the animation does; that is expected.

## Getting them into Roblox

One-time job, roughly two minutes per file, five files. You need:

- a **verified Roblox account** — verified email (you can't upload assets
  without one), and, for the larger free import quota, **ID verification**;
- the account that **owns** the experience. Audio is private by default: it can
  only be played by experiences owned by the uploader. If TRIPOD lives under a
  group, upload **as the group**, not as your user;
- a little patience for moderation: a new upload is queued and only becomes
  usable once it is approved;
- possibly a few **Robux**. Roblox has charged per audio upload in the past and
  its pricing changes; the current audio docs list free monthly import quotas
  instead (2,000 per 30 days when ID-verified, 100 when not). If your account is
  charged, the upload dialog shows the price **before** you confirm — check it,
  don't assume either way.

### Route A — Creator Dashboard (works with no Studio open)

1. Go to <https://create.roblox.com/dashboard/creations>.
2. In the horizontal navigation select **Development Items**.
3. In the sub-navigation select **Audio**.
4. Click **Upload Asset**. On the Upload Asset page click **Upload**, pick one
   WAV from `assets/audio/`, then fill in **Name** and **Description** (for
   example "Tripod footfall", "Tripod awaken", "Tripod crash").
5. Click **Upload** at the bottom of the page. Repeat for the other four files.

The assets appear in the **Audio** tab and enter the moderation queue. Each one
gets an asset id (a number).

### Route B — Studio Asset Manager

1. Open the place in Studio, then **View → Asset Manager**.
2. Click **Import**.
3. Select all five WAVs from `assets/audio/` and confirm.
4. Wait for the green checkmark and "completed" status on each row.
5. Right-click a row → **Copy ID to Clipboard**.

Studio transcodes on import; if a file is rejected here it is almost always a
bad header or an unsupported format — these five are plain PCM WAV and import
cleanly.

## Where the ids go

Read the id for each asset: in the Dashboard, open the asset — the id is the
number in its URL (`.../asset/<id>/...`); in Studio, **Copy ID to Clipboard**.
Either way you get a **number**. Then edit the `Audio` block in
`src/shared/Config.luau` (currently lines 76–90):

```luau
Audio = {
    Enabled = true,
    -- Sounds bundled with every Roblox client, used wherever the synthesised
    -- WAVs have not been uploaded yet. The beam has no convincing built-in
    -- substitute, so firing stays silent until assets/audio/beam.wav is uploaded.
    UseBuiltInFallback = true,
    Footfall = 0,
    Beam = 0,
    Horn = 0,
    Awaken = 0,
    Crash = 0,
    FootfallVolume = 0.55,
    BeamVolume = 0.4,
    HornVolume = 0.7,
},
```

The five ids to fill are `Footfall`, `Beam`, `Horn`, `Awaken` and `Crash`.

1. Paste each number in place of its `0`. Numbers only — not
   `"rbxassetid://123"`, not a quoted string.
2. `Enabled` is **already true**; you do not need to flip it. With an id at 0
   the bundled fallback (or silence) is used, so ids can be filled in one at a
   time.
3. Run the place and check: a thud on each footfall, a hum while beaming, a horn
   on a wave arrival, the groan under the reveal, the impact under the collapse.

Notes:

- Uploaded ids beat the fallback for that kind. The two new flags are
  `Config.Audio.Awaken` and `Config.Audio.Crash`; the other three are
  `Footfall`, `Beam` and `Horn`.
- Volumes: `FootfallVolume` 0.55, `BeamVolume` 0.4, `HornVolume` 0.7. There is
  no `AwakenVolume` / `CrashVolume`; `Sfx.volumeFor` gives those two a default
  of 0.8. Add fields to Config if they need their own mix level.
- A `Sound` with an id that is still moderating, private to another account, or
  belonging to a group you didn't upload under will fail **silently** — no error
  in the output, just nothing. That is the first thing to check.

## How the sounds are meant to be played

| Asset | `Sound.Looped` | Trigger |
|---|---|---|
| `Config.Audio.Footfall` | `false` | once per planted foot, at the foot position |
| `Config.Audio.Beam` | `true` | start when the beam starts, stop when it stops |
| `Config.Audio.Horn` | `false` | once when a new wave spawns |
| `Config.Audio.Awaken` | `false` | once at the start of the 3.4 s reveal, aligned to t=0 |
| `Config.Audio.Crash` | `false` | once when the collapse begins |

Practical details: a footfall one-shot repeats exactly; nudging `PlaybackSpeed`
to a random 0.95–1.05 per step keeps it from sounding like a metronome. The
awaken must **not** be faded in — it is silent at t=0 by design and full at the
end, so a `FadeInTime` would flatten the whole build.

## Regenerating or changing the assets

The WAVs are generated, deterministic and committed; do not hand-edit the
binaries.

```sh
python3 tools/audio/make_audio.py            # write all five, then read them back and check
python3 tools/audio/make_audio.py --verify   # check the files already on disk
```

The script is standard-library Python only (`wave`, `struct`, `math`, `random`,
`hashlib`), seeded per file, so two runs produce byte-identical output. The
read-back prints frame count, duration, peak, peak dBFS, RMS, first/last sample,
head/tail level and byte size for each file, and fails on clipping above
-0.5 dBFS, a wrong channel count, rate or duration, a loop seam that isn't near
zero — and, for the two cinematic sounds, on an awaken that starts too loud or
does not end at full level, or a crash whose impact is not at the start or that
does not decay to silence. Editing a number in the script and re-running is how a
sound changes; the repo is the source of truth, not the uploaded Roblox asset.

Current checksums (they change if you edit the synthesis):

```
1e2ef046f85a263d6ae53f46c010d95ade551f2e1dc20ec4253345ae5a4b0221  footfall.wav
e376fa732191f9bee7078c57dc479859cea8f69bfe0df1a8f088e8d5d8659b7c  beam.wav
845803d70376e0f68ac528cd20b80a234b111e5efec09816daab13ecc5f56fe5  horn.wav
867c62f9e5064be1d9eec5e58c3607477f461543a653f275e3e5ac8aca537ad9  awaken.wav
257876f1e438ebefecd992547dda5509e1a279fc7ff8c7889befa72335b62a08  crash.wav
```

If you re-upload after regenerating, the old asset ids keep working — the
uploaded copy does not track the file on disk. You have to upload again and
update the ids.
