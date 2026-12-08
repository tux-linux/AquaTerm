#!/bin/sh
# Double-click in Finder to launch the AquaTerm demo.
cd "$(dirname "$0")"
exec build/AquaTerm.app/Contents/MacOS/AquaTerm --demo
