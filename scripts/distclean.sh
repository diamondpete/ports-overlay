#!/bin/sh
# Run poudriere distclean on the tree without losing the overlay's distfiles.
set -eu

ptname=HEAD
overlay=overlay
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

# poudriere distclean cannot read the overlay (it has no Mk/) but skips
# dotfiles, so the overlay's distfiles are renamed out of its sight for the run.
restore
trap restore EXIT
trap 'exit 1' HUP INT TERM
awk '/^SIZE/ { print substr($2, 2, length($2) - 2) }' \
	"${treesdir}/${overlay}"/*/*/distinfo* | sort -u | while read -r f; do
	if [ -f "${cache}/${f}" ]; then
		mv "${cache}/${f}" "$(dirname "${cache}/${f}")/${hide}${f##*/}"
	fi
done

poudriere distclean -a -p "${ptname}" ${flags}
