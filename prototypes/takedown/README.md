# TAKEDOWN prototype

Playable web version of the proposed BREACH campaign (`docs/TAKEDOWN.md`). The rules live in
`scripts/breach/takedown.mjs`; this folder only draws them.

```
node scripts/breach/takedown-sim.mjs 40      # bots play every job, for goals and par times
prototypes/takedown/serve.sh                 # http://localhost:8080
```

Served next to `index.html`: `engine.mjs` and `takedown.mjs` from `scripts/breach`.
