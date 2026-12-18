#!/bin/sh
# Run poudriere distclean on the tree without losing the overlays' distfiles.
set -eu

ptname=HEAD
overlays="overlay ports"
treesdir=/usr/local/poudriere/ports
hide=.overlay-keep.

flags=
while getopts np:y opt; do
	case ${opt} in
	n|y)	flags="${flags} -${opt}" ;;
	p)	ptname=${OPTARG} ;;
	*)	echo "usage: ${0##*/} [-ny] [-p tree]" >&2; exit 1 ;;
	esac
done

. /usr/local/etc/poudriere.conf
cache=${DISTFILES_CACHE%/}

restore() {
	find -x "${cache}/" -type f -name "${hide}*" | while read -r f; do
		mv "${f}" "${f%/*}/${f##*/"${hide}"}"
	done
}

# poudriere distclean cannot read the overlays (they have no Mk/) but skips
# dotfiles, so their distfiles are renamed out of its sight for the run.
restore
trap restore EXIT
trap 'exit 1' HUP INT TERM
for o in ${overlays}; do
	awk '/^SIZE/ { print substr($2, 2, length($2) - 2) }' "${treesdir}/${o}"/*/*/distinfo*
done | sort -u | while read -r f; do
	if [ -f "${cache}/${f}" ]; then
		mv "${cache}/${f}" "$(dirname "${cache}/${f}")/${hide}${f##*/}"
	fi
done

poudriere distclean -a -p "${ptname}" ${flags}
