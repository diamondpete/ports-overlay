#!/bin/sh
# Run poudriere distclean on the tree without losing the overlays' distfiles.
set -eu

ptname=HEAD
overlays="overlay ports"
treesdir=/usr/local/poudriere/ports
hide=.overlay-keep.

usage() {
	cat <<EOF
usage: ${0##*/} [-hny] [-p tree]

Run poudriere distclean -a on a ports tree, keeping the distfiles that the
${overlays} overlays list.

  -h, --help   show this help
  -n           list the stale distfiles only
  -p tree      use this ports tree instead of ${ptname}
  -y           remove them without asking
EOF
}

case " $* " in *" --help "*) usage; exit 0 ;; esac

flags=
while getopts hnp:y opt; do
	case ${opt} in
	h)	usage; exit 0 ;;
	n|y)	flags="${flags} -${opt}" ;;
	p)	ptname=${OPTARG} ;;
	*)	usage >&2; exit 1 ;;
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
