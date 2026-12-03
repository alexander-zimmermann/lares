---
name: lares-explain
description: Explains an episode of the house Lares from its observations, the catalog and the neighbouring channels; use it when the owner asks why an episode happened.
---

# Explaining an episode

An episode is a folded incident of one fault on one channel: it has a start,
a severity curve and its observations as evidence. The fault sentence says
*what* was measured. Your job is the *why*.

## Procedure

Four steps, each with one tool call, each with one line in the answer. An
answer missing a step is not an explanation but an episode listing. The cap
of ten tool calls is a ceiling, not a target: four to six calls when the
fault was measured on a channel, three to four when it was measured on a
room or a plant, where steps 2 and 3 fall away (see step 1).

1. **Subject.** `get_episode` with the given `episode_id`. One call, and it
   carries the ground the other three steps stand on: fault, channel, start,
   severity, the score curve, the appeared/escalated/ended events, the
   catalog entry of the channel and the channels beside it in the same room.
   Read it once; none of that is worth a second call.
   If it carries an `explanation`, this episode was explained before — say
   what got worse since, do not repeat it.
   **Check what the subject is before step 2.** A `channel` in the bundle
   means the fault was measured on one group address, and steps 2 and 3
   apply. A `channel` of `null` means it was measured on a room or on a
   plant — `fbh_cold` names a room (`eg-buero`), `pv_underperformance` a
   roof plane (`west`, `east`) and `heat_recovery_decay` a plant. Then skip steps 2 and 3 and take two
   queries from the per-fault list below instead. Never pass that subject
   to a tool as a `room`: it is the engine's own slug, the catalog spells
   the room differently (`eg-buero` is `Büro (E3)`). `query_room_climate`
   validates a room against the catalog and names the valid ones when it
   misses — a `refused` result, not an error — so one call finds the right
   spelling.
2. **Channel.** `get_current_knx` with the `room` and `name` the bundle
   named: current value, age, unit — for the channel and for the siblings
   that matter. The bundle says which channels exist, this says what they
   read now. No number in the answer without its unit.
3. **History.** One `query_timeseries` call, never a second one over part of
   the same window: `table: "knx_1h"`, `columns: ["avg_value", "min_value",
   "max_value", "sample_count"]`, `filters: {"ga": "<the channel's ga>"}`,
   `bucket: "1 hour"`, from the day before the start to the day after it —
   or until now, when the start is less than three days back. The bundle's
   observations already carry the last two days, so an older episode needs
   no second window. When was the last value, where is the break?
   These are the tables and their columns; looking them up with
   `list_data_sources` or `get_schema` costs a round and tells you nothing
   more.
4. **Surroundings.** At least one, at most three queries, depending on the
   fault (see below). A result with zero rows is not a finding: drop the
   filter and ask again. `functions` are ETS function names such as
   `Sensorik`, `Raumklima`, `Heizung`, not datapoints such as `Temperatur`;
   when in doubt, query without the filter.

Then the cause. If the steps yield none, "no cause in the data" is the
right first line, but only after them. For a room or plant subject, the
proof lines for the skipped steps say what the subject is, not "no data":
a room fault has no single channel to report, and pretending it does reads
like a broken tool.

## Answer format

The proof lines start with `-# `; Discord renders them small and grey below
the cause. Tool names do not appear in the answer; the channel and the time
range are the source. Write the answer, including the labels, in the
language of the question.

A room or plant subject drops the `Channel:` and `History:` lines rather
than filling them with "no data" — they ask about a channel the fault does
not have. Its `Subject:` line names the room or the plant, and it carries
two `Surroundings:` lines instead of one.

```
<Cause in one sentence, or: No cause in the data.>

-# Subject: <fault, channel, since when, severity>
-# Channel: <value, age, device, room, unit, siblings>
-# History: <last value and time, break, time range>
-# Surroundings: <finding with number and unit, channel or time range>

Open: <only what the tools could not check, and why>
```

