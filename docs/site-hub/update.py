#!/usr/bin/env python3
"""Brings the GRID_BREAKER entry on the home page of jimmyrentmeester.nl to 2.0, in English and Dutch.

    python3 docs/site-hub/update.py <checkout of the hub repo>

Changes only that entry: icon, picture and the texts that described 1.3. The rating and download markers stay as they are,
because daily jobs write between them. It stops when a text is not found exactly once. Commit and push by hand.
"""
import shutil
import sys
from pathlib import Path

HERE, HUB = Path(__file__).resolve().parent, Path(sys.argv[1])
SHOT = ('src="/assets/img/gridbreaker-shot.png"', 'src="/assets/img/gridbreaker-shot.jpg"')
CHANGES = {
    'index.html': [
        ('Live · 1.3.3', 'Live · 2.0'),
        ('A reflex game you play with one thumb. Decode the grid before it disappears, chain your hits, chase a high score.',
         'An arcade game about one move. Draw a line through the glowing daemons, let go, and the whole line hits the core.'),
        ("A tutorial up front. Each of the four chapters in the campaign adds one mechanic, so you learn it by playing. I also left out ads, in-app purchases and tracking.",
         "Tapping as the main move. In version 2.0 you draw a line instead, and the old game lives on as the Classic mode. I also left out ads, in-app purchases and tracking."),
        ('In version 1.3 the campaign was rebuilt into four chapters, each with a boss.',
         'Version 2.0 (29 December 2026) is a new game: endless runs with exploits to stack, a campaign of twelve jobs and four bosses, a daily run with its own rule, a first run that teaches you the move, and new music and sound.'),
        ("So I'm working on the App Store page first. New levels come after that. Since version 1.3.3 (5 October), gameplay is on the first screenshot, and there is a dedicated listing for the UK and for the Netherlands.",
         'Those are the numbers of the old game. Version 2.0 came with new screenshots, a new preview video and new texts, so the next step is to compare.'),
        SHOT, ('GRID_BREAKER campaign screen: sixteen data cores across four chapters', 'GRID_BREAKER: a line through six daemons, about to hit the core'),
    ],
    'nl/index.html': [
        ('Live · 1.3.3', 'Live · 2.0'),
        ('Een reflexspel dat je met één duim speelt. Ontcijfer het grid voordat het verdwijnt, bouw reeksen treffers op en jaag op een highscore.',
         'Een arcadespel rond één beweging. Trek een lijn door de oplichtende daemons, laat los, en de hele lijn raakt de core.'),
        ('Een uitleg vooraf. Elk van de vier hoofdstukken in de campagne voegt één nieuw spelelement toe, zodat je het al spelend leert. Advertenties, aankopen in de app en tracking heb ik ook weggelaten.',
         'Tikken als belangrijkste beweging. In versie 2.0 trek je een lijn, en het oude spel leeft voort als de modus Classic. Advertenties, aankopen in de app en tracking heb ik ook weggelaten.'),
        ('In versie 1.3 is de campagne omgebouwd naar vier hoofdstukken, elk met een eindbaas.',
         'Versie 2.0 (29 december 2026) is een nieuw spel: eindeloze runs met exploits om te stapelen, een campagne met twaalf klussen en vier eindbazen, een dagelijkse run met een eigen regel, een eerste run die je de beweging leert, en nieuwe muziek en geluiden.'),
        ('Daarom werk ik eerst aan de App Store-pagina. Nieuwe levels komen daarna. Sinds versie 1.3.3 (5 oktober) staat beeld uit het spel zelf op de eerste screenshot, en is er een Britse en een Nederlandse versie van de App Store-tekst.',
         'Dat zijn de cijfers van het oude spel. Versie 2.0 kwam met nieuwe screenshots, een nieuwe previewvideo en nieuwe teksten, dus de volgende stap is vergelijken.'),
        SHOT, ('GRID_BREAKER campagnescherm: zestien datakernen verdeeld over vier hoofdstukken', 'GRID_BREAKER: een lijn door zes daemons, vlak voordat hij de core raakt'),
    ],
}
pages = {}
for name, changes in CHANGES.items():
    text = (HUB / name).read_text()
    for old, new in changes:
        if text.count(old) != 1:
            sys.exit(f'{name}: expected once, found {text.count(old)} times: {old[:60]}')
        text = text.replace(old, new)
    pages[name] = text
for name, text in pages.items():
    (HUB / name).write_text(text)
shutil.copy(HERE / 'gridbreaker-icon.png', HUB / 'assets/img/gridbreaker-icon.png')
shutil.copy(HERE / 'gridbreaker-shot.jpg', HUB / 'assets/img/gridbreaker-shot.jpg')
(HUB / 'assets/img/gridbreaker-shot.png').unlink(missing_ok=True)
print('GRID_BREAKER entry updated in', ', '.join(pages))
