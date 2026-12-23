#!/bin/sh
# deploy-ppc.sh -- push the current AquaTerm source tree from a modern Mac to
# a Mac OS X 10.1 Puma or 10.4 Tiger PowerPC host, build there, and install
# the app into ~/Applications/AquaTerm.app.
#
# The target needs stock developer tools (Puma cc 2.95.2 or Tiger Xcode /
# gcc 4.0.1 + 10.4u SDK) and a user account with write permission in $HOME and
# /tmp.  No git is needed on the target.  The local checkout must contain the
# prebuilt OpenSSH binaries for the target (vendor/openssh/{puma,tiger}/);
# rebuild them on the modern Mac with tools/build-openssh.sh if missing.
#
# Usage:
#   sh scripts/deploy-ppc.sh [user@host]
#   AQT_SSH_PASS=password sh scripts/deploy-ppc.sh nicolas@192.168.64.2
#   AQT_SSH_PASS=password sh scripts/deploy-ppc.sh nicolas@192.168.1.32
#
# Environment overrides:
#   AQT_DEPLOY_HOST       default user@host if no argument is given
#   AQT_SSH_PASS          password for sshpass (legacy Puma/Tiger sshd)
#   AQT_SSH_SOCKET        reuse an existing ControlMaster socket
#   AQT_SSH_OPTS          extra options appended to the ssh command
#   AQT_REMOTE_SRC        remote source dir (default $HOME/Development/AquaTerm)
#   AQT_REMOTE_APP_DIR    remote install dir (default $HOME/Applications)
set -e

ROOT=$(cd "$(dirname "$0")/.." && pwd)
HOST=${1:-${AQT_DEPLOY_HOST:-}}
if [ -z "$HOST" ]; then
    echo "usage: $0 [user@host]" >&2
    echo "or set AQT_DEPLOY_HOST=user@host" >&2
    exit 2
fi
case "$HOST" in
    -*) echo "usage: $0 [user@host]" >&2; exit 2 ;;
esac

REMOTE_SRC=${AQT_REMOTE_SRC:-}
REMOTE_APP_DIR=${AQT_REMOTE_APP_DIR:-}

SSH_OPTS="-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=15 -o PreferredAuthentications=password,keyboard-interactive -o PubkeyAuthentication=no -o KexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group-exchange-sha1 -o HostKeyAlgorithms=+ssh-rsa -o Ciphers=+aes128-cbc,3des-cbc -o MACs=+hmac-sha1"
if [ -n "${AQT_SSH_OPTS:-}" ]; then
    SSH_OPTS="$SSH_OPTS $AQT_SSH_OPTS"
fi
TMP=$(mktemp -d "${TMPDIR:-/tmp}/aqt-deploy.XXXXXX")
OWN_SOCKET=1
if [ -n "${AQT_SSH_SOCKET:-}" ]; then
    if [ ! -S "$AQT_SSH_SOCKET" ]; then
        echo "error: SSH control socket not found: $AQT_SSH_SOCKET" >&2
        exit 1
    fi
    SOCK=$AQT_SSH_SOCKET
    OWN_SOCKET=0
else
    SOCK="$TMP/control.sock"
fi
cleanup() {
    if [ "$OWN_SOCKET" = "1" ] && [ -S "$SOCK" ]; then
        ssh -S "$SOCK" -O exit "$HOST" >/dev/null 2>&1 || true
        rm -f "$SOCK"
    fi
    rm -rf "$TMP"
}
trap cleanup EXIT

# Reuse one authenticated connection; old 10.1 sshd can throttle rapid
# repeated password authentications.
if [ "$OWN_SOCKET" = "1" ]; then
    if [ -n "${AQT_SSH_PASS:-}" ]; then
        if ! command -v sshpass >/dev/null 2>&1; then
            echo "error: sshpass is required when AQT_SSH_PASS is set" >&2
            exit 1
        fi
        sshpass -p "$AQT_SSH_PASS" ssh $SSH_OPTS -M -S "$SOCK" -fN "$HOST"
    else
        ssh $SSH_OPTS -M -S "$SOCK" -fN "$HOST"
    fi
fi
SSH="ssh -S $SOCK $SSH_OPTS"

# Detect the target early so we can verify the required OpenSSH bundle exists
# before uploading anything.
REMOTE_UNAME=$($SSH "$HOST" 'uname -r')
OS_MAJOR=$(printf '%s\n' "$REMOTE_UNAME" | cut -d. -f1)
TARGET=10.1
PROFILE=puma
if [ "$OS_MAJOR" = "8" ]; then
    TARGET=10.4
    PROFILE=tiger
