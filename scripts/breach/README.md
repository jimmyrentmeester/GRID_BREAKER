# BREACH reference engine

`engine.mjs` is the JavaScript twin of `Core/Engine/BreachEngine.swift`. It exists so
balance can be tuned with thousands of bot runs in seconds, without Xcode.

```
node scripts/breach/sim.mjs                                              # bot medians per skill level
node scripts/breach/golden.mjs scripts/enginecheck/breach_golden.json    # re-record the traces
scripts/enginecheck/run.sh breach                                        # Swift must replay them exactly
```

`daily.mjs` adds the daily hack: a seed per layer and per draft, the standard deck and the seven weekday rules.

```
node scripts/breach/daily-sim.mjs 40                                     # bots on every weekday rule
node scripts/breach/daily-golden.mjs scripts/enginecheck/daily_golden.json
scripts/enginecheck/run.sh daily
```

`protocol.mjs` strings the campaign's jobs together into a Protocol run.

```
node scripts/breach/protocol-sim.mjs 40                                  # bots, new player and everything unlocked
node scripts/breach/protocol-golden.mjs scripts/enginecheck/protocol_golden.json
scripts/enginecheck/run.sh protocol
```

`charges-pace.mjs` shows how fast a new player fills the rap sheet, with the goals straight from `Charge.swift`.

```
node scripts/breach/charges-pace.mjs 24 30                               # 24 players per skill, 30 runs each
```

Change a number or rule in both engines, re-record, then run the check. The traces hold
raw inputs plus checkpoints, so any drift between the two shows up with the step it starts at.
