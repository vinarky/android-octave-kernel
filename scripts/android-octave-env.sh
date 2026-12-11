#!/usr/bin/env bash

OCTAVE_PREFIX="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export OCTAVE_PREFIX
export OCTAVE_HOME="$OCTAVE_PREFIX"
export OCTAVE_EXEC_HOME="$OCTAVE_PREFIX"
export PATH="$OCTAVE_PREFIX/bin:$PATH"
export LD_LIBRARY_PATH="$OCTAVE_PREFIX/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export GNUPLOT_DRIVER_DIR="$OCTAVE_PREFIX/libexec/gnuplot/6.0"
export GNUTERM="${GNUTERM:-dumb}"
export GS_LIB="$OCTAVE_PREFIX/share/ghostscript/10.04.0/Resource/Init:$OCTAVE_PREFIX/share/ghostscript/10.04.0/Resource/Font:$OCTAVE_PREFIX/share/ghostscript/10.04.0/lib"
