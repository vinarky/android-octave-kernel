#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -f "$SCRIPT_DIR/android-octave-env.sh" ]; then
  source "$SCRIPT_DIR/android-octave-env.sh"
fi

command -v octave >/dev/null
command -v gnuplot >/dev/null
command -v gs >/dev/null

OUT_DIR="$(mktemp -d "${TMPDIR:-${HOME:?HOME must be set}}/octave-graphics.XXXXXX")"
trap 'rm -rf "$OUT_DIR"' EXIT

STARTUP_STDERR="$OUT_DIR/startup.stderr"
octave --no-gui --quiet --eval 'available_graphics_toolkits();' 2>"$STARTUP_STDERR"
if [ -s "$STARTUP_STDERR" ]; then
  cat "$STARTUP_STDERR" >&2
  echo "Octave emitted a message on stderr during startup" >&2
  exit 1
fi

OUT_DIR="$OUT_DIR" octave --no-gui --quiet --eval '
  toolkits = available_graphics_toolkits();
  assert(any(strcmp(toolkits, "gnuplot")), "gnuplot graphics toolkit is unavailable");
  graphics_toolkit("gnuplot");
  f = figure("visible", "off");
  plot(1:10, (1:10).^2);
  out = getenv("OUT_DIR");
  print(f, fullfile(out, "plot.png"), "-dpng");
  print(f, fullfile(out, "plot.jpg"), "-djpg");
  print(f, fullfile(out, "plot.gif"), "-dgif");
  print(f, fullfile(out, "plot.svg"), "-dsvg");
  print(f, fullfile(out, "plot.pdf"), "-dpdf");
  print(f, fullfile(out, "plot.eps"), "-deps");
  print(f, fullfile(out, "plot.ps"), "-dps");
  saveas(f, fullfile(out, "saveas.svg"));
  close(f);
'

for format in png jpg gif svg pdf eps ps; do
  test -s "$OUT_DIR/plot.$format" || {
    echo "Missing or empty plot.$format export" >&2
    exit 1
  }
done
test -s "$OUT_DIR/saveas.svg"
