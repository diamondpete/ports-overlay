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

discard=no
dryRun=no
runTest=no
new=
while getopts fntv: opt; do
	case ${opt} in
	f)	discard=yes ;;
	n)	dryRun=yes ;;
	t)	runTest=yes ;;
	v)	new=${OPTARG} ;;
	*)	echo "usage: ${0##*/} [-fnt] [-v version] [origin]" >&2; exit 1 ;;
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
			sed -n -e 's/^Requires-Python: */python /p' \
				-e '/^Requires-Dist:.*;.*extra *==/s/^Requires-Dist: */extra /p' \
				-e 's/^Requires-Dist: */run /p' "${tmp}/${name}" | sort
			;;
		pyproject.toml)
			awk '
			function scan(text,	i, c) {
				for (i = 1; i <= length(text); i++) {
					c = substr(text, i, 1)
					if (quote != "") {
						if (c == quote) {
							if (kind == "extra")
								item = item (index(item, ";") ? " and " : "; ") "extra == \"" group "\""
							print kind, item
							quote = ""
						} else
							item = item c
					} else if (c == "\"" || c == "\047") {
						quote = c
						item = ""
					} else if (c == "#")
						return
					else if (c == "]") {
						kind = ""
						return
					}
				}
			}
			kind != "" { scan($0); next }
			/^\[/ { section = $1; next }
			/^[ \t]*(#|$)/ { next }
			section == "[project]" && /^requires-python[ \t]*=/ {
				sub(/^[^=]*=[ \t]*/, "")
				gsub(/["\047]|[ \t]*#.*/, "")
				print "python", $0
			}
			section == "[project]" && /^dependencies[ \t]*=/ { kind = "run" }
			section == "[project.optional-dependencies]" {
				kind = "extra"
				group = $0
				sub(/[ \t]*=.*/, "", group)
				gsub(/["\047]/, "", group)
			}
			section == "[build-system]" {
				if (/^requires[ \t]*=/)
					kind = "build"
				else
					print
			}
			section ~ /^\[tool\.poetry\.(dependencies|extras)\]/
			kind != "" {
				sub(/^[^=]*=[ \t]*\[/, "")
				scan($0)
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

# The N of a Python requirement that only says >=3.N.
minimumPython() {
	echo "$1" | awk -F , '{
		for (i = 1; i <= NF; i++) {
			gsub(/[ \t]/, "", $i)
			if ($i ~ /^>=3\.[0-9]+(\.0)?$/) {
				split($i, part, ".")
				minimum = part[2]
			} else if ($i !~ /^<4(\.0)*$/)
				exit
		}
		print minimum
	}'
}

raisePython() {
	if [ -n "$1" ]; then before=$(minimumPython "$1"); else before=0; fi
	after=$(minimumPython "$2")
	if [ -z "${before}" ] || [ -z "${after}" ] || [ "${after}" -lt "${before}" ]; then
		hold "the Python requirement changed from \"$1\" to \"$2\""
		return
	fi
	oldest=$(pmake -V _PYTHON_VERSIONS | tr ' ' '\n' | sed -n 's/^3\.\([0-9]*\)$/\1/p' |
		sort -n | head -n 1)
	[ "${after}" -gt "${oldest}" ] || return 0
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
	awk -v dir="${tmp}" '
	function named(text) {
		match(text, /^[A-Za-z0-9][A-Za-z0-9._-]*/)
		text = tolower(substr(text, 1, RLENGTH))
		gsub(/[-_.]+/, "-", text)
		return text
	}
	# What an extra is for: "test", "tool" (linters, docs, dev), or "" (a feature).
	function purpose(line) {
		if (!match(line, /extra *== *["\047][^"\047]+/))
			return ""
		line = tolower(substr(line, RSTART, RLENGTH))
		sub(/^extra *== *["\047]/, "", line)
		gsub(/[-_.]+/, "-", line)
		if (line ~ /^(test|tests|testing)$/)
			return "test"
		if (line ~ /^(check|checks|lint|linting|style|format|formatting|quality|typing|types|mypy|docs?|documentation|dev|develop|development)$/)
			return "tool"
		return ""
	}
	FILENAME ~ /\/old$/ {
		if ($1 == "extra" && purpose($0) == "test")
			tested[named($2)] = 1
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
		sed 's/^/      /' "${tmp}/unhandled" >> "${tmp}/holds"
	fi
}

# Put the variables above the first conditional or target in the order that
# portclippy prints.  Leaves the file alone if that could change its meaning.
reorder() {
	portclippy "${portdir}/Makefile" > "${tmp}/clippy" || :
	grep -q '^+' "${tmp}/clippy" || return 0
	awk '
	FILENAME ~ /\/clippy$/ {
		if (/^# (Out of order targets|WARNING:|Unknown)/)
			ended = 1
		else if (/^#/)
			block++
		else if (!ended && /^[+A-Za-z]/) {
			sub(/^\+/, "")
			order[++wanted] = $1
			blockOf[$1] = block
		}
		next
	}
	tail != "" { tail = tail $0 "\n"; next }
	continued {
		text[name] = text[name] $0 "\n"
		continued = /\\$/
		next
	}
	/^[ \t]*$/ {
		if (comment != "")
			{ failed = 1; exit }
		gap = 1
		next
	}
	/^#/ { comment = comment $0 "\n"; next }
	/^[A-Za-z][A-Za-z0-9_]*[ \t]*=/ {
		previous = name
		name = $0
		sub(/[ \t]*=.*/, "", name)
		if ((name in text) || !(name in blockOf))
			{ failed = 1; exit }
		text[name] = comment $0 "\n"
		gapBefore[name] = gap
		before[name] = previous
		comment = ""
		gap = 0
		continued = /\\$/
		next
	}
	/^[A-Za-z_][A-Za-z0-9_]*[ \t]*[+:?!]=/ { failed = 1; exit }
	{ tail = (gap ? "\n" : "") comment $0 "\n" }
	END {
		if (failed)
			exit 1
		last = ""
		for (i = 1; i <= wanted; i++) {
			name = order[i]
			if (!(name in text))
				continue
			if (last != "" && (before[name] == last ? gapBefore[name] : blockOf[name] != blockOf[last]))
				print ""
			printf "%s", text[name]
			last = name
		}
		printf "%s", tail
	}' "${tmp}/clippy" "${portdir}/Makefile" > "${tmp}/Makefile" || return 0
	[ "$(sort "${tmp}/Makefile" | grep .)" = "$(sort "${portdir}/Makefile" | grep .)" ] ||
		die "reordering the Makefile would have lost lines"
	cp "${tmp}/Makefile" "${portdir}/Makefile"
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
	[ "${discard}" = yes ] ||
		die "${worktree} has unfinished edits; commit them, or discard them with -f"
	echo "Discarding the edits above."
	git -C "${worktree}" reset -q --hard
	git -C "${worktree}" clean -fdq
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
		applyRequirements
	fi
fi

portfmt -i "${portdir}/Makefile"
reorder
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
