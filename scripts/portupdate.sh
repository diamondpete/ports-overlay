#!/bin/sh
# Update a port to its latest PyPI or GitHub release, commit it and write a
# patch.  Anything that needs a person is left uncommitted.
set -eu

. "$(dirname "$(realpath "$0")")/portlib.sh"

usage() {
	cat <<EOF
usage: ${0##*/} [-fhint] [-v version] [origin]

Update a port to its latest PyPI or GitHub release in ${worktree},
commit it and write a patch into the current directory.  With no origin it
takes the port in the current directory.

  -f           discard unfinished edits in ${worktree} first
  -h, --help   show this help
  -i           open a porttest.sh shell to run make test, and commit unless
               the port failed to build
  -n           show the result, then undo it
  -t           run poudriere testport, and commit only if it passes
  -v version   use this version instead of the latest one
EOF
}

case " $* " in *" --help "*) usage; exit 0 ;; esac

discard=no
dryRun=no
runTest=no
runShell=no
new=
while getopts fhintv: opt; do
	case ${opt} in
	f)	discard=yes ;;
	h)	usage; exit 0 ;;
	i)	runShell=yes ;;
	n)	dryRun=yes ;;
	t)	runTest=yes ;;
	v)	new=${OPTARG} ;;
	*)	usage >&2; exit 1 ;;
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
portdir=${worktree}/${port}
paths=${port}
tmp=$(mktemp -d /tmp/portupdate.XXXXXX)

undo() {
	git -C "${worktree}" checkout -q -- "${port}"
}

trap cleanup EXIT
trap 'exit 1' HUP INT PIPE TERM

named='
function named(text) {
	match(text, /^[A-Za-z0-9][A-Za-z0-9._-]*/)
	text = tolower(substr(text, 1, RLENGTH))
	gsub(/[-_.]+/, "-", text)
	return text
}'

raisePython() {
	if [ -n "$1" ]; then before=$(minimumPython "$1"); else before=0; fi
	after=$(minimumPython "$2")
	if [ -z "${before}" ] || [ -z "${after}" ] || [ "${after}" -lt "${before}" ]; then
		hold "the Python requirement changed from \"$1\" to \"$2\""
		return
	fi
	oldest=$(pmake -V _PYTHON_VERSIONS | tr ' ' '\n' | sed -n 's/^3\.\([0-9]*\)$/\1/p' |
		sort -n | head -n 1)
	[ "${after}" -gt "${oldest}" ] && [ "${after}" -ge 13 ] || return 0
	uses=$(pmake -V USES | tr ' ' '\n' | grep -E '^python(:|$)') || uses=
	if ! echo "${uses}" | grep -qE '^python(:(3\.[0-9]+\+)?(,?[a-z]+)*)?$'; then
		hold "USES needs python:3.${after}+"
		return
	fi
	current=$(echo "${uses}" | sed -n 's/.*[:,]3\.\([0-9]*\)+.*/\1/p')
	[ -z "${current}" ] || [ "${current}" -lt "${after}" ] || return 0
	awk -v want="3.${after}+" '
	/^USES[+?]?=/ { inUses = 1 }
	inUses {
		if (match($0, /[ \t]python(:[^ \t]*)?([ \t]|$)/)) {
			start = RSTART
			rest = substr($0, start + 1)
			match(rest, /^[^ \t]*/)
			args = substr(rest, 8, RLENGTH - 7)
			sub(/3\.[0-9]+\+,?/, "", args)
			$0 = substr($0, 1, start) "python:" want (args == "" ? "" : "," args) substr(rest, RLENGTH + 1)
		}
		inUses = /\\$/
	}
	{ print }' "${portdir}/Makefile" > "${tmp}/Makefile"
	cp "${tmp}/Makefile" "${portdir}/Makefile"
	if ! pmake -V USES | tr ' ' '\n' | grep -qE "^python:3\.${after}\+(,[a-z]+)*\$"; then
		hold "USES needs python:3.${after}+"
	fi
	if grep -q PYTHON_REL "${portdir}/Makefile"; then
		hold "the port has PYTHON_REL checks, which python:3.${after}+ may make pointless"
	fi
}