fi
VENDOR_BUNDLE="$ROOT/vendor/openssh/$PROFILE"
if [ ! -x "$VENDOR_BUNDLE/bin/ssh" ]; then
    echo "error: bundled OpenSSH is missing: $VENDOR_BUNDLE/bin/ssh" >&2
    echo "Rebuild it with: tools/build-openssh.sh --target $PROFILE" >&2
    echo "(set AQT_TIGER_SSH_OPTS/AQT_PUMA_SSH_OPTS if your SSH sockets differ)" >&2
    exit 1
fi
echo "== target $HOST: Mac OS X $TARGET ($PROFILE) =="

echo "== packing source =="
(
    cd "$ROOT"
    COPYFILE_DISABLE=1 COPY_EXTENDED_ATTRIBUTES_DISABLE=1 \
        tar --format ustar -czf "$TMP/aquaterm-src.tgz" \
            --exclude ./.git --exclude ./build --exclude .DS_Store .
)
SRC_SIZE=$(wc -c < "$TMP/aquaterm-src.tgz" | tr -d ' ')
echo "source archive: $SRC_SIZE bytes"

# Old 10.1 sshd/scp can return success without leaving the file in /tmp, and
# old scp does not truncate existing files.  Stream over ssh with `cat >`
# (which truncates) and verify the byte count.
upload_file() {
    src=$1
    dest=$2
    label=$3
    want=$(wc -c < "$src" | tr -d ' ')
    echo "== uploading $label ($want bytes) =="
    $SSH "$HOST" "cat > '$dest'" < "$src"
    got=$($SSH "$HOST" "wc -c < '$dest'" | tr -d ' ')
    if [ "$got" != "$want" ]; then
        echo "error: upload size mismatch for $label: expected $want, got $got" >&2
        exit 1
    fi
}

upload_file "$TMP/aquaterm-src.tgz" /tmp/aquaterm-deploy-src.tgz source

echo "== remote extract, build, install =="
# shellcheck disable=SC2086
$SSH "$HOST" sh <<REMOTE
set -e
SRC_DIR="\${AQT_REMOTE_SRC:-$REMOTE_SRC}"
if [ -z "\$SRC_DIR" ]; then SRC_DIR="\$HOME/Development/AquaTerm"; fi
APP_DIR="\${AQT_REMOTE_APP_DIR:-$REMOTE_APP_DIR}"
if [ -z "\$APP_DIR" ]; then APP_DIR="\$HOME/Applications"; fi

if [ ! -s /tmp/aquaterm-deploy-src.tgz ]; then
    echo "error: source archive missing on target (/tmp/aquaterm-deploy-src.tgz)" >&2
    exit 1
fi
if ! tar tzf /tmp/aquaterm-deploy-src.tgz >/dev/null 2>&1; then
    echo "error: source archive is corrupt on target (/tmp/aquaterm-deploy-src.tgz)" >&2
    exit 1
fi
rm -rf "\$SRC_DIR"
mkdir -p "\$SRC_DIR"
tar xzf /tmp/aquaterm-deploy-src.tgz -C "\$SRC_DIR"
rm -f /tmp/aquaterm-deploy-src.tgz

cd "\$SRC_DIR"
OS_MAJOR=\`uname -r | cut -d. -f1\`
TARGET=$TARGET
echo "-- building AquaTerm (\$TARGET) --"
sh build.sh "\$TARGET" > /tmp/aquaterm-build.log 2>&1 || {
    echo "build failed; last log lines:" >&2
    tail -80 /tmp/aquaterm-build.log >&2
    exit 1
}
tail -3 /tmp/aquaterm-build.log

echo "-- installing to \$APP_DIR/AquaTerm.app --"
mkdir -p "\$APP_DIR"
rm -rf "\$APP_DIR/AquaTerm.app"
cp -Rp "\$SRC_DIR/build/AquaTerm.app" "\$APP_DIR/AquaTerm.app"
if [ -x /Developer/Tools/SetFile ]; then
    /Developer/Tools/SetFile -a B -t APPL -c '????' "\$APP_DIR/AquaTerm.app" 2>/dev/null || true
    /Developer/Tools/SetFile -a B -t APPL -c '????' "\$SRC_DIR/build/AquaTerm.app" 2>/dev/null || true
fi
echo "Installed: \$APP_DIR/AquaTerm.app"
du -sk "\$APP_DIR/AquaTerm.app"
if [ -x "\$APP_DIR/AquaTerm.app/Contents/Resources/bin/ssh" ]; then
    "\$APP_DIR/AquaTerm.app/Contents/Resources/bin/ssh" -V 2>&1
else
    echo "warning: app was built without bundled OpenSSH" >&2
fi
REMOTE
echo "== done =="