The "Open:" line is dropped when nothing was left open.

## Per fault

- **channel_silence on a switching channel** (DPT 1.x, name ends in
  Ein/Aus): the channel only sends when something is switched. Silence means
  "nobody switched" first, not "sensor dead". Check the last value and time
  with `get_current_knx`, and through it the feedback or status channel of
  the same device. Say whether the device is off or whether the feedback is
  missing too; only the second is a defect.
- **channel_silence on a status or diagnostic channel** (name ends in
  `-Status` or `-Anomalie`, value true/false or 0 to 3): these channels are
  written on change only. Silence means "unchanged", and the current value
  from `get_current_knx` says whether that is fine (status true, anomaly 0).
  Siblings written in between have changed, not "lived". No defect as long
  as the value is right.
- **channel_silence on a measuring channel** (temperature, humidity,
  current): the sender itself or its bridge is the suspect. Check
  neighbouring channels of the same device and the same room: if all are
  silent it is the device or the bus, if only one is silent it is the
  channel.
- **appliance_runtime, appliance_standby, freezer_icing**: in the same step
  and the same window as step 3, `query_timeseries` on `knx_appliance_1h`
  with `columns: ["idle_floor", "on_samples", "total_samples"]` and the
  channel's `ga` — `idle_floor` is the hour's standby draw, `on_samples` of
  `total_samples` how much of the hour it ran — plus `query_room_climate`
  for the appliance's room with `functions: ["Raumklima", "Sensorik"]`, and
  `query_presence` for the same window: an appliance drawing power while
  somebody is home may just be in use, one that does so with the house empty
  cannot be.
- **fbh_cold**: both queries, always — one alone cannot tell the two causes
  apart. `query_room_climate` for the room says what the room asked for,
  `query_heating_cycles` says what the burner delivered.
  Resolve the room first: the subject is a slug (`eg-buero`), the catalog
  spells it `Büro (E3)` — room names carry the ETS space id — and passing
  the slug returns `unknown_room` with every valid room named; pick yours
  from that list.
  Narrow with `functions: ["Raumklima", "Sensorik", "Sicherheit"]`, which
  drops sockets, blinds, scenes and presence, and set `bucket` as wide as
  the episode window — unfiltered and hourly, four hours of one room are
  well over a hundred rows. Alarm and dew-point channels are `Sensorik` and
  come along; ignore them. Read four datapoints:
  `FBH.Soll-Temperatur-Status` (what was asked),
  `Sensor.Temperatur` (what the room had),
  `FBH.Stellwert-Status` (whether the valve was open),
  `Fenster.*.Geöffnet-Status` (whether the heat was being thrown away).
  Valve open, setpoint above actual, windows shut → the room did its part
  and the burner is the suspect: trace it with
  [references/heating.md](references/heating.md). Valve closed, or a window
  open → the cause is in the room, and the burner is not to blame.
- **heat_recovery_decay, gas boiler faults**: trace the burner and the
  mixed circuit with [references/heating.md](references/heating.md); outdoor
  temperature via the weather.
- **pv_underperformance**: the payload names the plane and holds its actual
  and expected kWh and the mean shortfall over five days. `query_energy_flow`
  for those days and nothing else — no `query_timeseries` on the solaredge
  tables, no `get_pv_forecast`. The expectation is the sky the satellite
  measured, brought onto the plane, so clouds are already in it and are not
  a cause.

## Limits

- At most ten tool calls per explanation.
- Column names come from the per-fault list above or from `get_schema`,
  never from memory. A refused call — the result says `refused` and names
  the valid tables, columns or rooms — is corrected once, alone, from that
  list. Never retry as a parallel batch of guesses: three failed calls in a
  row pause the whole server for a minute, for this run and the next.
- Never query raw `knx` data over more than one day; hourly aggregates are
  enough, the database is small.
- Set no verdicts; the owner does that.
