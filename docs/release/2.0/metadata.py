#!/usr/bin/env python3
"""App Store texts for GRID_BREAKER 2.0, in one place for en-US, en-GB and nl-NL.

    python3 docs/release/2.0/metadata.py          checks Apple's limits and wasted keywords
    python3 docs/release/2.0/metadata.py --json   also writes metadata.json for the upload

Two parts of the game were still open when this was written. Switch them on when they are in
`main`, run this again, and read the result once more.
"""
import json
import re
import sys
from pathlib import Path

LOADOUT = False         # PR 14: the Loadout replaces the cosmetics shop
PROTOCOL_JOBS = False   # Protocol becomes a run of Takedown jobs

STYLE_EN = ("• LOADOUT: try every line, daemon set, core and palette on a live board, then wear it in every mode. "
            "Some you buy with Credits, some you take from a boss."
            if LOADOUT else
            "• COSMETICS: recolour the whole game and your line, with Credits you earn by playing.")
STYLE_NL = ("• LOADOUT: probeer elke lijn, daemonset, core en kleurenset op een levend bord en draag hem in elke modus. "
            "Sommige koop je met Credits, andere pak je van een eindbaas af."
            if LOADOUT else
            "• COSMETICS: geef het hele spel en je lijn een andere kleur, met Credits die je al spelend verdient.")
PROTOCOL_EN = ("• PROTOCOL: Takedown jobs back to back, a new rule every time, until your RAM runs out."
               if PROTOCOL_JOBS else
               "• PROTOCOL: a tap run under orders. Crack daemons in sequence and purge the red zones before they spread.")
PROTOCOL_NL = ("• PROTOCOL: Takedown-klussen achter elkaar, steeds een andere regel, tot je RAM op is."
               if PROTOCOL_JOBS else
               "• PROTOCOL: een tikrun met opdrachten. Kraak daemons op volgorde en ruim rode zones op voordat ze groeien.")

EN_GB = f"""Draw one line through the daemons. Let go. Watch the core shatter.

GRID_BREAKER is a neon cyberpunk arcade game about one move that keeps getting better. Drag through the glowing daemons, steer around the firewalls, and release: your whole line detonates into the data core. Break it, dive a layer deeper, install an exploit, go again. Your RAM is always running out.

BREACH
• Longer lines hit much harder, but holding on costs RAM. Greed has a price.
• Close a loop for a short circuit. Let go just before a trace fires for a clutch.
• Twelve exploits to draft and stack, so no two runs grow the same way.
• Fill the heat bar for FEVER. Every fourth layer, a Warden is waiting.

TAKEDOWN
• A campaign against four megacorps: twelve jobs and four bosses.
• Every job plays by its own rule. Carry a packet through the grid, crack a combination, stay out of the searchlights, fight in the dark.
• Every job you finish takes away one of the boss's defences. Beat the boss and steal its weapon.

MORE WAYS IN
• DAILY HACK: one run a day, the same for everyone, with its own rule for every weekday. Keep your streak alive.
• MODIFIERS: make Breach harder and earn more Credits.
{PROTOCOL_EN}
• CLASSIC: the original tap mode, still here.

MAKE IT YOURS
• CYBERDECK: permanent upgrades for a bigger RAM buffer, more RAM from every link, ghost charges and longer Fever.
{STYLE_EN}

LOOK AND SOUND
• A live 3D tunnel at the full resolution of your screen, with slow motion when it counts.
• A synthwave soundtrack that builds with your run, and a core that pulses to the beat.

FAIR
• No ads. Nothing to buy. No account. No tracking.
• Plays offline. Game Center leaderboards are optional.
• Respects Reduce Motion, with separate volumes for music and effects.

One line. Make it a long one."""

EN_US = EN_GB.replace("recolour", "recolor").replace("defences", "defenses")

NL = f"""Trek één lijn door de daemons. Laat los. Kijk hoe de core breekt.

GRID_BREAKER is een neon cyberpunk arcadespel rond één beweging die steeds lekkerder wordt. Sleep door de oplichtende daemons, stuur om de firewalls heen en laat los: je hele lijn ontploft in de datacore. Breek hem, duik een laag dieper, installeer een exploit en ga door. Ondertussen loopt je RAM leeg.

BREACH
• Langere lijnen slaan veel harder in, maar vasthouden kost RAM. Hebzucht heeft een prijs.
• Sluit een rondje voor kortsluiting. Laat net voor een trace los voor een clutch.
• Twaalf exploits om te kiezen en te stapelen, dus geen run groeit hetzelfde.
• Vul de hittebalk voor FEVER. Elke vierde laag wacht er een Warden.

TAKEDOWN
• Een campaign tegen vier megacorps: twaalf klussen en vier eindbazen.
• Elke klus heeft een eigen regel. Smokkel een pakketje door het grid, kraak een combinatie, blijf uit de zoeklichten, vecht in het donker.
• Elke klus schakelt één verdediging van de eindbaas uit. Versla de baas en steel zijn wapen.

NOG MEER
• DAILY HACK: één run per dag, voor iedereen gelijk, met een eigen regel per weekdag. Houd je reeks in leven.
• MODIFIERS: maak Breach zwaarder en verdien meer Credits.
{PROTOCOL_NL}
• CLASSIC: de oorspronkelijke tikmodus, nog steeds aanwezig.

MAAK HET VAN JOU
• CYBERDECK: blijvende upgrades voor een grotere RAM-buffer, meer RAM per link, ghost charges en langere Fever.
{STYLE_NL}

BEELD EN GELUID
• Een levende 3D-tunnel op de volle resolutie van je scherm, met slow motion als het erop aankomt.
• Een synthwave-soundtrack die meegroeit met je run, en een core die op de beat meepulseert.

EERLIJK
• Geen reclame. Niets te koop. Geen account. Geen tracking.
• Speelt offline. De ranglijsten van Game Center zijn optioneel.
• Respecteert Verminder beweging, met aparte volumes voor muziek en effecten.

De app is Engelstalig.

Eén lijn. Maak er een lange van."""