# $1 is a normalized name, $2 whether upstream needed it on every platform.
dropDependency() {
	pattern=$(echo "$1" | sed 's/-/[-_.]+/g')
	if ! grep -qiE "\}${pattern}(\[[^]]*\])?[<>=]" "${portdir}/Makefile"; then
		[ "$2" = sometimes ] || hold "$1 is no longer required, but the port does not list it by that name"
		return 0
	fi
	awk -v name="$1" '
	function flush(	count, word, i, kept, token) {
		count = split(joined, word, /[ \t]+/)
		kept = ""
		for (i = 1; i <= count; i++) {
			token = tolower(word[i])
			sub(/^\$\{python_pkgnameprefix\}/, "", token)
			sub(/[\[<>=].*/, "", token)
			gsub(/[-_.]+/, "-", token)
			if (word[i] != "" && token != name)
				kept = kept (kept == "" ? "" : " \\\n\t\t") word[i]
		}
		if (kept != "")
			print "RUN_DEPENDS=\t" kept
		joined = ""
	}
	/^\.[ \t]*(if|for)/ { depth++ }
	/^\.[ \t]*end/ { depth-- }
	depth == 0 && /^RUN_DEPENDS=/ { inRun = 1; sub(/^RUN_DEPENDS=/, "") }
	inRun {
		inRun = /\\$/
		sub(/\\$/, "")
		joined = joined " " $0
		if (!inRun)
			flush()
		next
	}
	{ print }' "${portdir}/Makefile" > "${tmp}/Makefile"
	cp "${tmp}/Makefile" "${portdir}/Makefile"
	if grep -qiE "\}${pattern}(\[[^]]*\])?[<>=]" "${portdir}/Makefile" ||
		pmake -V RUN_DEPENDS | tr ' ' '\n' | grep -qiE "^py3[0-9]+-${pattern}(\[|[<>=])"; then
		hold "$1 is no longer required, but the port still mentions it"
	fi
}

# Make the requirement changes that need no judgement, and hold for the rest.
applyRequirements() {
	diff "${tmp}/old" "${tmp}/new" | grep '^[<>] ' > "${tmp}/changes" || :
	: > "${tmp}/dropped"
	: > "${tmp}/python"
	: > "${tmp}/tests"
	: > "${tmp}/added"
	awk -v dir="${tmp}" "${extraPurpose}${named}"'
	function purpose(line) {
		if (!match(line, /extra *== *["\047][^"\047]+/))
			return ""
		line = substr(line, RSTART, RLENGTH)
		sub(/^extra *== *["\047]/, "", line)
		return extraPurpose(line)
	}
	FILENAME ~ /\/old$/ {
		if ($1 == "extra" && purpose($0) == "test")
			tested[named($2)] = 1
		had[$1 " " named($2)] = 1
		next
	}
	FILENAME ~ /\/new$/ {
		if ($1 == "run" || $1 == "extra" || $1 == "build")
			wanted[named($2)] = 1
		else if ($1 != "python")
			raw = raw "\n" tolower($0)
		next
	}
	$2 == "python" {
		print $1, substr($0, 10) > (dir "/python")
		next
	}
	$1 == "<" && $2 == "run" && !(named($3) in wanted) && !index(raw, named($3)) {
		if (!index($0, ";"))
			gone[named($3)] = "always"
		else if (!(named($3) in gone))
			gone[named($3)] = "sometimes"
		next
	}
	$2 == "extra" && purpose($0) == "tool" { next }
	$2 == "extra" && purpose($0) == "test" {
		if ($1 == ">" && !(named($3) in tested))
			print named($3) > (dir "/tests")
		next
	}
	$1 == ">" && ($2 == "run" || $2 == "build") && !index($0, ";") && !(($2 " " named($3)) in had) {
		print $2, named($3), substr($0, length($1 " " $2 " ") + 1) > (dir "/added")
		next
	}
	{
		sign = $1 == "<" ? "-" : "+"
		print sign, substr($0, 3) > (dir "/unhandled")
	}
	END {
		for (name in gone)
			print name, gone[name] > (dir "/dropped")
	}' "${tmp}/old" "${tmp}/new" "${tmp}/changes"
	if [ -s "${tmp}/python" ]; then
		raisePython "$(sed -n 's/^< //p' "${tmp}/python" | head -n 1)" \
			"$(sed -n 's/^> //p' "${tmp}/python" | head -n 1)"
	fi
	while read -r name when; do
		dropDependency "${name}" "${when}"
	done < "${tmp}/dropped"
	while read -r kind name spec <&3; do
		addRequirement "${kind}" "${name}" "${spec}" ||
			echo "+ ${kind} ${spec}" >> "${tmp}/unhandled"
	done 3< "${tmp}/added"
	testDepends=$(pmake -V TEST_DEPENDS | tr ' ' '\n')
	if [ -n "${testDepends}" ]; then
		sort -u "${tmp}/tests" | while read -r name; do
			pattern=$(echo "${name}" | sed 's/-/[-_.]+/g')
			echo "${testDepends}" | grep -qiE "^py3[0-9]+-${pattern}[<>=]" ||
				hold "upstream's tests now use ${name}, which TEST_DEPENDS lacks"
		done
	fi
	if [ -s "${tmp}/unhandled" ]; then
		hold "these requirement changes need a person:"
		explainRequirements >> "${tmp}/holds"
	fi
}

# Pair the old and new form of each unhandled requirement, and say what the
# port lists for it and the dependency line the tree's port would take.
explainRequirements() {
	awk "${named}"'
	$2 == "run" || $2 == "build" || $2 == "extra" {
		spec = substr($0, length($1 " " $2 " ") + 1)
		group = ""
		if (match(spec, /extra *== *["\047][^"\047]+/)) {
			group = substr(spec, RSTART, RLENGTH)
			sub(/^extra *== *["\047]/, "", group)
			sub(/ *(;|and) *extra *== *["\047][^"\047]*["\047]/, "", spec)
		}
		key = $2 "|" named($3) "|" group
		if (!(key in before) && !(key in after))
			order[++count] = key
		if ($1 == "-")
			before[key] = spec
		else
			after[key] = spec
		next
	}
	{ others = others "other||||" $0 "\n" }
	END {
		for (i = 1; i <= count; i++)
			print order[i] "|" before[order[i]] "|" after[order[i]]
		printf "%s", others
	}' "${tmp}/unhandled" |
	while IFS='|' read -r kind name group before after; do
		case ${kind} in
		other)
			echo "      other packaging line: ${after}"
			continue
			;;
		build)
			what="build-system requirement"
			variable=BUILD_DEPENDS
			;;
		run)
			what="requirement"
			variable=RUN_DEPENDS
			;;
		extra)
			what="requirement of extra \"${group}\""
			variable=$(echo "${group}" | tr 'a-z.-' 'A-Z__')_RUN_DEPENDS
			;;
		esac
		if [ -z "${before}" ]; then
			echo "      new ${what}: ${after}"
		elif [ -z "${after}" ]; then
			echo "      dropped ${what}: ${before}"
		else
			echo "      changed ${what}: ${before} -> ${after}"
		fi
		pattern=$(echo "${name}" | sed 's/-/[-_.]+/g')
		listed=$(awk -v pattern="([}]|[[:space:]=])${pattern}([[][^]]*[]])?[<>=:]" '
		/^[A-Za-z0-9_]+[+?:!]?=/ { variable = $0; sub(/[+?:!]?=.*/, "", variable) }
		tolower($0) ~ pattern {
			line = $0
			if (line ~ /^[A-Za-z0-9_]+[+?:!]?=/)
				sub(/^[^=]*=/, "", line)
			gsub(/^[ \t]+|[ \t\\]+$/, "", line)
			print variable ": " line
		}' "${portdir}/Makefile")
		if [ -n "${listed}" ]; then
			echo "${listed}" | sed 's/^/        the port has, in /'
		else
			echo "        the port does not list it"
		fi
		[ -n "${after}" ] || continue
		origin=$(treePort "${name}")
		if [ -z "${origin}" ]; then
			echo "        the tree has no py-${name} port"
			continue
		fi
		version=$(treeVersion "${origin}") || version="an unknown version"
		bound=$(portBound "${after}")
		[ -n "${bound}" ] || bound='>0'
		echo "        ${origin} is at ${version}; for ${variable}:"
		echo "        $(dependencyLine "${origin}" "${bound}")"
	done
}

# The tree's py- port for a normalized PyPI name.
treePort() {
	for candidate in "$1" "$(echo "$1" | tr - _)" "$(echo "$1" | tr - .)"; do
		for dir in "${worktree}"/*/py-"${candidate}"; do
			if [ -f "${dir}/Makefile" ]; then
				echo "${dir#"${worktree}"/}"
				return 0
			fi
		done
	done
}

treeVersion() {
	make -C "${worktree}/$1" PORTSDIR="${worktree}" -V PORTVERSION </dev/null 2>/dev/null
}

# A requirement's version bounds as a dependency suffix, or nothing when they
# use an operator a dependency cannot express.
portBound() {
	bound=$(echo "$1" | sed 's/;.*//; s/[()[:space:]]//g; s/^[A-Za-z0-9._-]*//; s/^\[[^]]*\]//; s/,//g')
	if [ -z "${bound}" ]; then
		echo '>0'
	elif echo "${bound}" | grep -qE '^([<>]=?[0-9][0-9A-Za-z.]*)+$'; then
		echo "${bound}"
	fi
}

dependencyLine() {
	echo "\${PYTHON_PKGNAMEPREFIX}${1##*/py-}$2:$1@\${PY_FLAVOR}"
}

# Whether version $1 meets every bound in $2.
meets() {
	echo "$2" | grep -oE '[<>]=?[^<>]+' | while read -r part; do
		limit=${part#[<>]}
		limit=${limit#=}
		case ${part%"${limit}"}$(pkg version -t "$1" "${limit}") in
		'>=>'|'>=='|'>>'|'<=<'|'<=='|'<<') ;;
		*) exit 1 ;;
		esac
	done
}

# Add a new run or build requirement that a tree py- port meets, or fail so a
# person sees it.  $1 is run or build, $2 the normalized name, $3 the spec.
addRequirement() {
	variable=$(echo "$1" | tr a-z A-Z)_DEPENDS
	origin=$(treePort "$2")
	[ -n "${origin}" ] || return 1
	if pmake -V "${variable}" </dev/null | tr ' ' '\n' | grep -qE ":${origin}(@|\$)"; then
		return 0
	fi
	bound=$(portBound "$3")
	version=$(treeVersion "${origin}") || return 1
	[ -n "${bound}" ] && meets "${version}" "${bound}" || return 1
	if grep -qE "^${variable}=" "${portdir}/Makefile"; then
		mode=append
	elif grep -qE "^${variable}[+?:!]=" "${portdir}/Makefile"; then
		return 1
	else
		mode=create
	fi
	if [ "${variable}" = BUILD_DEPENDS ]; then
		following='^(RUN_DEPENDS|TEST_DEPENDS|USES)='
	else
		following='^(TEST_DEPENDS|USES)='
	fi
	awk -v variable="${variable}" -v mode="${mode}" -v following="${following}" \
		-v line="$(dependencyLine "${origin}" "${bound}")" '
	/^\.[ \t]*(if|for)/ { depth++ }
	/^\.[ \t]*end/ { depth-- }
	done || depth { print; next }
	mode == "append" && index($0, variable "=") == 1 { inside = 1 }
	inside && !/\\$/ {
		print $0 " \\"
		print "\t\t" line
		inside = 0
		done = 1
		next
	}
	mode == "create" && $0 ~ following {
		print variable "=\t" line
		done = 1
	}
	{ print }' "${portdir}/Makefile" > "${tmp}/Makefile"
	cp "${tmp}/Makefile" "${portdir}/Makefile"
	pmake -V "${variable}" </dev/null | tr ' ' '\n' | grep -qE ":${origin}(@|\$)" ||
		hold "adding $2 to ${variable} did not work"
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

requireTools git jq pkg portclippy portedit portfmt portlint
prepareWorktree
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
		applyRequirements
	fi
fi

conclude "${port}: update to ${new}"
