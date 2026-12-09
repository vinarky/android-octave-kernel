#!/usr/bin/env bash
set -euo pipefail

OCTAVE_VER="${OCTAVE_VER:-9.4.0}"
DEPS_PREFIX="${DEPS_PREFIX:-$HOME/android-octave-deps}"
DIST_DIR="${DIST_DIR:-$HOME/octave-android-dist}"
WORK_DIR="/tmp/octave-src"
NPROC="$(nproc)"

mkdir -p "$WORK_DIR" "$DIST_DIR"
cd "$WORK_DIR"

if [ ! -d "octave-${OCTAVE_VER}" ]; then
  curl -fSL --retry 3 "https://ftpmirror.gnu.org/octave/octave-${OCTAVE_VER}.tar.xz" -o octave.tar.xz
  tar -xf octave.tar.xz
  rm -f octave.tar.xz
fi

cd "octave-${OCTAVE_VER}"
mkdir -p build && cd build

export CC="$TOOLCHAIN_WRAPPER_CC"
export CXX="$TOOLCHAIN_WRAPPER_CXX"
export F77="$FC"
export FC="$FC"
export AR="$NDK_TOOLCHAIN/bin/llvm-ar"
export RANLIB="$NDK_TOOLCHAIN/bin/llvm-ranlib"
export STRIP="$NDK_TOOLCHAIN/bin/llvm-strip"
export PKG_CONFIG_PATH="$DEPS_PREFIX/lib/pkgconfig"

export CFLAGS="-O2 -fPIC -mno-outline-atomics -I$DEPS_PREFIX/include"
export CXXFLAGS="-O2 -fPIC -mno-outline-atomics -I$DEPS_PREFIX/include"
export FFLAGS="-O2 -fPIC"
export CPPFLAGS="-I$DEPS_PREFIX/include"
export LDFLAGS="-L$DEPS_PREFIX/lib -L$GFORTRAN_LIBDIR -Wl,-rpath,\$ORIGIN/../lib -Wl,-rpath,\$ORIGIN/../../lib"
export LIBS="-lgfortran -ltinfo -lm"

../configure \
  --host=aarch64-linux-android \
  --prefix=/usr \
  --enable-shared \
  --disable-static \
  --disable-docs \
  --disable-java \
  --without-qt \
  --without-fltk \
  --without-opengl \
  --without-x \
  --without-hdf5 \
  --without-curl \
  --without-suitesparse \
  --without-qhull \
  --without-arpack \
  --without-qrupdate \
  --without-magick \
  --with-blas="-lopenblas" \
  --with-lapack="-lopenblas" \
  --with-pcre2-includedir="$DEPS_PREFIX/include" \
  --with-pcre2-libdir="$DEPS_PREFIX/lib" \
  --with-fftw3-includedir="$DEPS_PREFIX/include" \
  --with-fftw3-libdir="$DEPS_PREFIX/lib" \
  --with-fftw3f-includedir="$DEPS_PREFIX/include" \
  --with-fftw3f-libdir="$DEPS_PREFIX/lib" \
  --with-glpk-includedir="$DEPS_PREFIX/include" \
  --with-glpk-libdir="$DEPS_PREFIX/lib" \
  --with-z-includedir="$DEPS_PREFIX/include" \
  --with-z-libdir="$DEPS_PREFIX/lib" \
  --with-bz2-includedir="$DEPS_PREFIX/include" \
  --with-bz2-libdir="$DEPS_PREFIX/lib" \
  ac_cv_func_mmap_fixed_mapped=yes \
  gl_cv_func_working_mktime=yes

# Ensure gnulib nstrftime.c has mktime_z declared/mapped under Clang 18+ (must stay after <config.h>)
if ! grep -q "mktime_z" libgnu/time.h 2>/dev/null; then
  if grep -q "time_rz.lo" libgnu/Makefile 2>/dev/null; then
    sed -i '/#include <config.h>/a #include <time.h>\ntime_t mktime_z(void *, struct tm *);' ../libgnu/nstrftime.c
  else
    sed -i '/#include <config.h>/a #define mktime_z(tz, tm) mktime(tm)' ../libgnu/nstrftime.c
  fi
fi

make -j"$NPROC"
make install DESTDIR="$DIST_DIR"

# Strip binaries/libs to keep package compact
find "$DIST_DIR" -type f \( -name "*.so*" -o -path "*/bin/*" \) -exec "$STRIP" --strip-unneeded {} + 2>/dev/null || true

# Verify ELF architecture
file "$DIST_DIR/usr/bin/octave-cli"*
readelf -h "$DIST_DIR/usr/bin/octave-cli-${OCTAVE_VER}" | grep -E "Machine|Class" || true