NEW_GB = f"""GRID_BREAKER 2.0 is a new game built around one line.

• BREACH: draw a line through the daemons, let go and break the core. Dive deeper and pick a new exploit after every layer.
• TAKEDOWN: a new campaign with four megacorps, twelve jobs that each have their own rule, and four bosses.
• DAILY HACK is now a Breach run with a rule for every weekday. Your streak carries on.
• A live 3D world, slow motion, new sound effects and a soundtrack that follows your run.
• New menus, a new tutorial and a new icon.
{"• The LOADOUT: try every look on a live board. Looks now show in every mode." + chr(10) if LOADOUT else ""}
Coming from 1.3? You keep your Credits, upgrades, cosmetics and scores. The new campaign starts fresh, and Endless is now called Classic."""

NEW_NL = f"""GRID_BREAKER 2.0 is een nieuw spel rond één lijn.

• BREACH: trek een lijn door de daemons, laat los en breek de core. Duik dieper en kies na elke laag een nieuwe exploit.
• TAKEDOWN: een nieuwe campaign met vier megacorps, twaalf klussen met elk een eigen regel, en vier eindbazen.
• DAILY HACK is nu een Breach-run met een regel per weekdag. Je reeks loopt gewoon door.
• Een levende 3D-wereld, slow motion, nieuwe geluidseffecten en een soundtrack die je run volgt.
• Nieuwe menu's, een nieuwe tutorial en een nieuw icoon.
{"• De LOADOUT: probeer elke look op een levend bord. Looks zie je nu in elke modus." + chr(10) if LOADOUT else ""}
Kom je van 1.3? Je houdt je Credits, upgrades, cosmetics en scores. De nieuwe campaign begint leeg, en Endless heet nu Classic."""

PROMO_EN = ("Draw one line, let go, break the core. 2.0 is a new game: Breach runs, a campaign with four bosses, "
            "a daily with its own rule. No ads, nothing to buy.")
PROMO_NL = ("Trek één lijn, laat los, breek de core. 2.0 is een nieuw spel: Breach-runs, een campaign met vier "
            "eindbazen en elke dag een andere regel. Geen reclame.")

# Search reads name, subtitle and keywords together, so no word is worth repeating.
KEYWORDS_EN = "offline,arcade,cyberpunk,hacker,synthwave,swipe,combo,chain,boss,reaction,speed,retro,daily,score"
LISTING = {
    "en-US": dict(name="GRID_BREAKER: Neon Reflex Game", subtitle="Draw-a-line roguelite, no ads",
                  keywords=KEYWORDS_EN, promo=PROMO_EN, description=EN_US,
                  whatsNew=NEW_GB),
    "en-GB": dict(name="Grid Breaker: Neon Reflex Game", subtitle="Draw-a-line roguelite, no ads",
                  keywords=KEYWORDS_EN, promo=PROMO_EN, description=EN_GB, whatsNew=NEW_GB),
    # The Dutch store also reads the en-GB keywords, so these are only Dutch.
    "nl-NL": dict(name="Grid Breaker: Neon Reflex Spel", subtitle="Offline lijnspel, geen reclame",
                  keywords="spelletjes,reactie,snel,verslavend,dagelijks,reflexen,uitdaging,moeilijk,highscore,eindbaas,vegen",
                  promo=PROMO_NL, description=NL, whatsNew=NEW_NL),
}
LIMITS = dict(name=30, subtitle=30, keywords=100, promo=170, description=4000, whatsNew=4000)


def words(text):
    return set(re.findall(r"[^\W_]+", text.lower()))


def problems(listing):
    for field, limit in LIMITS.items():
        if len(listing[field]) > limit:
            yield f"{field} is {len(listing[field]) - limit} too long"
        if "\n\n\n" in listing[field]:
            yield f"{field} has an empty paragraph"
    keywords = listing["keywords"].split(",")
    if any(not k or " " in k for k in keywords):
        yield "keywords: a space or an empty one"
    if len(set(keywords)) != len(keywords):
        yield "keywords: one is in there twice"
    again = set(keywords) & (words(listing["name"]) | words(listing["subtitle"]))
    if again:
        yield f"keywords repeat the name or subtitle: {sorted(again)}"


if __name__ == "__main__":
    bad = False
    for locale, listing in LISTING.items():
        print(locale, " ".join(f"{f} {len(listing[f])}/{n}" for f, n in LIMITS.items()))
        for problem in problems(listing):
            bad = True
            print("   ", problem)
    if bad:
        sys.exit(1)
    if "--json" in sys.argv:
        Path(__file__).with_name("metadata.json").write_text(
            json.dumps(LISTING, ensure_ascii=False, indent=2) + "\n")
