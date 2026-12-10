#!/usr/bin/env bash
set -e

# ==============================================================================
# GNU Octave 11.3.0 ARM64 Android Cross-Compilation Script
# Repository: https://github.com/vinarky/android-octave-kernel
# ==============================================================================

OCTAVE_VER="${OCTAVE_VER:-11.3.0}"
WORKSPACE="${WORKSPACE:-$(pwd)}"
DEPS_PREFIX="${DEPS_PREFIX:-$WORKSPACE/deps_prefix}"
INSTALL_DIR="${INSTALL_DIR:-$WORKSPACE/install_prefix}"

mkdir -p "$WORKSPACE/build_octave"
cd "$WORKSPACE/build_octave"

if [ ! -f "octave-${OCTAVE_VER}.tar.xz" ]; then
    echo "Downloading GNU Octave ${OCTAVE_VER}..."
    curl -sSL "https://ftpmirror.gnu.org/octave/octave-${OCTAVE_VER}.tar.xz" -o "octave-${OCTAVE_VER}.tar.xz"
fi

tar -xf "octave-${OCTAVE_VER}.tar.xz"
cd "octave-${OCTAVE_VER}"

echo "=================================================="
echo "Applying Android Bionic C++ Patches to Octave..."
echo "=================================================="

# Patch 1: Safe POSIX user & home directory resolution for Android Bionic (paswd.cc / oct-env.cc)
python3 -c "
import os

patch_code = '''
// --- Android Bionic getpwuid/getpwnam Safe Resolution Patch ---
#include <cstdlib>
#include <pwd.h>

static inline const char* android_safe_username(const struct passwd* pw) {
    if (pw && pw->pw_name && pw->pw_name[0] != '\\0') return pw->pw_name;
    const char* user = getenv(\"USER\");
    if (user && user[0] != '\\0') return user;
    const char* logname = getenv(\"LOGNAME\");
    if (logname && logname[0] != '\\0') return logname;
    const char* username = getenv(\"USERNAME\");
    if (username && username[0] != '\\0') return username;
    return \"android\";
}

static inline const char* android_safe_homedir(const struct passwd* pw) {
    if (pw && pw->pw_dir && pw->pw_dir[0] != '\\0') return pw->pw_dir;
    const char* home = getenv(\"HOME\");
    if (home && home[0] != '\\0') return home;
    return \"/sdcard\";
}
'''

for root, dirs, files in os.walk('liboctave'):
    for f in files:
        if f in ['paswd.cc', 'oct-env.cc']:
            path = os.path.join(root, f)
            with open(path, 'r') as file:
                content = file.read()
            if 'android_safe_username' not in content:
                print(f'Patching {path}...')
                content = patch_code + '\\n' + content
                content = content.replace('pw->pw_name', 'android_safe_username(pw)')
                content = content.replace('pw->pw_dir', 'android_safe_homedir(pw)')
                with open(path, 'w') as file:
                    file.write(content)
"

# Patch 2: Fix nstrftime.c mktime_z mapping
if [ -f "libgnu/nstrftime.c" ]; then
    python3 -c "
path = 'libgnu/nstrftime.c'
with open(path, 'r') as f:
    text = f.read()
if '#define mktime_z' not in text:
    text = text.replace('#include <time.h>', '#include <time.h>\\n#define mktime_z(tz, tm) mktime(tm)\\n')
    with open(path, 'w') as f:
        f.write(text)
"
fi

echo "=================================================="
echo "Configuring GNU Octave for aarch64-linux-android..."
echo "=================================================="

export CFLAGS="-O2 -fPIC -mno-outline-atomics -I$DEPS_PREFIX/include"
export CXXFLAGS="-O2 -fPIC -mno-outline-atomics -I$DEPS_PREFIX/include"
export CPPFLAGS="-I$DEPS_PREFIX/include"
export FFLAGS="-O2 -fPIC"
# LDFLAGS without -Wl,-rpath to eliminate Android Bionic linker warnings
export LDFLAGS="-L$DEPS_PREFIX/lib -L$GFORTRAN_LIBDIR"
export LIBS="-lgfortran -ltinfo -lm"

./configure \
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

echo "=================================================="
echo "Compiling & Installing GNU Octave..."
echo "=================================================="

make -j"$(nproc)"
make install DESTDIR="$INSTALL_DIR"

echo "=================================================="
echo "Cleaning up PKG_ADD for Headless Android Build..."
echo "=================================================="

# Comment out __init_gnuplot__ auto-load call in PKG_ADD to prevent headless startup error
pkg_add_file=$(find "$INSTALL_DIR" -name "PKG_ADD" | grep "oct/aarch64" || true)
if [ -n "$pkg_add_file" ] && [ -f "$pkg_add_file" ]; then
    echo "Cleaning $pkg_add_file..."
    sed -i 's/.*__init_gnuplot__.*/# &' "$pkg_add_file"
fi

echo "GNU Octave ${OCTAVE_VER} cross-compilation completed successfully!"



echo "=================================================="
echo "Packaging OpenMP Runtime (libomp.so) from NDK..."
echo "=================================================="
NDK_PATH="${ANDROID_NDK_HOME:-$ANDROID_NDK_ROOT}"
if [ -n "$NDK_PATH" ] && [ -d "$NDK_PATH" ]; then
    LIBOMP_FILE=$(find "$NDK_PATH" -name "libomp.so" | grep "aarch64" | head -n 1 || true)
    if [ -n "$LIBOMP_FILE" ] && [ -f "$LIBOMP_FILE" ]; then
        echo "Found OpenMP runtime: $LIBOMP_FILE"
        cp "$LIBOMP_FILE" "$INSTALL_DIR/usr/lib/" 2>/dev/null || true
        cp "$LIBOMP_FILE" "$DEPS_PREFIX/lib/" 2>/dev/null || true
        echo "Successfully packaged libomp.so into Octave lib directory"
    fi
fi
