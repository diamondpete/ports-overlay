#!/bin/sh
# Update a port to its latest PyPI or GitHub release, commit it and write a
# patch.  Anything that needs a person is left uncommitted.
set -eu

jail=151Ramd64
ptname=HEAD
overlay=overlay
treesdir=/usr/local/poudriere/ports
worktree=/usr/local/poudriere/portupdate
testtree=portupdate

dryRun=no
runTest=no
new=
while getopts ntv: opt; do
	case ${opt} in
	n)	dryRun=yes ;;
	t)	runTest=yes ;;
	v)	new=${OPTARG} ;;
	*)	echo "usage: ${0##*/} [-nt] [-v version] [origin]" >&2; exit 1 ;;
	esac
done
shift $((OPTIND - 1))

if [ $# -eq 0 ]; then
	port=$(make -VPKGORIGIN)
else
	port=${1%%@*}
	port=${port%/}
fi

outdir=$(pwd)
repo=${treesdir}/${ptname}
portdir=${worktree}/${port}
tmp=$(mktemp -d /tmp/portupdate.XXXXXX)
edited=no
registered=no

die() {
	echo "${0##*/}: $*" >&2
	if [ "${edited}" = yes ] && [ "${dryRun}" = no ]; then
		echo "The edits so far are in ${portdir}" >&2
	fi
	exit 1
}

cleanup() {
	if [ "${registered}" = yes ]; then
		poudriere ports -d -k -p "${testtree}" </dev/null >/dev/null || :
	fi
	if [ "${dryRun}" = yes ] && [ "${edited}" = yes ]; then
		git -C "${worktree}" checkout -q -- "${port}"
	fi
	rm -rf "${tmp}"
}
trap cleanup EXIT
trap 'exit 1' HUP INT PIPE TERM

hold() {
	echo "  - $*" >> "${tmp}/holds"
}

pmake() {
	make -C "${portdir}" PORTSDIR="${worktree}" WRKDIRPREFIX="${tmp}/work" \
		DISTDIR="${worktree}/distfiles" BATCH=yes NO_IGNORE=yes "$@"
}

# The lines of a source archive that say what the project needs.
requirements() {
	archive=${worktree}/distfiles/$1
	tar -tf "${archive}" > "${tmp}/list"
	for name in PKG-INFO pyproject.toml setup.cfg setup.py; do
		path=$(grep -E "^[^/]+/${name}\$" "${tmp}/list" | head -n 1)
		[ -n "${path}" ] || continue
		tar -xOf "${archive}" "${path}" | tr -d '\r' > "${tmp}/${name}"
		case ${name} in
		PKG-INFO)
			grep -E '^Requires-(Dist|Python):' "${tmp}/${name}" | sort || :
			;;
		pyproject.toml)
			awk '
			/^\[/ { section = $0; inList = 0 }
			section ~ /^\[(build-system|project\.optional-dependencies|tool\.poetry\.(dependencies|extras))\]/
			section !~ /^\[project\]/ { next }
			inList || /^(dependencies|requires-python)[ \t]*=/ {
				print
				if (/\][ \t]*(#.*)?$/)
					inList = 0
				else if (/^dependencies/)
					inList = 1
			}' "${tmp}/${name}"
			;;
		setup.cfg)
			awk '
			/^\[/ { section = $0 }
			section ~ /^\[options(\.extras_require)?\]/' "${tmp}/${name}"
			;;
		setup.py)
			grep -viE 'version|programming language' "${tmp}/${name}" || :
			;;
		esac
	done
}

firstArchive() {
	pmake -V _CKSUMFILES | tr ' ' '\n' | grep -v '^rust/crates/' |
		grep -E '\.(tar\.[a-z0-9]+|tgz|zip)$' | head -n 1
}

usesFeature() {
	pmake -V USES | tr ' ' '\n' | grep -qE "^$1(:|\$)"
}

quietly() {
	if ! pmake "$@" > "${tmp}/log" 2>&1; then
		cat "${tmp}/log" >&2
		die "make $* failed"
	fi
}

