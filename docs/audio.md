# Audio

Three sound assets for the slice, plus the exact steps to get them into Roblox.
The game is **silent by design until they are uploaded**: Roblox cannot play a
sound that has no uploaded asset behind it, and `Config.Audio.Enabled` is `false`
with all three ids at `0`. Nothing in this repository can change that from a
terminal — the upload needs a logged-in Roblox account.

| File | Duration | Frames | Peak | Bytes | Used for |
|---|---|---|---|---|---|
| `assets/audio/footfall.wav` | 0.450 s | 19,845 | 0.8912 (-1.00 dBFS) | 39,734 | one-shot, each planted leg |
| `assets/audio/beam.wav` | 1.500 s | 66,150 | 0.6776 (-3.38 dBFS) | 132,344 | looped, heat-ray/beam hum |
| `assets/audio/horn.wav` | 2.500 s | 110,250 | 0.7943 (-2.00 dBFS) | 220,544 | one-shot, a new wave arriving |

All three are 44.1 kHz, 16-bit, mono PCM — inside Roblox's import limits
(≤48 kHz, mono or stereo, ≤20 MB, ≤7 min). None of them clip: the loudest sample
in the loudest file sits 1 dB below full scale.

What they are:

- **footfall** — a heavy impact, not a click. A sine whose pitch falls 70 → 35 Hz,
  a short band-limited dirt burst (260–1200 Hz) and a low "air" thump under
  120 Hz, all on exponential decays. Weight comes from the pitch drop, not level.
- **beam** — a sustained heat-ray hum: two detuned low saws (53.33 / 54.67 Hz),
  a 220 Hz body and a slow tremolo. Every frequency is an integer harmonic of
  1/1.5 s, so the file is **seam-free when looped**; both ends are also ramped to
  zero over 100 ms so the loop point can't click. That ramp is a deliberate slow
  breath at the seam, not a defect.
- **horn** — two low horn notes a fifth apart (A2 110 Hz, then E3 164.81 Hz),
  slow raised-cosine attacks, a long shared release, breath noise and a small
  chiff at each entry.

## Getting them into Roblox

One-time job, roughly two minutes per file. You need:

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

The files to upload are `assets/audio/footfall.wav`, `beam.wav` and `horn.wav`.

### Route A — Creator Dashboard (works with no Studio open)

1. Go to <https://create.roblox.com/dashboard/creations>.
2. In the horizontal navigation select **Development Items**.
3. In the sub-navigation select **Audio**.
4. Click **Upload Asset**. On the Upload Asset page click **Upload**, pick one
   WAV from `assets/audio/`, then fill in **Name** and **Description** (for
   example "Tripod footfall", "Tripod beam hum", "Tripod arrival horn").
5. Click **Upload** at the bottom of the page. Repeat for the other two files.

The assets appear in the **Audio** tab and enter the moderation queue. Each one
gets an asset id (a number).

### Route B — Studio Asset Manager

1. Open the place in Studio, then **View → Asset Manager**.
2. Click **Import**.
3. Select all three WAVs from `assets/audio/` and confirm.
4. Wait for the green checkmark and "completed" status on each row.
5. Right-click a row → **Copy ID to Clipboard**.

Studio transcodes on import; if a file is rejected here it is almost always a
bad header or an unsupported format — these three are plain PCM WAV and import
cleanly.

## Where the ids go

Read the id for each asset: in the Dashboard, open the asset — the id is the
number in its URL (`.../asset/<id>/...`); in Studio, **Copy ID to Clipboard**.
Either way you get a **number**. Then edit the `Audio` block in
`src/shared/Config.luau` (currently lines 69–77):

```luau
Audio = {
    -- Flip Enabled to true only once the three ids below are real uploads.
    Enabled = false,
    Footfall = 0,   -- <- footfall.wav id
    Beam = 0,       -- <- beam.wav id
    Horn = 0,       -- <- horn.wav id
    FootfallVolume = 0.55,
    BeamVolume = 0.4,
},
```

1. Paste the three numbers in place of the three `0`s. Numbers only — not
   `"rbxassetid://123"`, not a quoted string.
2. When **all three** are real ids, flip `Enabled = true`.
3. Run the place and check: a thud on each footfall, a hum while beaming, a horn
   when a wave arrives. If any sound is silent, see below.

Notes:

- `Config.Audio.Enabled` is the single switch the playback code reads. Leaving
  it `false` means the game stays silent even with the ids filled in — that is
  the intended state until uploads exist.
- `FootfallVolume` and `BeamVolume` already exist. There is **no
  `Config.Audio.HornVolume`** yet; whoever wires the horn has to add one (or
  pick a level) before the horn gets its own mix level.
- A `Sound` with an id that is still moderating, private to another account, or
  belonging to a group you didn't upload under will fail **silently** — no error
  in the output, just nothing. That is the first thing to check.

## How the sounds are meant to be played

| Asset | `Sound.Looped` | Trigger |
|---|---|---|
| `Config.Audio.Footfall` | `false` | once per planted foot, at the foot position |
| `Config.Audio.Beam` | `true` | start when the beam starts, stop when it stops |
| `Config.Audio.Horn` | `false` | once when a new wave spawns |

Practical detail: a footfall one-shot repeats exactly; nudging `PlaybackSpeed`
to a random 0.95–1.05 per step keeps it from sounding like a metronome.

## Regenerating or changing the assets

The WAVs are generated, deterministic and committed; do not hand-edit the
binaries.

```sh
python3 tools/audio/make_audio.py            # write all three, then read them back and check
python3 tools/audio/make_audio.py --verify   # check the files already on disk
```

The script is standard-library Python only (`wave`, `struct`, `math`, `random`,
`hashlib`), seeded per file, so two runs produce byte-identical output — the
`--verify` pass prints frame count, duration, peak, peak dBFS, RMS, first/last
sample, byte size and a SHA-256 for each file and fails on clipping, a wrong
channel count, a wrong rate, a wrong duration or a loop seam that isn't near
zero. Editing a number in the script and re-running is how the sound changes;
the repo is the source of truth, not the uploaded Roblox asset.

Current checksums (they change if you edit the synthesis):

```
1e2ef046f85a263d6ae53f46c010d95ade551f2e1dc20ec4253345ae5a4b0221  footfall.wav
e376fa732191f9bee7078c57dc479859cea8f69bfe0df1a8f088e8d5d8659b7c  beam.wav
845803d70376e0f68ac528cd20b80a234b111e5efec09816daab13ecc5f56fe5  horn.wav
```

If you re-upload after regenerating, the old asset ids keep working — the
uploaded copy does not track the file on disk. You have to upload again and
update the ids.
