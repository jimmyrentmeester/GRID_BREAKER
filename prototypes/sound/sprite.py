"""Join the app's effect files into one file for the web, with a list of where each starts."""
import json
import sys
from pathlib import Path

import numpy as np
import soundfile as sf

parts, index, at = [], {}, 0
for path in sorted(p for p in Path(sys.argv[1]).iterdir() if p.suffix in (".flac", ".wav")):
    x, sr = sf.read(path, dtype="int16")
    index[path.stem] = [at, len(x)]
    parts += [x, np.zeros((441, 2), "int16")]
    at += len(x) + 441
sf.write(Path(sys.argv[2]) / "sfx.flac", np.concatenate(parts), sr, subtype="PCM_16")
(Path(sys.argv[2]) / "sfx.json").write_text(json.dumps(index))