# PORTSCOUT is how a maintainer says which versions a port may move to.
applyPortscout() {
	cp "$1" "$2"
	for rule in $(pmake -V PORTSCOUT); do
		case ${rule} in
		limit:*)
			regex=$(echo "${rule#limit:}" | sed 's/\\d/[0-9]/g')
			grep -E -e "${regex}" "$2" > "$2.next" || :
			mv "$2.next" "$2"
			;;
		skipv:*)
			echo "${rule#skipv:}" | tr ',' '\n' > "${tmp}/skip"
			grep -vxF -f "${tmp}/skip" "$2" > "$2.next" || :
			mv "$2.next" "$2"
			;;
		ignore:1|limitw:*)
			die "PORTSCOUT has ${rule}, so choose a version with -v"
			;;
		esac
	done
}

tools="git jq pkg portclippy portedit portfmt portlint"
[ "${runTest}" = no ] || tools="${tools} poudriere"
for tool in ${tools}; do
	command -v "${tool}" >/dev/null || die "${tool} is not installed"
done

# A separate checkout, so a running poudriere never sees the edits.
git -C "${repo}" fetch -q origin
if [ ! -e "${worktree}/.git" ]; then
	git -C "${repo}" worktree add -q --detach "${worktree}" origin/HEAD
fi
if [ -n "$(git -C "${worktree}" status --porcelain)" ]; then
	git -C "${worktree}" status --short >&2
	die "${worktree} has unfinished edits; commit or discard them first"
fi
git -C "${worktree}" checkout -q --detach origin/HEAD
[ -f "${portdir}/Makefile" ] || die "no such port: ${port}"

old=$(pmake -V DISTVERSION)
awk -v v="${old}" '/^(PORT|DIST)VERSION=/ && $2 == v { found = 1 } END { exit !found }' \
	"${portdir}/Makefile" || die "${port} does not set its version directly"
if grep -qE '^GH_(TAGNAME|TUPLE)[?+]?=' "${portdir}/Makefile"; then
	die "${port} sets GH_TAGNAME or GH_TUPLE, which need updating by hand"
fi
if usesFeature go; then
	die "${port} uses go, whose module list needs updating by hand"
fi

project=$(pmake -V MASTER_SITES | tr ' ' '\n' |
	sed -n 's|.*pythonhosted\.org/packages/source/./\([^/]*\)/.*|\1|p' | head -n 1)
if [ -n "${project}" ]; then
	from="PyPI project ${project}"
	fetch -qo "${tmp}/json" "https://pypi.org/pypi/${project}/json" || die "cannot read ${from}"
	jq -r '.releases | to_entries[]
		| select(any(.value[]; .packagetype == "sdist" and (.yanked | not))) | .key' \
		"${tmp}/json" > "${tmp}/versions"
