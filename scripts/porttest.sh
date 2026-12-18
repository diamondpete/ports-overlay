#!/bin/sh
# Build a port and its test dependencies in a poudriere jail, then hand over an
# interactive shell to run "make test" in.
set -eu

jail=152Ramd64
ptname=HEAD
overlays=
treesdir=/usr/local/poudriere/ports
poudriered=/usr/local/etc/poudriere.d

usage() {
	cat <<EOF
usage: ${0##*/} [-hor] [-O tree] [-p tree] [-s option] [-u option] [origin]

Build a port and every dependency make test needs in a poudriere jail, then
open a shell in the jail to run make test.  With no origin it takes the port
in the current directory.  Exits 1 if the port itself failed to build.

  -h, --help   show this help
  -O tree      add the overlay tree, ahead of the -o ones; repeatable
  -o           add the overlay and ports overlays
  -p tree      use this ports tree instead of ${ptname}
  -r           keep the shell as root instead of nobody
  -s option    force option on for the port under test; repeatable
  -u option    force option off for the port under test; repeatable
EOF
}

case " $* " in *" --help "*) usage; exit 0 ;; esac

asRoot=no
setForce="NLS DOCS"
unsetForce=
extra=
while getopts hO:op:rs:u: opt; do
	case ${opt} in
	h)	usage; exit 0 ;;
	O)	extra="${extra:+${extra} }${OPTARG}" ;;
	o)	overlays="overlay ports" ;;
	p)	ptname=${OPTARG} ;;
	r)	asRoot=yes ;;
	s)	setForce="${setForce} ${OPTARG}" ;;
	u)	unsetForce="${unsetForce:+${unsetForce} }${OPTARG}" ;;
	*)	usage >&2; exit 1 ;;
	esac
done
shift $((OPTIND - 1))
overlays="${extra:+${extra} }${overlays}"

if [ $# -eq 0 ]; then
	port=$(make -VPKGORIGIN)
else
	port=$1
fi

portvar=$(echo "${port%%@*}" | tr / _)
portsdir=${treesdir}/${ptname}
portdir=${portsdir}/${port%%@*}
# poudriere takes a port from the first overlay that has it
overlayFlags=${overlays:+$(printf ' -O %s' ${overlays})}
for o in ${overlays}; do
	mnt=$(cat "${poudriered}/ports/${o}/mnt" 2>/dev/null) || mnt=${treesdir}/${o}
	if [ -d "${mnt}/${port%%@*}" ]; then
		portdir=${mnt}/${port%%@*}
		break
	fi
done

# make test runs every phase from fetch, so the shell needs all of their deps.
# Entries are pattern:origin[:target]; keep the origin, never a trailing target.
# PORTSDIR points an overlay port at the tree it overlays, which holds Mk/.
dependsRaw=$(make -C "${portdir}" PORTSDIR="${portsdir}" \
	"${portvar}_SET_FORCE=${setForce}" "${portvar}_UNSET_FORCE=${unsetForce}" \
	-VFETCH_DEPENDS -VEXTRACT_DEPENDS -VPATCH_DEPENDS -VBUILD_DEPENDS \
	-VLIB_DEPENDS -VRUN_DEPENDS -VTEST_DEPENDS)
# The jail's WITH_CCACHE_BUILD adds devel/ccache, which the host make cannot see.
depends=$(echo ${dependsRaw} devel/ccache | tr ' ' '\n' | cut -d: -f2 | sort -u)

# Run the interactive shell as nobody rather than root, so fixtures that spawn
# a daemon are not refused.  poudriere reads this file last, after
# poudriere.conf and the per-tree and per-jail ones, so it wins.  With
# CCACHE_DIR set, poudriere.conf needs CCACHE_DIR_NON_ROOT_SAFE=yes (see
# scripts/README.md).  -r pins root instead.
conf=${poudriered}/${jail}-${ptname}-poudriere.conf
# For the port under test only, NLS (so translation tests have a locale), DOCS
# (so the docs build is tested too) and -s options are forced on and -u
# options off; _SET_FORCE and _UNSET_FORCE outrank saved options, dependencies
# keep theirs.
makeconf=${poudriered}/${jail}-${ptname}-make.conf
for f in "${conf}" "${makeconf}"; do
	if [ -e "${f}" ]; then
		echo "${0##*/}: ${f} exists, refusing to overwrite it" >&2
		exit 1
	fi
done
trap 'rm -f "${conf}" "${makeconf}"' EXIT HUP INT TERM
if [ "${asRoot}" = yes ]; then
	echo "BUILD_AS_NON_ROOT=no" > "${conf}"
else
	echo "BUILD_AS_NON_ROOT=yes" > "${conf}"
fi
# TMPFS_BLACKLIST covers only poudriere's own builds, not make test in the shell
echo "USE_TMPFS=no" >> "${conf}"
echo "${portvar}_SET_FORCE+=${setForce}" > "${makeconf}"
if [ -n "${unsetForce}" ]; then
	echo "${portvar}_UNSET_FORCE+=${unsetForce}" >> "${makeconf}"
fi

# bulk -C cleans every origin it is given, so the port is rebuilt on its own
# first; a failed port is left out of the shell's run so it can be debugged there
built=yes
if ! poudriere bulk -C -j "${jail}" -p "${ptname}" ${overlayFlags} ${port}; then
	built=no
	port=
fi
poudriere bulk -i -j "${jail}" -p "${ptname}" ${overlayFlags} ${port} ${depends}
[ "${built}" = yes ]
