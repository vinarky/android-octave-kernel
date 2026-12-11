#!/usr/bin/env bash
set -euo pipefail

DEPS_PREFIX="${DEPS_PREFIX:-$HOME/android-octave-deps}"
WORK_DIR="/tmp/octave-deps-build"
mkdir -p "$DEPS_PREFIX/lib" "$DEPS_PREFIX/include" "$WORK_DIR"

NPROC="$(nproc)"
HOST="aarch64-linux-android"
COMMON_CFLAGS="-O2 -fPIC -mno-outline-atomics -I$DEPS_PREFIX/include"
COMMON_LDFLAGS="-L$DEPS_PREFIX/lib"

export CC="$TOOLCHAIN_WRAPPER_CC"
export CXX="$TOOLCHAIN_WRAPPER_CXX"
export AR="$NDK_TOOLCHAIN/bin/llvm-ar"
export RANLIB="$NDK_TOOLCHAIN/bin/llvm-ranlib"
export STRIP="$NDK_TOOLCHAIN/bin/llvm-strip"
export PKG_CONFIG_PATH="$DEPS_PREFIX/lib/pkgconfig"

if [ ! -f "$DEPS_PREFIX/.deps_done" ]; then
  # 1. zlib
  if [ ! -f "$DEPS_PREFIX/lib/libz.a" ]; then
    echo "=== Building zlib ==="
    cd "$WORK_DIR"
    curl -fSL --retry 3 "https://github.com/madler/zlib/releases/download/v1.3.1/zlib-1.3.1.tar.gz" -o zlib.tar.gz
    tar -xzf zlib.tar.gz && cd zlib-1.3.1
    CFLAGS="$COMMON_CFLAGS" CHOST="$HOST" ./configure --prefix="$DEPS_PREFIX" --static
    make -j"$NPROC" && make install
  fi

  # 2. bzip2
  if [ ! -f "$DEPS_PREFIX/lib/libbz2.a" ]; then
    echo "=== Building bzip2 ==="
    cd "$WORK_DIR"
    curl -fSL --retry 3 "https://sourceware.org/pub/bzip2/bzip2-1.0.8.tar.gz" -o bzip2.tar.gz
    tar -xzf bzip2.tar.gz && cd bzip2-1.0.8
    make -j"$NPROC" CC="$CC" AR="$AR" RANLIB="$RANLIB" CFLAGS="$COMMON_CFLAGS -D_FILE_OFFSET_BITS=64" libbz2.a
    cp -f bzlib.h "$DEPS_PREFIX/include/"
    cp -f libbz2.a "$DEPS_PREFIX/lib/"
  fi

  # 3. pcre2
  if [ ! -f "$DEPS_PREFIX/lib/libpcre2-8.a" ]; then
    echo "=== Building pcre2 ==="
    cd "$WORK_DIR"
    curl -fSL --retry 3 "https://github.com/PCRE2Project/pcre2/releases/download/pcre2-10.44/pcre2-10.44.tar.gz" -o pcre2.tar.gz
    tar -xzf pcre2.tar.gz && cd pcre2-10.44
    ./configure --host="$HOST" --prefix="$DEPS_PREFIX" --disable-shared --enable-static \
      --enable-pcre2-8 --enable-jit CFLAGS="$COMMON_CFLAGS" LDFLAGS="$COMMON_LDFLAGS"
    make -j"$NPROC" && make install
  fi

  # 4. ncurses (needed by readline)
  if [ ! -f "$DEPS_PREFIX/lib/libncurses.a" ]; then
    echo "=== Building ncurses ==="
    cd "$WORK_DIR"
    curl -fSL --retry 3 "https://ftp.gnu.org/gnu/ncurses/ncurses-6.5.tar.gz" -o ncurses.tar.gz
    tar -xzf ncurses.tar.gz && cd ncurses-6.5
    ./configure --host="$HOST" --prefix="$DEPS_PREFIX" --without-shared --with-normal \
      --without-debug --without-ada --without-cxx-binding --without-tests --without-progs \
      --enable-widec --with-termlib CFLAGS="$COMMON_CFLAGS" LDFLAGS="$COMMON_LDFLAGS"
    make -j"$NPROC" && make install.libs install.includes
    ln -sf libncursesw.a "$DEPS_PREFIX/lib/libncurses.a" || true
    ln -sf libtinfow.a "$DEPS_PREFIX/lib/libtinfo.a" || true
  fi

  # 5. readline
  if [ ! -f "$DEPS_PREFIX/lib/libreadline.a" ]; then
    echo "=== Building readline ==="
    cd "$WORK_DIR"
    curl -fSL --retry 3 "https://ftp.gnu.org/gnu/readline/readline-8.2.tar.gz" -o readline.tar.gz
    tar -xzf readline.tar.gz && cd readline-8.2
    ./configure --host="$HOST" --prefix="$DEPS_PREFIX" --disable-shared --enable-static \
      bash_cv_wcwidth_broken=no CFLAGS="$COMMON_CFLAGS" LDFLAGS="$COMMON_LDFLAGS"
    make -j"$NPROC" SHLIB_LIBS="-ltinfo" && make install
  fi

  # 6. FFTW3 (double + single)
  if [ ! -f "$DEPS_PREFIX/lib/libfftw3.a" ]; then
    echo "=== Building fftw3 (double & float) ==="
    cd "$WORK_DIR"
    curl -fSL --retry 3 "https://www.fftw.org/fftw-3.3.10.tar.gz" -o fftw.tar.gz
    tar -xzf fftw.tar.gz && cd fftw-3.3.10
    ./configure --host="$HOST" --prefix="$DEPS_PREFIX" --disable-shared --enable-static \
      --enable-neon CFLAGS="$COMMON_CFLAGS" LDFLAGS="$COMMON_LDFLAGS"
    make -j"$NPROC" && make install
    make distclean
    ./configure --host="$HOST" --prefix="$DEPS_PREFIX" --disable-shared --enable-static \
      --enable-float --enable-neon CFLAGS="$COMMON_CFLAGS" LDFLAGS="$COMMON_LDFLAGS"
    make -j"$NPROC" && make install
  fi

  # 7. OpenBLAS (static with -fPIC, sequential libs + netlib + install)
  if [ ! -f "$DEPS_PREFIX/lib/libopenblas.a" ]; then
    echo "=== Building OpenBLAS ==="
    cd "$WORK_DIR"
    curl -fSL --retry 3 "https://github.com/OpenMathLib/OpenBLAS/releases/download/v0.3.29/OpenBLAS-0.3.29.tar.gz" -o openblas.tar.gz
    tar -xzf openblas.tar.gz && cd OpenBLAS-0.3.29
    OB_ARGS=(
      TARGET=ARMV8
      HOSTCC=gcc
      CC="$CC"
      FC="$FC"
      AR="$AR"
      RANLIB="$RANLIB"
      NO_SHARED=1
      NO_CBLAS=0
      NO_LAPACK=0
      USE_THREAD=1
      NUM_THREADS=8
      CFLAGS="$COMMON_CFLAGS"
      FFLAGS="-O2 -fPIC"
      EXTRALIB="-L$GFORTRAN_LIBDIR -lgfortran -lm"
      PREFIX="$DEPS_PREFIX"
    )
    make -j"$NPROC" "${OB_ARGS[@]}" libs
    make -j1 "${OB_ARGS[@]}" netlib
    make -j1 "${OB_ARGS[@]}" install
  fi

  # 8. GLPK
  if [ ! -f "$DEPS_PREFIX/lib/libglpk.a" ]; then
    echo "=== Building GLPK ==="
    cd "$WORK_DIR"
    curl -fSL --retry 3 "https://ftp.gnu.org/gnu/glpk/glpk-5.0.tar.gz" -o glpk.tar.gz
    tar -xzf glpk.tar.gz && cd glpk-5.0
    ./configure --host="$HOST" --prefix="$DEPS_PREFIX" --disable-shared --enable-static \
      CFLAGS="$COMMON_CFLAGS" LDFLAGS="$COMMON_LDFLAGS"
    make -j"$NPROC" && make install
  fi

  touch "$DEPS_PREFIX/.deps_done"
fi

echo "=== Dependencies ready ==="
ls -lh "$DEPS_PREFIX/lib/"


# Build libpng for Gnuplot PNG image driver support
echo "=================================================="
echo "Building libpng 1.6.43..."
echo "=================================================="
if [ ! -f "$DEPS_PREFIX/lib/libpng16.so" ]; then
    curl -fSLk --retry 3 "https://downloads.sourceforge.net/project/libpng/libpng16/1.6.43/libpng-1.6.43.tar.gz" -o libpng.tar.gz
    tar -xf libpng.tar.gz && cd libpng-1.6.43
    ./configure         --host=aarch64-linux-android         --prefix="$DEPS_PREFIX"         --enable-shared         --disable-static         CPPFLAGS="-I$DEPS_PREFIX/include"         LDFLAGS="-L$DEPS_PREFIX/lib"
    make -j"$NPROC" && make install
    cd .. && rm -rf libpng*
fi
