#!/bin/sh
# Build the OpenSSH client binaries bundled in AquaTerm.app.
#
# The script runs on a modern Mac and drives the two PowerPC build VMs over
# SSH.  It fetches a pinned, known-good OpenSSH release by default; pass
# --latest to build whatever the OpenBSD portable CDN currently serves (useful
# for checking whether a new upstream release still builds, opt-in only).
#
# Usage:
#   tools/build-openssh.sh                    # pinned release, both targets
#   tools/build-openssh.sh --target tiger     # only Tiger (10.4)
#   tools/build-openssh.sh --target puma      # only Puma (10.1)
#   tools/build-openssh.sh --latest           # newest upstream release
#   tools/build-openssh.sh --version 10.6p2   # specific release
#   tools/build-openssh.sh --jobs 2           # parallel make jobs (default 1)
#
# Hosts default to the lab VMs and can be overridden with:
#   AQT_TIGER_HOST, AQT_PUMA_HOST (user@host)
#   AQT_TIGER_SSH_OPTS, AQT_PUMA_SSH_OPTS (or AQT_SSH_OPTS)
#   e.g. AQT_TIGER_SSH_OPTS="-S /tmp/tiger.sock" tools/build-openssh.sh
#
# Tiger needs MacPorts' static OpenSSL 3.x, zlib and libMacportsLegacySupport
# (/opt/local).  Puma needs the GCC 3.3.6 toolchain at
# ~/Development/aqx/toolchain; LibreSSL and zlib are built statically there
# from pinned sources.
set -e

ROOT=$(cd "$(dirname "$0")/.." && pwd)

# Pinned release that is known to build and work on both 10.4 and 10.1.
PINNED_OPENSSH_VERSION=10.6p2
PINNED_OPENSSH_SHA256=9ae44872090cf2f06b3cf9ff147e7f16f309671340763ed2f99248398ae29d5b
OPENSSH_CDN=https://cdn.openbsd.org/pub/OpenBSD/OpenSSH/portable

# Puma's static dependencies (Tiger uses MacPorts' installed OpenSSL 3.x).
ZLIB_VERSION=1.3.1
ZLIB_SHA256=9a93b2b7dfdac77ceba5a558a580e74667dd6fede4585b91eefb60f03b72df23
LIBRESSL_VERSION=4.4.1
LIBRESSL_SHA256=290cdf1b53c086255dc302f118b98602a444e9ae6d11e9bfdd8c9b1b60aa3a22
LIBRESSL_URL=http://ftp.openbsd.org/pub/OpenBSD/LibreSSL

TARGET=all
USE_LATEST=0
VERSION=
JOBS=1
TIGER_HOST=${AQT_TIGER_HOST:-nicolas@192.168.1.32}
PUMA_HOST=${AQT_PUMA_HOST:-nicolas@192.168.64.2}
TIGER_SSH_OPTS=${AQT_TIGER_SSH_OPTS:-${AQT_SSH_OPTS:-}}
PUMA_SSH_OPTS=${AQT_PUMA_SSH_OPTS:-${AQT_SSH_OPTS:-}}
CACHE=${AQT_OPENSSH_CACHE:-$ROOT/build/openssh-cache}

usage() {
    sed -n '2,25p' "$0" | sed 's/^# \{0,1\}//'
}

while [ $# -gt 0 ]; do
    case "$1" in
        --latest) USE_LATEST=1 ;;
        --version)
            [ $# -ge 2 ] || { echo "error: --version needs a value" >&2; exit 2; }
            VERSION=$2; shift ;;
        --version=*) VERSION=${1#--version=} ;;
        --target)
            [ $# -ge 2 ] || { echo "error: --target needs a value" >&2; exit 2; }
            TARGET=$2; shift ;;
        --target=*) TARGET=${1#--target=} ;;
        --tiger-host)
            [ $# -ge 2 ] || { echo "error: --tiger-host needs a value" >&2; exit 2; }
            TIGER_HOST=$2; shift ;;
        --puma-host)
            [ $# -ge 2 ] || { echo "error: --puma-host needs a value" >&2; exit 2; }
            PUMA_HOST=$2; shift ;;
        --jobs)
            [ $# -ge 2 ] || { echo "error: --jobs needs a value" >&2; exit 2; }
            JOBS=$2; shift ;;
        --jobs=*) JOBS=${1#--jobs=} ;;
        -h|--help) usage; exit 0 ;;
        *)
            echo "error: unknown argument: $1" >&2
            usage >&2
            exit 2 ;;
    esac
    shift
