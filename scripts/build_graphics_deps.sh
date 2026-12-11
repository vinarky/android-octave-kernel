#!/usr/bin/env bash
set -euo pipefail

: "${NDK_TOOLCHAIN:?NDK_TOOLCHAIN is required}"
: "${NDK_CMAKE_TOOLCHAIN:?NDK_CMAKE_TOOLCHAIN is required}"
: "${ANDROID_API:?ANDROID_API is required}"
: "${TOOLCHAIN_WRAPPER_CC:?TOOLCHAIN_WRAPPER_CC is required}"
: "${TOOLCHAIN_WRAPPER_CXX:?TOOLCHAIN_WRAPPER_CXX is required}"

DEPS_PREFIX="${GRAPHICS_DEPS_PREFIX:-$HOME/android-octave-graphics-deps}"
WORK_DIR="${GRAPHICS_WORK_DIR:-/tmp/octave-graphics-deps}"
DIST_DIR="${DIST_DIR:-$HOME/octave-android-dist}"
HOST="aarch64-linux-android"
NPROC="$(nproc)"

if [ ! -f "$NDK_CMAKE_TOOLCHAIN" ]; then
  echo "Android NDK CMake toolchain not found: $NDK_CMAKE_TOOLCHAIN" >&2
  exit 1
fi

mkdir -p "$DEPS_PREFIX/bin" "$WORK_DIR" "$DIST_DIR/usr"
export CC="$TOOLCHAIN_WRAPPER_CC"
export CXX="$TOOLCHAIN_WRAPPER_CXX"
export AR="$NDK_TOOLCHAIN/bin/llvm-ar"
export RANLIB="$NDK_TOOLCHAIN/bin/llvm-ranlib"
export STRIP="$NDK_TOOLCHAIN/bin/llvm-strip"
export PKG_CONFIG_PATH="$DEPS_PREFIX/lib/pkgconfig:$HOME/android-octave-deps/lib/pkgconfig"
export PKG_CONFIG_LIBDIR="$PKG_CONFIG_PATH"
export CMAKE_PREFIX_PATH="$DEPS_PREFIX;$HOME/android-octave-deps"

build_jpeg_turbo() {
  if [ -f "$DEPS_PREFIX/lib/libjpeg.so" ]; then
    return
  fi

  cd "$WORK_DIR"
  curl -fSL --retry 3 \
    https://github.com/libjpeg-turbo/libjpeg-turbo/releases/download/3.0.4/libjpeg-turbo-3.0.4.tar.gz \
    -o libjpeg-turbo.tar.gz
  tar -xzf libjpeg-turbo.tar.gz
  cmake -S libjpeg-turbo-3.0.4 -B libjpeg-turbo-3.0.4/build-android \
    -DCMAKE_TOOLCHAIN_FILE="$NDK_CMAKE_TOOLCHAIN" \
    -DANDROID_ABI=arm64-v8a \
    -DANDROID_PLATFORM="android-$ANDROID_API" \
    -DCMAKE_INSTALL_PREFIX="$DEPS_PREFIX" \
    -DCMAKE_INSTALL_LIBDIR=lib \
    -DENABLE_SHARED=ON \
    -DENABLE_STATIC=OFF \
    -DWITH_SIMD=OFF
  cmake --build libjpeg-turbo-3.0.4/build-android --parallel "$NPROC"
  cmake --install libjpeg-turbo-3.0.4/build-android
}

build_gd() {
  if [ ! -f "$DEPS_PREFIX/lib/libgd.so" ]; then
    cd "$WORK_DIR"
    curl -fSL --retry 3 \
      https://github.com/libgd/libgd/releases/download/gd-2.3.3/libgd-2.3.3.tar.gz \
      -o libgd.tar.gz
    tar -xzf libgd.tar.gz
    cmake -S libgd-2.3.3 -B libgd-2.3.3/build-android \
      -DCMAKE_TOOLCHAIN_FILE="$NDK_CMAKE_TOOLCHAIN" \
      -DANDROID_ABI=arm64-v8a \
      -DANDROID_PLATFORM="android-$ANDROID_API" \
      -DCMAKE_INSTALL_PREFIX="$DEPS_PREFIX" \
      -DCMAKE_INSTALL_LIBDIR=lib \
      -DCMAKE_PREFIX_PATH="$DEPS_PREFIX;$HOME/android-octave-deps" \
      -DBUILD_SHARED_LIBS=ON \
      -DBUILD_TEST=OFF \
      -DENABLE_GD_FORMATS=ON \
      -DENABLE_PNG=ON \
      -DENABLE_JPEG=ON \
      -DENABLE_FREETYPE=OFF \
      -DENABLE_FONTCONFIG=OFF \
      -DENABLE_ICONV=OFF \
      -DENABLE_XPM=OFF \
      -DENABLE_WEBP=OFF \
      -DENABLE_AVIF=OFF \
      -DENABLE_TIFF=OFF \
      -DENABLE_LIQ=OFF \
      -DENABLE_RAQM=OFF
    cmake --build libgd-2.3.3/build-android --parallel "$NPROC"
    cmake --install libgd-2.3.3/build-android
  fi

  cat > "$DEPS_PREFIX/bin/gdlib-config" <<EOF
#!/usr/bin/env sh
case "\${1:-}" in
  --version) echo 2.3.3 ;;
  --cflags) echo "-I$DEPS_PREFIX/include" ;;
  --libs|--ldflags) echo "-L$DEPS_PREFIX/lib -lgd" ;;
  --features) echo "GD_PNG GD_JPEG GD_GIF" ;;
  *) echo "unsupported gdlib-config option: \${1:-}" >&2; exit 1 ;;
esac
EOF
  chmod +x "$DEPS_PREFIX/bin/gdlib-config"
}

build_ghostscript() {
  if [ -f "$DEPS_PREFIX/.ghostscript-built" ]; then
    return
  fi

  cd "$WORK_DIR"
  curl -fSL --retry 3 \
    https://github.com/ArtifexSoftware/ghostpdl-downloads/releases/download/gs10040/ghostpdl-10.04.0.tar.xz \
    -o ghostpdl.tar.xz
  tar -xf ghostpdl.tar.xz
  cd ghostpdl-10.04.0
  export CPPFLAGS="-I$DEPS_PREFIX/include -I$HOME/android-octave-deps/include"
  export LDFLAGS="-L$DEPS_PREFIX/lib -L$HOME/android-octave-deps/lib"
  export CFLAGS="-O2 -fPIC -mno-outline-atomics"
  export CXXFLAGS="$CFLAGS"
  ./configure --host="$HOST" --prefix=/usr
  make -j"$NPROC"
  make install DESTDIR="$DEPS_PREFIX/ghostscript-stage"
  touch "$DEPS_PREFIX/.ghostscript-built"
  cd "$WORK_DIR"
}

build_jpeg_turbo
build_gd
build_ghostscript
cp -a "$DEPS_PREFIX/ghostscript-stage/usr/." "$DIST_DIR/usr/"

echo "Graphics dependencies installed in $DEPS_PREFIX"
find "$DEPS_PREFIX/lib" -maxdepth 1 -type f -name '*.so*' -printf '%f\n' | sort
