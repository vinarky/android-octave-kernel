#!/usr/bin/env bash
set -euo pipefail

OCTAVE_VER="${OCTAVE_VER:-11.3.0}"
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

# Patch liboctave/util/paswd.cc to prevent NULL pointer dereference in Bionic getpwuid/getpwnam
python3 - << 'PY'
import os
paswd_path = "../liboctave/util/paswd.cc"
if os.path.exists(paswd_path):
    code = open(paswd_path).read()
    if "getpwuid" in code and "numeralab" not in code:
        patch = """
#include <pwd.h>
#include <sys/types.h>
static struct passwd* safe_getpwuid(uid_t uid) {
    struct passwd* pw = getpwuid(uid);
    if (!pw) {
        static struct passwd dummy;
        static char name[] = "numeralab";
        static char dir[] = "/data/data/com.vinarky.vithon/files";
        static char shell[] = "/system/bin/sh";
        dummy.pw_name = name; dummy.pw_uid = uid; dummy.pw_gid = uid;
        dummy.pw_dir = dir; dummy.pw_shell = shell; dummy.pw_passwd = name;
        return &dummy;
    }
    return pw;
}
#define getpwuid safe_getpwuid
"""
        code = patch + "\n" + code
        open(paswd_path, "w").write(code)
        print("Successfully patched liboctave/util/paswd.cc with Android Bionic fallback")
PY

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

# Ensure gnulib nstrftime.c maps mktime_z -> mktime when time_rz is not linked
python3 - <<'PY'
src_path = "../libgnu/nstrftime.c"
src = open(src_path).read()
decl = "#define mktime_z(tz, tm) mktime(tm)\n"
if "mktime_z (" in src and decl not in src:
    for anchor in ("#include <time.h>\n", "# include <time.h>\n"):
        if anchor in src:
            src = src.replace(anchor, anchor + decl, 1)
            break
    else:
        src = src.replace("t = mktime_z", decl + "t = mktime_z", 1)
    open(src_path, "w").write(src)
    print("Patched nstrftime.c with:", decl.strip())
PY

make -j"$NPROC"
make install DESTDIR="$DIST_DIR"

# Strip binaries/libs to keep package compact
find "$DIST_DIR" -type f \( -name "*.so*" -o -path "*/bin/*" \) -exec "$STRIP" --strip-unneeded {} + 2>/dev/null || true

# Verify ELF architecture
file "$DIST_DIR/usr/bin/octave-cli"*
readelf -h "$DIST_DIR/usr/bin/octave-cli-${OCTAVE_VER}" | grep -E "Machine|Class" || true


# Cleanup PKG_ADD libpcre2 dynamic symbol references
find "$DIST_DIR" -type f -name "PKG_ADD" -exec sed -i '/libpcre2/d' {} + 2>/dev/null || true

echo "=================================================="
echo "Packaging OpenMP Runtime (libomp.so) from NDK..."
echo "=================================================="
NDK_PATH="${ANDROID_NDK_HOME:-$ANDROID_NDK_ROOT}"
if [ -n "$NDK_PATH" ] && [ -d "$NDK_PATH" ]; then
    LIBOMP_FILE=$(find "$NDK_PATH" -name "libomp.so" | grep "aarch64" | head -n 1 || true)
    if [ -n "$LIBOMP_FILE" ] && [ -f "$LIBOMP_FILE" ]; then
        echo "Found OpenMP runtime: $LIBOMP_FILE"
        cp "$LIBOMP_FILE" "$DIST_DIR/usr/lib/" 2>/dev/null || true
        cp "$LIBOMP_FILE" "$DEPS_PREFIX/lib/" 2>/dev/null || true
        echo "Successfully packaged libomp.so into Octave lib directory"
    fi
fi
