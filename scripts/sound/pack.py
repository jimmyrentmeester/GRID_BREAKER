"""Give every loop a margin of itself on both ends before it is compressed.

MP3 decoders add a delay that differs per platform. Because the loop keeps repeating
past both ends, any stretch of exactly N bars taken from the middle still loops without
a seam, whatever that delay is, and all layers shift by the same amount.
"""
import sys
from pathlib import Path

import numpy as np
import soundfile as sf

MARGIN = 8_192

if __name__ == "__main__":
    work = Path(sys.argv[1])
    (work / "loops").mkdir(exist_ok=True)
    for path in sorted((work / "music").glob("*.wav")):
        x, sr = sf.read(path)
        sf.write(work / "loops" / path.name, np.concatenate([x[-MARGIN:], x, x[:MARGIN]]), sr, subtype="PCM_24")
