#!/usr/bin/env bash
set -e

# ==============================================================================
# GNU Octave Dependencies & OpenMP Packaging Script for Android ARM64
# Repository: https://github.com/vinarky/android-octave-kernel
# ==============================================================================

WORKSPACE="${WORKSPACE:-$(pwd)}"
DEPS_PREFIX="${DEPS_PREFIX:-$WORKSPACE/deps_prefix}"
BUILD_DIR="$WORKSPACE/build_deps"

mkdir -p "$DEPS_PREFIX/include" "$DEPS_PREFIX/lib" "$BUILD_DIR"
cd "$BUILD_DIR"

CC_CMD="${TOOLCHAIN_WRAPPER_CC:-aarch64-linux-android-clang}"
AR_CMD="${AR:-llvm-ar}"
RANLIB_CMD="${RANLIB:-llvm-ranlib}"

echo "=================================================="
echo "Building Dependencies for GNU Octave..."
echo "=================================================="

# 1. zlib 1.3.1 (from GitHub Release mirror)
if [ ! -f "$DEPS_PREFIX/lib/libz.a" ]; then
    echo "Building zlib..."
    curl -sSLf "https://github.com/madler/zlib/releases/download/v1.3.1/zlib-1.3.1.tar.gz" -o zlib.tar.gz
    tar -xf zlib.tar.gz && cd zlib-1.3.1
    CC="$CC_CMD" ./configure --prefix="$DEPS_PREFIX" --static
    make -j"$(nproc)" install
    cd ..
fi

# 2. bzip2 1.0.8
if [ ! -f "$DEPS_PREFIX/lib/libbz2.a" ]; then
    echo "Building bzip2..."
    curl -sSLf "https://sourceware.org/pub/bzip2/bzip2-1.0.8.tar.gz" -o bzip2.tar.gz
    tar -xf bzip2.tar.gz && cd bzip2-1.0.8
    make -j"$(nproc)" CC="$CC_CMD" AR="$AR_CMD" RANLIB="$RANLIB_CMD" libbz2.a
    cp libbz2.a "$DEPS_PREFIX/lib/"
    cp bzlib.h "$DEPS_PREFIX/include/"
    cd ..
fi

# 3. pcre2 10.44
if [ ! -f "$DEPS_PREFIX/lib/libpcre2-8.a" ]; then
    echo "Building pcre2..."
    curl -sSLf "https://github.com/PCRE2Project/pcre2/releases/download/pcre2-10.44/pcre2-10.44.tar.gz" -o pcre2.tar.gz
    tar -xf pcre2.tar.gz && cd pcre2-10.44
    ./configure --host=aarch64-linux-android --prefix="$DEPS_PREFIX" --enable-static --disable-shared
    make -j"$(nproc)" install
    cd ..
fi

# 4. ncurses 6.5
if [ ! -f "$DEPS_PREFIX/lib/libncurses.a" ]; then
    echo "Building ncurses..."
    curl -sSLf "https://ftpmirror.gnu.org/ncurses/ncurses-6.5.tar.gz" -o ncurses.tar.gz
    tar -xf ncurses.tar.gz && cd ncurses-6.5
    ./configure --host=aarch64-linux-android --prefix="$DEPS_PREFIX" --enable-static --disable-shared --with-termlib --enable-widec
    make -j"$(nproc)" install.libs install.includes
    ln -sf libncursesw.a "$DEPS_PREFIX/lib/libncurses.a" || true
    ln -sf libtinfow.a "$DEPS_PREFIX/lib/libtinfo.a" || true
    cd ..
fi

# 5. readline 8.2
if [ ! -f "$DEPS_PREFIX/lib/libreadline.a" ]; then
    echo "Building readline..."
    curl -sSLf "https://ftpmirror.gnu.org/readline/readline-8.2.tar.gz" -o readline.tar.gz
    tar -xf readline.tar.gz && cd readline-8.2
    ./configure --host=aarch64-linux-android --prefix="$DEPS_PREFIX" --enable-static --disable-shared
    make -j"$(nproc)" SHLIB_LIBS="-ltinfo" && make install
    cd ..
fi

# 6. FFTW3 3.3.10 (Double & Float precision)
if [ ! -f "$DEPS_PREFIX/lib/libfftw3.a" ]; then
    echo "Building FFTW3..."
    curl -sSLf "https://www.fftw.org/fftw-3.3.10.tar.gz" -o fftw.tar.gz
    tar -xf fftw.tar.gz && cd fftw-3.3.10
    ./configure --host=aarch64-linux-android --prefix="$DEPS_PREFIX" --enable-static --disable-shared --enable-neon
    make -j"$(nproc)" install
    make distclean
    ./configure --host=aarch64-linux-android --prefix="$DEPS_PREFIX" --enable-static --disable-shared --enable-float --enable-neon
    make -j"$(nproc)" install
    cd ..
fi

# 7. OpenBLAS 0.3.29
if [ ! -f "$DEPS_PREFIX/lib/libopenblas.a" ]; then
    echo "Building OpenBLAS..."
    curl -sSLf "https://github.com/OpenMathLib/OpenBLAS/archive/refs/tags/v0.3.29.tar.gz" -o openblas.tar.gz
    tar -xf openblas.tar.gz && cd OpenBLAS-0.3.29
    make -j"$(nproc)" TARGET=ARMV8 CC="$CC_CMD" FC="${FC:-aarch64-linux-android-gfortran}" HOSTCC=gcc USE_THREAD=1 NUM_THREADS=8 NO_SHARED=1
    make PREFIX="$DEPS_PREFIX" NO_SHARED=1 install
    cd ..
fi

# 8. GLPK 5.0
if [ ! -f "$DEPS_PREFIX/lib/libglpk.a" ]; then
    echo "Building GLPK..."
    curl -sSLf "https://ftpmirror.gnu.org/glpk/glpk-5.0.tar.gz" -o glpk.tar.gz
    tar -xf glpk.tar.gz && cd glpk-5.0
    ./configure --host=aarch64-linux-android --prefix="$DEPS_PREFIX" --enable-static --disable-shared
    make -j"$(nproc)" install
    cd ..
fi

echo "=================================================="
echo "Packaging OpenMP Runtime (libomp.so) from NDK..."
echo "=================================================="

# Locate libomp.so inside Android NDK toolchain and copy to $DEPS_PREFIX/lib/
NDK_PATH="${ANDROID_NDK_HOME:-$ANDROID_NDK_ROOT}"
if [ -n "$NDK_PATH" ] && [ -d "$NDK_PATH" ]; then
    LIBOMP_FILE=$(find "$NDK_PATH" -name "libomp.so" | grep "aarch64" | head -n 1 || true)
    if [ -n "$LIBOMP_FILE" ] && [ -f "$LIBOMP_FILE" ]; then
        echo "Found OpenMP runtime: $LIBOMP_FILE"
        cp "$LIBOMP_FILE" "$DEPS_PREFIX/lib/"
        echo "Successfully packaged libomp.so into $DEPS_PREFIX/lib/"
    else
        echo "WARNING: Could not locate libomp.so for aarch64 in NDK at $NDK_PATH"
    fi
else
    echo "WARNING: ANDROID_NDK_HOME not set. Skipping automated libomp.so copy."
fi

echo "Dependencies build and packaging completed successfully!"
