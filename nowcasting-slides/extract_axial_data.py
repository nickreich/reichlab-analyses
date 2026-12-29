"""Extract the NHSN revision and chain-ladder data embedded in the axial_r2 slide deck.

The axial_r2 deck (Nikhil Lebaka's slides, a single HTML file) embeds its figure data as
`window.DATA.<name> = {...}` script blocks. This script pulls out the parts the nowcasting
slides use and writes them to nowcasting-slides/data/axial_nowcast.json:
  - inputs: Nevada weekly releases vs settled counts, report/settled quantiles by report age
  - mechanics: Nevada reporting triangle, link factors, tail and cumulative factors
  - nowcast_err: newest-week |log error| and bias, as reported vs chain-ladder nowcast
  - nowcast_vs_raw: forecast WIS gain of the nowcast and of an oracle over raw reports

Usage (from the repo root):
  python nowcasting-slides/extract_axial_data.py ~/Downloads/axial_r2-slides.html
"""
import json
import re
import sys
from pathlib import Path

html = Path(sys.argv[1]).expanduser().read_text()


def block(name):
    m = re.search(r"\(window\.DATA \?\?= \{\}\)\." + name + r" = (\{.*?\});\s*</script>", html, re.S)
    return json.loads(m.group(1))


mech = block("mechanics")
out = {
    "inputs": block("inputs"),
    "mechanics": {k: mech[k] for k in ["links", "tail", "factors", "ladder", "place", "ref"]},
    "nowcast_err": block("nowcast_err"),
    "nowcast_vs_raw": block("v2_extra")["nowcast_vs_raw"],
}
Path("nowcasting-slides/data/axial_nowcast.json").write_text(json.dumps(out, indent=1))
print({k: list(v) if isinstance(v, dict) else type(v).__name__ for k, v in out.items()})
