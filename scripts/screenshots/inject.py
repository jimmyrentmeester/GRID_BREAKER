#!/usr/bin/env python3
"""Puts the screenshot stage (Shot.swift) into a THROWAWAY copy of the app.

    python3 scripts/screenshots/inject.py <copy of the repo>

Every hook replaces one exact piece of code. When the app has changed too much, this stops
with the piece it could not find, so a picture never comes from half a stage.
"""
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
root = Path(sys.argv[1]).resolve()
if root == HERE.parent.parent:
    sys.exit("Refusing to change the repo this script lives in. Give it a copy.")
app = root / "App/GRID_BREAKER"

HOOKS = {
    "UI/Breach/BreachModel.swift": [
        # The bot plays a run.
        ("        scene.slow = Float(tempo.depth)\n        listen()\n        if dt > 0 {\n",
         "        scene.slow = Float(tempo.depth)\n        listen()\n"
         "        if Shot.scene == \"breach\", dt > 0 { Shot.pilot.drive(self, dt) }\n        if dt > 0 {\n"),
        # A fight plays its recorded example, on the full screen with the score and the bars.
        ("        pilot = demo.map(DemoPilot.init)\n",
         "        let staged = demo == nil && Shot.job != nil\n"
         "        let demo = staged ? TakedownDemo.all[job.id] : demo\n        pilot = demo.map(DemoPilot.init)\n"),
        ("        scene.showsFinger = demo != nil\n", "        scene.showsFinger = demo != nil && !staged\n"),
        ("            apply(events)\n        }\n        return scene.frame(Float(dt), snapshot)\n",
         "            apply(events)\n        }\n        if Shot.job != nil { refresh(dt) }\n"
         "        return scene.frame(Float(dt), snapshot)\n"),
    ],
    "UI/RootView.swift": [
        ("    @State private var screen: Screen = .menu\n",
         "    @State private var screen: Screen = [\"campaign\": .campaign, \"breach\": .breach, \"modifiers\": .modifiers,\n"
         "        \"daily\": .dailySetup, \"cyberdeck\": .cyberdeck, \"cosmetics\": .cosmetics, \"scores\": .scores,\n"
         "        \"codex\": .codex][Shot.scene ?? \"\"] ?? (Shot.job == nil ? .menu : .breach)\n"),
        ("    @State private var showBoot = true ", "    @State private var showBoot = Shot.scene == nil "),
        # The looks that the made-up save has earned come without a banner over the menu.
        ("        let new = PrestigeUnlocks.sync(store: store)\n",
         "        let new = PrestigeUnlocks.sync(store: store)\n        if Shot.scene != nil { return }\n"),
        ("            case .breach:\n",
         "            case .breach where Shot.job != nil:\n"
         "                BreachView(job: Shot.job!, loadout: TakedownLoadout(), known: store.breachSeenKinds, onMeet: { _ in },\n"
         "                           taught: [], onTeach: { _ in }, onExit: { screen = .menu }, onFinish: { _, _ in })\n"
         "            case .breach:\n"),
    ],
    "Persistence/GameStore.swift": [
        ("        let data = defaults.data(forKey: key)\n", "        let data = Shot.save ?? defaults.data(forKey: key)\n"),
    ],
    "UI/RapSheet/RapDesk.swift": [
        # The charges of the made-up save are old news: no banner over the title, no "new" on the menu.
        ("        take(store?.updateSheet() ?? [])\n        GameCenterService.shared.mirror(sheet)\n",
         "        take(store?.updateSheet() ?? [])\n        if Shot.scene != nil { markRead() }\n"
         "        GameCenterService.shared.mirror(sheet)\n"),
        ("        guard !filed.isEmpty else { return }\n", "        guard !filed.isEmpty, Shot.scene == nil else { return }\n"),
    ],
    "Services/GameCenterService.swift": [
        # No sign-in sheet over the picture.
        ("        GKLocalPlayer.local.authenticateHandler = ",
         "        guard Shot.scene == nil else { return }\n        GKLocalPlayer.local.authenticateHandler = "),
    ],
}

changed = {}
for name, hooks in HOOKS.items():
    text = (app / name).read_text()
    for old, new in hooks:
        if text.count(old) != 1:
            sys.exit(f"{name}: expected once, found {text.count(old)} times:\n{old}")
        text = text.replace(old, new)
    changed[name] = text
changed["UI/Breach/BreachModel.swift"] += (HERE / "Shot.swift").read_text()
for name, text in changed.items():
    (app / name).write_text(text)
print("Screenshot stage added to", app)
