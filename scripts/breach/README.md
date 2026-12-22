# BREACH reference engine

`engine.mjs` is the JavaScript twin of `Core/Engine/BreachEngine.swift`. It exists so
balance can be tuned with thousands of bot runs in seconds, without Xcode.

```
node scripts/breach/sim.mjs                                              # bot medians per skill level
node scripts/breach/golden.mjs scripts/enginecheck/breach_golden.json    # re-record the traces
scripts/enginecheck/run.sh breach                                        # Swift must replay them exactly
```

Change a number or rule in both engines, re-record, then run the check. The traces hold
raw inputs plus checkpoints, so any drift between the two shows up with the step it starts at.