done

case "$TARGET" in
    all|tiger|puma) ;;
    *) echo "error: --target must be all, tiger or puma" >&2; exit 2 ;;
esac
case "$JOBS" in
    ''|*[!0-9]*|0) echo "error: --jobs must be a positive integer" >&2; exit 2 ;;
esac
[ "$USE_LATEST" = 1 ] && [ -n "$VERSION" ] && {
    echo "error: --latest and --version are mutually exclusive" >&2
    exit 2
}

sha256_file() {
    if command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "$1" | awk '{print $1}'
    else
        openssl dgst -sha256 "$1" | awk '{print $NF}'
    fi
}

fetch() {
    url=$1
    dest=$2
    want=$3
    if [ -f "$dest" ]; then
        if [ -z "$want" ] || [ "$(sha256_file "$dest")" = "$want" ]; then
            echo "using cached $(basename "$dest")"
            return 0
        fi
        echo "cached $(basename "$dest") has wrong checksum; refetching"
        rm -f "$dest"
    fi
    mkdir -p "$(dirname "$dest")"
    echo "fetching $url"
    curl -fsSL --retry 3 -o "$dest.tmp" "$url"
    if [ -n "$want" ]; then
        got=$(sha256_file "$dest.tmp")
        if [ "$got" != "$want" ]; then
            rm -f "$dest.tmp"
            echo "error: checksum mismatch for $url" >&2
            echo "  expected $want" >&2
            echo "  got      $got" >&2
            exit 1
        fi
    fi
    mv "$dest.tmp" "$dest"
}

if [ "$USE_LATEST" = 1 ]; then
    echo "looking up latest OpenSSH portable release..."
    VERSION=$(curl -fsSL --retry 3 "$OPENSSH_CDN/" |
        sed -n 's/.*href="\(openssh-[0-9][0-9A-Za-z._-]*\.tar\.gz\)".*/\1/p' |
        sed -e 's/^openssh-//' -e 's/\.tar\.gz$//' |
        sort -uV | tail -n 1)
    [ -n "$VERSION" ] || { echo "error: could not determine latest OpenSSH version" >&2; exit 1; }
    echo "latest OpenSSH portable release: $VERSION (unpinned, opt-in)"
fi
OPENSSH_VERSION=${VERSION:-$PINNED_OPENSSH_VERSION}
case "$OPENSSH_VERSION" in
    *[!0-9A-Za-z._p-]*)
        echo "error: invalid OpenSSH version: $OPENSSH_VERSION" >&2
        exit 2 ;;
esac
OPENSSH_SHA256=
if [ "$OPENSSH_VERSION" = "$PINNED_OPENSSH_VERSION" ]; then
    OPENSSH_SHA256=$PINNED_OPENSSH_SHA256
fi
OPENSSH_TGZ="$CACHE/openssh-$OPENSSH_VERSION.tar.gz"

fetch "$OPENSSH_CDN/openssh-$OPENSSH_VERSION.tar.gz" "$OPENSSH_TGZ" "$OPENSSH_SHA256"

if [ "$TARGET" != "tiger" ]; then
    ZLIB_TGZ="$CACHE/zlib-$ZLIB_VERSION.tar.gz"
    LIBRESSL_TGZ="$CACHE/libressl-$LIBRESSL_VERSION.tar.gz"
    fetch "https://zlib.net/fossils/zlib-$ZLIB_VERSION.tar.gz" "$ZLIB_TGZ" "$ZLIB_SHA256"
    fetch "$LIBRESSL_URL/libressl-$LIBRESSL_VERSION.tar.gz" "$LIBRESSL_TGZ" "$LIBRESSL_SHA256"