elif [ -n "$(pmake -V USE_GITHUB)" ]; then
	repository=$(pmake -V GH_ACCOUNT)/$(pmake -V GH_PROJECT)
	case ${repository} in
	*[:\ ]*) die "${port} downloads from more than one GitHub project" ;;
	esac
	from="GitHub project ${repository}"
	fetch -qo "${tmp}/json" "https://api.github.com/repos/${repository}/releases?per_page=100" ||
		die "cannot read ${from}"
	jq -r '.[] | select(.draft or .prerelease | not) | .tag_name' "${tmp}/json" > "${tmp}/tags"
	if [ ! -s "${tmp}/tags" ]; then
		git ls-remote --refs --tags "https://github.com/${repository}" |
			sed 's|.*refs/tags/||' > "${tmp}/tags"
	fi
	prefix=$(pmake -V DISTVERSIONPREFIX)
	suffix=$(pmake -V DISTVERSIONSUFFIX)
	: > "${tmp}/versions"
	while read -r tag; do
		case ${tag} in
		"${prefix}"*"${suffix}")
			tag=${tag#"${prefix}"}
			echo "${tag%"${suffix}"}" >> "${tmp}/versions"
			;;
		esac
	done < "${tmp}/tags"
else
	die "${port} comes from neither PyPI nor GitHub"
fi

if [ -z "${new}" ]; then
	grep -E '^[0-9]+(\.[0-9]+)*(\.post[0-9]+)?$' "${tmp}/versions" > "${tmp}/stable" ||
		die "${from} has no stable version"
	applyPortscout "${tmp}/stable" "${tmp}/allowed"
	new=$(sort -V "${tmp}/allowed" | tail -n 1)
	[ -n "${new}" ] || die "PORTSCOUT allows no version of ${from}"
fi
if [ "$(pkg version -t "${old}" "${new}")" != "<" ]; then
	echo "${port} is already at ${old} (${from} offers ${new})"
	exit 0
fi
echo "${port}: ${old} -> ${new} (${from})"

if pmake checksum > "${tmp}/log" 2>&1; then
	oldArchive=$(firstArchive)
else
	oldArchive=
fi

edited=yes
# A suffix must be passed along, or portedit removes it from the Makefile.
rawSuffix=$(awk '/^DISTVERSIONSUFFIX=/ { print $2 }' "${portdir}/Makefile")
portedit set-version -i "${new}${rawSuffix}" "${portdir}/Makefile"
[ "$(pmake -V DISTVERSION)" = "${new}" ] || die "portedit did not set the version to ${new}"

if [ -n "${project}" ]; then
	jq -r --arg v "${new}" '.releases[$v] // [] | .[] | select(.packagetype == "sdist") | .filename' \
		"${tmp}/json" > "${tmp}/sdists"
	[ -s "${tmp}/sdists" ] || die "${from} has no source download for ${new}"
	pmake -V DISTFILES | tr ' ' '\n' | sed 's/:.*//; /^rust\/crates\//d' > "${tmp}/distfiles"
	if ! grep -qxF -f "${tmp}/sdists" "${tmp}/distfiles"; then
		die "PyPI calls the download $(cat "${tmp}/sdists"), but the port expects" \
			"$(tr '\n' ' ' < "${tmp}/distfiles")(set DISTNAME)"
	fi
fi

quietly makesum
if usesFeature cargo; then
	quietly cargo-crates-merge
	# cargo-crates-merge hides a failed makesum.
	quietly checksum
fi

newArchive=$(firstArchive)
if [ -z "${oldArchive}" ] || [ -z "${newArchive}" ] || [ "${oldArchive}" = "${newArchive}" ]; then
	hold "the old and new sources could not be compared, so check the dependencies"
else
	requirements "${oldArchive}" > "${tmp}/old"
	requirements "${newArchive}" > "${tmp}/new"
	if [ ! -s "${tmp}/new" ]; then
		hold "the source does not list its dependencies, so check them"
	elif ! diff -u "${tmp}/old" "${tmp}/new" > "${tmp}/diff"; then
		echo "== requirements"
		sed 1,2d "${tmp}/diff"
		hold "the requirements changed, see above"
	fi
fi

portfmt -i "${portdir}/Makefile"
echo "== portclippy"
portclippy "${portdir}/Makefile" || :
echo "== portlint -A"
(cd "${portdir}" && PORTSDIR=${worktree} portlint -A) || hold "portlint -A found errors, see above"

if ! pmake -V USE_PYTHON | grep -qw autoplist; then
	hold "the port does not use autoplist, so check pkg-plist"
elif [ -e "${portdir}/pkg-plist" ]; then
	hold "the port has a pkg-plist besides autoplist, so check it"
fi

echo "== changes"
git -C "${worktree}" --no-pager diff -- "${port}"

if [ "${dryRun}" = yes ]; then
	if [ -s "${tmp}/holds" ]; then
		echo "Would not commit, because:"
		cat "${tmp}/holds"
	fi
	echo "Dry run: nothing was kept."
	exit 0
fi

# testport takes one ports tree, so the new version goes in as an overlay that
# holds only this port and comes before the usual one.
if [ "${runTest}" = yes ] && [ ! -s "${tmp}/holds" ]; then
	if poudriere ports -lnq | grep -qx "${testtree}"; then
		die "poudriere already has a ports tree named ${testtree}"
	fi
	mkdir -p "${tmp}/tree/${port%/*}"
	cp -R "${portdir}" "${tmp}/tree/${port}"
	poudriere ports -c -p "${testtree}" -m null -M "${tmp}/tree"
	registered=yes
	poudriere testport -j "${jail}" -p "${ptname}" -O "${testtree}" -O "${overlay}" "${port}" ||
		hold "poudriere testport failed, see above"
fi

message="${port}: update to ${new}"
if [ -s "${tmp}/holds" ]; then
	echo
	echo "Not committed, because:"
	cat "${tmp}/holds"
	echo "Finish it in ${portdir}, then:"
	echo "  cd ${worktree}"
	echo "  git commit -m \"${message}\" -- ${port}"
	echo "  git format-patch -o ${outdir} origin/HEAD"
	exit 1
fi

git -C "${worktree}" commit -q -m "${message}" -- "${port}"
git -C "${worktree}" format-patch -o "${outdir}" origin/HEAD
if [ "${runTest}" = no ]; then
	echo "Not build-tested."
fi
