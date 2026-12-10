#!/bin/sh
# Compatibility wrapper; use ./build.sh 10.1.
exec "$(dirname "$0")/build.sh" 10.1