fi

upload_file() {
    host=$1
    opts=$2
    local_path=$3
    remote_path=$4
    # shellcheck disable=SC2086
    ssh $opts "$host" "cat > $remote_path" < "$local_path"
}

download_file() {
    host=$1
    opts=$2
    remote_path=$3
    local_path=$4
    # shellcheck disable=SC2086
    ssh $opts "$host" "cat $remote_path" > "$local_path"
}

publish_binaries() {
    target=$1
    host=$2
    opts=$3
    remote_out=$4
    dest="$ROOT/vendor/openssh/$target"
    mkdir -p "$dest/bin"
    for bin in ssh scp sftp ssh-keygen ssh-agent ssh-add ssh-keyscan ssh-copy-id; do
        download_file "$host" "$opts" "$remote_out/$bin" "$dest/bin/$bin"
        chmod 755 "$dest/bin/$bin"
    done
    if [ "$target" = "puma" ]; then
        # 10.1 has no mktemp(1), which ssh-copy-id calls with -d.
        download_file "$host" "$opts" "$remote_out/mktemp" "$dest/bin/mktemp"
        chmod 755 "$dest/bin/mktemp"
    fi
    download_file "$host" "$opts" "$remote_out/LICENCE" "$dest/LICENSE"
    cp "$ROOT/tools/openssh/licenses/LICENSE.zlib" "$dest/LICENSE.zlib"
    if [ "$target" = "tiger" ]; then
        cp "$ROOT/tools/openssh/licenses/LICENSE.openssl" "$dest/LICENSE.openssl"
        printf 'OpenSSH %s\nTarget: Mac OS X 10.4 (Tiger), PowerPC\nStatic crypto: OpenSSL 3.x (MacPorts), zlib %s, libMacportsLegacySupport\n' \
            "$OPENSSH_VERSION" "$ZLIB_VERSION" > "$dest/VERSION"
    else
        cp "$ROOT/tools/openssh/licenses/LICENSE.libressl" "$dest/LICENSE.libressl"
        printf 'OpenSSH %s\nTarget: Mac OS X 10.1 (Puma), PowerPC\nStatic crypto: LibreSSL %s, zlib %s\n' \
            "$OPENSSH_VERSION" "$LIBRESSL_VERSION" "$ZLIB_VERSION" > "$dest/VERSION"
    fi
    echo "updated $dest"
}

