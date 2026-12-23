#!/bin/sh
# Minimal mktemp(1) for Mac OS X 10.1, which does not ship one.
# The bundled OpenSSH contrib/ssh-copy-id only needs `mktemp -d template`.
set -e

mode=file
if [ "$1" = "-d" ]; then
    mode=dir
    shift
fi

if [ $# -ne 1 ]; then
    echo "usage: mktemp [-d] template" >&2
    exit 2
fi

template=$1
case "$template" in
    *X) ;;
    *)
        echo "mktemp: template must end in one or more X characters" >&2
        exit 1
        ;;
esac

prefix=${template%%X*}
n=0
while [ "$n" -lt 1000 ]; do
    candidate="${prefix}$$.$n"
    if [ "$mode" = "dir" ]; then
        if mkdir "$candidate" 2>/dev/null; then
            # ssh-copy-id runs with umask 0177, which would otherwise leave
            # the new directory without search permission.
            chmod 700 "$candidate"
            printf '%s\n' "$candidate"
            exit 0
        fi
    else
        if ( set -C; : > "$candidate" ) 2>/dev/null; then
            printf '%s\n' "$candidate"
            exit 0
        fi
    fi
    n=$(expr "$n" + 1)
done

echo "mktemp: could not create a unique name from $template" >&2
exit 1
