#!/bin/sh
# Delete distfiles no port in the tree or the overlay still lists in distinfo.
set -eu

ptname=HEAD
overlay=overlay
treesdir=/usr/local/poudriere/ports

remove=no
while getopts p:y opt; do
	case ${opt} in
	p)	ptname=${OPTARG} ;;
	y)	remove=yes ;;
	*)	echo "usage: ${0##*/} [-y] [-p tree]" >&2; exit 1 ;;
	esac
done

. /usr/local/etc/poudriere.conf
cache=${DISTFILES_CACHE%/}

keep=$(mktemp)
stale=$(mktemp)
doomed=$(mktemp)
trap 'rm -f "${keep}" "${stale}" "${doomed}"' EXIT HUP INT TERM

# poudriere distclean cannot read the overlay (it has no Mk/), so its distinfo
# files are read directly; SIZE lines already carry any DIST_SUBDIR.
awk -v cache="${cache}" '/^SIZE/ { print cache "/" substr($2, 2, length($2) - 2) }' \
	"${treesdir}/${overlay}"/*/*/distinfo* | sort -u > "${keep}"
poudriere distclean -n -a -p "${ptname}" | grep "^${cache}/" | sort -u > "${stale}"

comm -12 "${stale}" "${keep}" | sed 's/^/kept for the overlay: /'
comm -23 "${stale}" "${keep}" > "${doomed}"
if [ "${remove}" = yes ]; then
	xargs rm -f < "${doomed}"
	find -x "${cache}/" -type d -mindepth 1 -empty -delete
	echo "removed $(wc -l < "${doomed}") distfiles"
else
	cat "${doomed}"
	echo "$(wc -l < "${doomed}") distfiles would be removed; rerun with -y to remove them"
fi