build_tiger() {
    echo "== building OpenSSH $OPENSSH_VERSION for Tiger ($TIGER_HOST) =="
    work=/tmp/aqt-openssh-build/tiger
    # shellcheck disable=SC2086
    ssh $TIGER_SSH_OPTS "$TIGER_HOST" sh <<REMOTE
set -e
mkdir -p "$work"
rm -rf "$work/src" "$work/deps" "$work/out"
mkdir -p "$work/deps/include" "$work/deps/lib" "$work/out"
REMOTE
    upload_file "$TIGER_HOST" "$TIGER_SSH_OPTS" "$OPENSSH_TGZ" "$work/openssh-$OPENSSH_VERSION.tar.gz"
    upload_file "$TIGER_HOST" "$TIGER_SSH_OPTS" "$ROOT/tools/openssh/tiger-compat.h" "$work/tiger-compat.h"
    # shellcheck disable=SC2086
    ssh $TIGER_SSH_OPTS "$TIGER_HOST" sh <<REMOTE
set -e
WORK=$work
VERSION=$OPENSSH_VERSION
JOBS=$JOBS
cd "\$WORK"
for f in \\
    /opt/local/include/openssl/opensslv.h \\
    /opt/local/include/zlib.h \\
    /opt/local/include/zconf.h \\
    /opt/local/lib/libcrypto.a \\
    /opt/local/lib/libssl.a \\
    /opt/local/lib/libz.a \\
    /opt/local/lib/libMacportsLegacySupport.a; do
    if [ ! -f "\$f" ]; then
        echo "error: Tiger prerequisite missing: \$f" >&2
        echo "install MacPorts openssl, zlib and legacy-support static libraries" >&2
        exit 1
    fi
done
GCCLIB=\$(ls /opt/local/lib/gcc*/gcc/powerpc-apple-darwin8/*/libgcc.a 2>/dev/null | head -n 1)
if [ -z "\$GCCLIB" ]; then
    echo "error: Tiger prerequisite missing: /opt/local/lib/gcc*/.../libgcc.a" >&2
    exit 1
fi
LEGACY=/opt/local/lib/libMacportsLegacySupport.a
cp -R /opt/local/include/openssl "\$WORK/deps/include/"
cp /opt/local/include/zlib.h /opt/local/include/zconf.h "\$WORK/deps/include/"
cp /opt/local/lib/libcrypto.a /opt/local/lib/libssl.a /opt/local/lib/libz.a "\$WORK/deps/lib/"
cd "\$WORK"
rm -rf "openssh-\$VERSION"
tar xzf "openssh-\$VERSION.tar.gz"
mv "openssh-\$VERSION" src
cd src
# The portable curve25519 reference implementation has a static helper named
# select(); Tiger's <sys/select.h> (pulled in by tiger-compat.h) declares
# select() too, so rename the local helper.
sed -e 's/select(/select_crypto(/g' \\
    smult_curve25519_ref.c > smult_curve25519_ref.c.new
mv smult_curve25519_ref.c.new smult_curve25519_ref.c
echo "-- configuring --"
CFLAGS="-O2 -pipe" ./configure \\
    --prefix=/usr/local --sysconfdir=/etc \\
    --with-ssl-dir="\$WORK/deps" --with-zlib="\$WORK/deps" \\
    --without-pam --without-hardening \\
    --with-ldflags="-Wl,-search_paths_first" \\
    --with-xauth=/usr/X11R6/bin/xauth \\
    --with-libs="\$WORK/deps/lib/libz.a \$LEGACY \$GCCLIB -lpthread" \\
    --disable-pkcs11 --disable-security-key --disable-strip \\
    > "\$WORK/configure.log" 2>&1 || { tail -100 "\$WORK/configure.log"; exit 1; }
# OpenSSH configure puts --with-libs before -lcrypto/-lz.  Static libcrypto
# needs libgcc and the legacy shim, and scp/sftp do not link CHANNELLIBS, so
# keep the support archives in LIBS as well as after -lcrypto/-lz.
sed -e "s|^LIBS=.*|LIBS= -lpthread \$LEGACY \$GCCLIB|" \\
    -e "s|^CHANNELLIBS=.*|CHANNELLIBS= -lcrypto -lz \$LEGACY \$GCCLIB|" \\
    -e "s|^CFLAGS=.*|& -include \$WORK/tiger-compat.h|" \\
    Makefile > Makefile.tmp && mv Makefile.tmp Makefile
sed -e "s|^CFLAGS=.*|& -include \$WORK/tiger-compat.h|" \\
    -e "s|^CFLAGS_NOPIE=.*|& -include \$WORK/tiger-compat.h|" \\
    openbsd-compat/Makefile > openbsd-compat/Makefile.tmp &&
    mv openbsd-compat/Makefile.tmp openbsd-compat/Makefile
echo "-- compiling --"
make -j"\$JOBS" SSH_PROGRAM=ssh \\
    ssh scp sftp ssh-keygen ssh-agent ssh-add ssh-keyscan \\
    > "\$WORK/make.log" 2>&1 || { tail -100 "\$WORK/make.log"; exit 1; }
for b in ssh scp sftp ssh-keygen ssh-agent ssh-add ssh-keyscan; do
    cp "\$b" "\$WORK/out/\$b"
    strip -x "\$WORK/out/\$b" 2>/dev/null || strip "\$WORK/out/\$b"
done
cp contrib/ssh-copy-id "\$WORK/out/ssh-copy-id"
chmod 755 "\$WORK/out/ssh-copy-id"
cp LICENCE "\$WORK/out/LICENCE"
cd "\$WORK/out"
./ssh -V 2>&1
otool -L ssh 2>/dev/null | sed -n '1,6p' || true
echo TIGER_BUILD_OK
REMOTE
    publish_binaries tiger "$TIGER_HOST" "$TIGER_SSH_OPTS" "$work/out"
}

build_puma() {
    echo "== building OpenSSH $OPENSSH_VERSION for Puma ($PUMA_HOST) =="
    work=/tmp/aqt-openssh-build/puma
    # shellcheck disable=SC2086
    ssh $PUMA_SSH_OPTS "$PUMA_HOST" sh <<REMOTE
set -e
mkdir -p "$work"
rm -rf "$work/src" "$work/deps" "$work/out" "$work/openssh-$OPENSSH_VERSION" \\
    "$work/zlib-$ZLIB_VERSION" "$work/libressl-$LIBRESSL_VERSION"
mkdir -p "$work/deps" "$work/out" "$work/compat/libkern"
REMOTE
    upload_file "$PUMA_HOST" "$PUMA_SSH_OPTS" "$OPENSSH_TGZ" "$work/openssh-$OPENSSH_VERSION.tar.gz"
    upload_file "$PUMA_HOST" "$PUMA_SSH_OPTS" "$ZLIB_TGZ" "$work/zlib-$ZLIB_VERSION.tar.gz"
    upload_file "$PUMA_HOST" "$PUMA_SSH_OPTS" "$LIBRESSL_TGZ" "$work/libressl-$LIBRESSL_VERSION.tar.gz"
    upload_file "$PUMA_HOST" "$PUMA_SSH_OPTS" "$ROOT/tools/openssh/puma/libkern/OSByteOrder.h" "$work/compat/libkern/OSByteOrder.h"
    upload_file "$PUMA_HOST" "$PUMA_SSH_OPTS" "$ROOT/tools/openssh/puma/getentropy_osx.c" "$work/compat/getentropy_osx.c"
    upload_file "$PUMA_HOST" "$PUMA_SSH_OPTS" "$ROOT/tools/openssh/puma/patch-libressl.sh" "$work/compat/patch-libressl.sh"
    upload_file "$PUMA_HOST" "$PUMA_SSH_OPTS" "$ROOT/tools/openssh/puma/puma-compat.h" "$work/puma-compat.h"
    upload_file "$PUMA_HOST" "$PUMA_SSH_OPTS" "$ROOT/tools/openssh/puma/mktemp.sh" "$work/compat/mktemp.sh"
    upload_file "$PUMA_HOST" "$PUMA_SSH_OPTS" "$ROOT/tools/openssh/puma/puma-monotime.h" "$work/compat/puma-monotime.h"
    upload_file "$PUMA_HOST" "$PUMA_SSH_OPTS" "$ROOT/tools/openssh/puma/patch-monotime.awk" "$work/compat/patch-monotime.awk"
    # shellcheck disable=SC2086
    ssh $PUMA_SSH_OPTS "$PUMA_HOST" sh <<REMOTE
set -e
WORK=$work
VERSION=$OPENSSH_VERSION
ZLIB_VERSION=$ZLIB_VERSION
LIBRESSL_VERSION=$LIBRESSL_VERSION
JOBS=$JOBS
TC=\$HOME/Development/aqx/toolchain
if [ ! -x "\$TC/bin/gcc" ]; then
    echo "error: Puma toolchain missing: \$TC/bin/gcc" >&2
    exit 1
fi
export PATH="\$TC/bin:/usr/bin:/bin:/usr/sbin:/sbin"
CC="\$TC/bin/gcc"
# The GCC 3.3.6 toolchain ships the compiler only; 10.1's ar/ranlib handle
# its standard Mach-O objects and are used by LibreSSL/zlib and OpenSSH.
AR=/usr/bin/ar
RANLIB=/usr/bin/ranlib
cd "\$WORK"

echo "-- building zlib --"
tar xzf "zlib-\$ZLIB_VERSION.tar.gz"
cd "zlib-\$ZLIB_VERSION"
CC="\$CC" AR="\$AR" RANLIB="\$RANLIB" CFLAGS="-O2" ./configure \\
    --static --prefix="\$WORK/deps" > "\$WORK/zlib-configure.log" 2>&1 || {
        tail -80 "\$WORK/zlib-configure.log"; exit 1; }
make -j"\$JOBS" > "\$WORK/zlib-make.log" 2>&1 || {
    tail -80 "\$WORK/zlib-make.log"; exit 1; }
make install > "\$WORK/zlib-install.log" 2>&1 || {
    tail -80 "\$WORK/zlib-install.log"; exit 1; }

echo "-- building LibreSSL --"
cd "\$WORK"
tar xzf "libressl-\$LIBRESSL_VERSION.tar.gz"
cd "libressl-\$LIBRESSL_VERSION"
sh "\$WORK/compat/patch-libressl.sh" "\$PWD"
# 10.1's /bin/sh (zsh) rejects if (exec 3>&2) with no command/redirection
# after the subshell; a no-op colon command with the same redirection works.
sed -e 's/if (exec 3>&/if (: 3>&/g' configure > configure.new
mv configure.new configure
chmod +x configure
# Puma is slow (often emulated, single CPU), so compile the large static
# crypto library at -O1: much faster to build than -O2 and plenty fast for
# SSH on 10.1.  OpenSSH only needs libcrypto and its headers, so skip the
# SSL/TLS/apps trees (10.1 also lacks poll.h, which the LibreSSL tools use).
CC="\$CC" AR="\$AR" RANLIB="\$RANLIB" CFLAGS="-O1" \\
    ./configure --disable-dependency-tracking --prefix="\$WORK/deps" \\
    --disable-shared --disable-asm --disable-tests --disable-hardening \\
    > "\$WORK/libressl-configure.log" 2>&1 || {
        tail -100 "\$WORK/libressl-configure.log"; exit 1; }
make -C include -j"\$JOBS" > "\$WORK/libressl-make.log" 2>&1 || {
    tail -100 "\$WORK/libressl-make.log"; exit 1; }
make -C crypto -j"\$JOBS" >> "\$WORK/libressl-make.log" 2>&1 || {
    tail -100 "\$WORK/libressl-make.log"; exit 1; }
make -C include install > "\$WORK/libressl-install.log" 2>&1 || {
    tail -100 "\$WORK/libressl-install.log"; exit 1; }
make -C crypto install >> "\$WORK/libressl-install.log" 2>&1 || {
    tail -100 "\$WORK/libressl-install.log"; exit 1; }

echo "-- configuring OpenSSH --"
cd "\$WORK"
tar xzf "openssh-\$VERSION.tar.gz"
mv "openssh-\$VERSION" src
cd src
# The portable curve25519 reference implementation has a static helper named
# select(); Puma's headers declare select() too, so rename the local helper.
sed -e 's/select(/select_crypto(/g' \\
    smult_curve25519_ref.c > smult_curve25519_ref.c.new
mv smult_curve25519_ref.c.new smult_curve25519_ref.c
# Keep the system CIRCLEQ macros from puma-compat.h available: 10.1 system
# headers (netinet6/in6.h, sys/mount.h) need them after including <sys/queue.h>.
sed '/^#undef CIRCLEQ_/d' openbsd-compat/sys-queue.h > openbsd-compat/sys-queue.h.new
mv openbsd-compat/sys-queue.h.new openbsd-compat/sys-queue.h
# 10.1's sigismember() is a macro that shifts by signo-1, so skip signal 0.
sed -e 's/for (sig = 0; sig < _NSIG; sig++)/for (sig = 1; sig < _NSIG; sig++)/' \\
    openbsd-compat/bsd-pselect.c > openbsd-compat/bsd-pselect.c.new
mv openbsd-compat/bsd-pselect.c.new openbsd-compat/bsd-pselect.c
# 10.1 has no clock_gettime(); OpenSSH's gettimeofday() monotime fallback
# goes negative when the clock is set before 1970, making the 0.0 "unset"
# channel deadline look like a huge future timeout (select EINVAL).  Use
# mach_absolute_time() instead.
cp "\$WORK/compat/puma-monotime.h" puma-monotime.h
awk -f "$WORK/compat/patch-monotime.awk" misc.c > misc.c.new && mv misc.c.new misc.c
# 10.1's ld lacks -search_paths_first and otherwise links the old system
# libcrypto/libz dylibs instead of our static archives.  Point configure's
# probes at the explicit archives.
sed -e "s|-lcrypto|\$WORK/deps/lib/libcrypto.a|g" \\
    -e 's/if (exec 3>&/if (: 3>&/g' \
    -e "s|-lz|\$WORK/deps/lib/libz.a|g" configure > configure.new
mv configure.new configure
chmod +x configure
CPPFLAGS="-include \$WORK/puma-compat.h" CFLAGS="-O2 -pipe" \\
    CC="\$CC" AR="\$AR" RANLIB="\$RANLIB" ./configure \\
    --prefix=/usr/local --sysconfdir=/etc \\
    --with-ssl-dir="\$WORK/deps" --with-zlib="\$WORK/deps" \\
    --without-pam --without-hardening \\
    --with-libs="\$WORK/deps/lib/libz.a -lpthread" \\
    --disable-pkcs11 --disable-security-key --disable-strip \\
    > "\$WORK/configure.log" 2>&1 || { tail -100 "\$WORK/configure.log"; exit 1; }
sed -e "s|^LIBS=.*|LIBS= -lpthread|" \\
    -e "s|^CHANNELLIBS=.*|CHANNELLIBS= \$WORK/deps/lib/libcrypto.a \$WORK/deps/lib/libz.a -lpthread|" \\
    Makefile > Makefile.tmp && mv Makefile.tmp Makefile
# GCC 3.3.6 miscompiles ML-KEM decapsulation on PowerPC at -O2, and the
# generated libcrux code is very slow to optimize.  Build it at -O1.
cat >> Makefile <<'MAKE_EOF'
libcrux-mlkem-mldsa.o: libcrux-mlkem-mldsa.c
	\$(CC) \$(CFLAGS_NOPIE) \$(CPPFLAGS) -O1 -c \$< -o \$@
MAKE_EOF
echo "-- compiling --"
make -j"\$JOBS" SSH_PROGRAM=ssh \\
    ssh scp sftp ssh-keygen ssh-agent ssh-add ssh-keyscan \\
    > "\$WORK/make.log" 2>&1 || { tail -100 "\$WORK/make.log"; exit 1; }
for b in ssh scp sftp ssh-keygen ssh-agent ssh-add ssh-keyscan; do
    cp "\$b" "\$WORK/out/\$b"
    strip -x "\$WORK/out/\$b" 2>/dev/null || strip "\$WORK/out/\$b" || true
done
# 10.1's expr has no -- option terminator, and its printf rejects the
# leading spaces from wc -l; trim both for the bundled ssh-copy-id.
sed -e 's/expr -- /expr /' \
    -e 's/| wc -l)/| wc -l | tr -d " ")/' \
    contrib/ssh-copy-id > "\$WORK/out/ssh-copy-id"
chmod 755 "\$WORK/out/ssh-copy-id"
cp "\$WORK/compat/mktemp.sh" "\$WORK/out/mktemp"
chmod 755 "\$WORK/out/mktemp"
cp LICENCE "\$WORK/out/LICENCE"
cd "\$WORK/out"
./ssh -V 2>&1
if command -v otool >/dev/null 2>&1; then
    otool -L ssh 2>/dev/null | sed -n '1,6p' || true
fi
echo PUMA_BUILD_OK
REMOTE
    publish_binaries puma "$PUMA_HOST" "$PUMA_SSH_OPTS" "$work/out"
}

case "$TARGET" in
    tiger) build_tiger ;;
    puma) build_puma ;;
    all)
        build_tiger
        build_puma ;;
esac

echo "done: OpenSSH $OPENSSH_VERSION bundled for target $TARGET"
