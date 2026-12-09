#!/bin/sh
# Copy every overlay port over its counterpart in /usr/ports.
set -eu
cd "$(dirname "$0")"
for makefile in */*/Makefile; do
	port=${makefile%/Makefile}
	rm -rf "/usr/ports/${port}"
	cp -Rp "${port}" "/usr/ports/${port}"
done
chown -R root:wheel /usr/ports
