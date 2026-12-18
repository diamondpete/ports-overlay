#!/bin/sh
# Create a Python port from a PyPI project's latest release, commit it and
# write a patch.  Anything that needs a person is left uncommitted.
set -eu

. "$(dirname "$(realpath "$0")")/portlib.sh"

maintainer=ports@FreeBSD.org

usage() {
	cat <<EOF
usage: ${0##*/} [-fhint] [-m maintainer] [-p project] [-v version] category/py-name

Create a Python port from a PyPI project's latest release in ${worktree},
commit it and write a patch into the current directory.

  -f             discard unfinished edits in ${worktree} first
  -h, --help     show this help
  -i             open a porttest.sh shell to run make test, and commit unless
                 the port failed to build
  -m maintainer  set MAINTAINER instead of ${maintainer}
  -n             show the result, then undo it
  -p project     look up this PyPI project instead of the origin minus py-
  -t             run poudriere testport, and commit only if it passes
  -v version     use this version instead of the latest one
EOF
}

case " $* " in *" --help "*) usage; exit 0 ;; esac

discard=no
dryRun=no
runTest=no
runShell=no
new=
project=
while getopts fhim:np:tv: opt; do
	case ${opt} in
	f)	discard=yes ;;
	h)	usage; exit 0 ;;
	i)	runShell=yes ;;
	m)	maintainer=${OPTARG} ;;
	n)	dryRun=yes ;;
	p)	project=${OPTARG} ;;
	t)	runTest=yes ;;
	v)	new=${OPTARG} ;;
	*)	usage >&2; exit 1 ;;
	esac
done
shift $((OPTIND - 1))
[ $# -eq 1 ] || { usage >&2; exit 1; }

port=${1%/}
category=${port%%/*}
portname=${port#*/py-}
[ "${category}/py-${portname}" = "${port}" ] || die "${port} is not a category/py-name origin"
[ -n "${project}" ] || project=${portname}

outdir=$(pwd)
portdir=${worktree}/${port}
categoryMakefile=${category}/Makefile
paths="${port} ${categoryMakefile}"
tmp=$(mktemp -d /tmp/portcreate.XXXXXX)

undo() {
	git -C "${worktree}" reset -q -- ${paths} 2>/dev/null || :
	git -C "${worktree}" checkout -q -- "${categoryMakefile}"
	rm -rf "${portdir}"
}

trap cleanup EXIT
trap 'exit 1' HUP INT PIPE TERM

# The ports framework's name for one license, or nothing.
licenseName() {
	if echo " ${licenses} " | grep -qF " $1 "; then
		echo "$1"
		return
	fi
	case $(echo "$1" | tr 'A-Z' 'a-z') in
	mit|"mit license"|"the mit license")
		echo MIT ;;
	apache-2.0|"apache 2"|"apache 2.0"|"apache license 2.0"|"apache license, version 2.0"|"apache license version 2.0"|"apache software license 2.0")
		echo APACHE20 ;;
	bsd-3|bsd-3-clause|"bsd 3-clause"|"bsd 3-clause license"|"3-clause bsd"|"3-clause bsd license"|"new bsd"|"new bsd license")
		echo BSD3CLAUSE ;;
	bsd-2|bsd-2-clause|"bsd 2-clause"|"bsd 2-clause license"|"2-clause bsd"|"simplified bsd")
		echo BSD2CLAUSE ;;
	isc|"isc license"|"isc license (iscl)")
		echo ISCL ;;
	"gnu general public license v2 (gplv2)")
		echo GPLv2 ;;
	"gnu general public license v2 or later (gplv2+)")
		echo GPLv2+ ;;
	"gnu general public license v3 (gplv3)")
		echo GPLv3 ;;
	"gnu general public license v3 or later (gplv3+)")
		echo GPLv3+ ;;
	"gnu lesser general public license v3 (lgplv3)")
		echo LGPL3 ;;
	"gnu lesser general public license v3 or later (lgplv3+)")
		echo LGPL3+ ;;
	"gnu affero general public license v3")
		echo AGPLv3 ;;
	"gnu affero general public license v3 or later (agplv3+)")
		echo AGPLv3+ ;;
	"mozilla public license 2.0 (mpl 2.0)")
		echo MPL20 ;;
	"python software foundation license")
		echo PSFL ;;
	"the unlicense (unlicense)")
		echo UNLICENSE ;;
	"zlib/libpng license")
		echo ZLIB ;;
	esac
}

# Sets license, licenseComb and licenseFile from the PyPI metadata.
chooseLicense() {
	expression=$(jq -r '.info.license_expression // empty' "${tmp}/json")
	[ -n "${expression}" ] ||
		expression=$(jq -r '.info.license // empty | select(length <= 60 and (test("\n") | not))' "${tmp}/json")
	if [ -z "${expression}" ]; then
		jq -r '.info.classifiers[]? | select(startswith("License :: ")) | sub(".* :: "; "")' \
			"${tmp}/json" > "${tmp}/classifiers"
		[ "$(grep -c . "${tmp}/classifiers")" -ne 1 ] || expression=$(cat "${tmp}/classifiers")
	fi
	license=
	licenseComb=
	licenseFile=
	case ${expression} in
	"")
		hold "PyPI does not say which license applies"
		return ;;
	*"("*|*" WITH "*|*" AND "*" OR "*|*" OR "*" AND "*)
		hold "the license \"${expression}\" needs a person"
		return ;;
	*" OR "*)
		licenseComb=dual ;;
	*" AND "*)
		licenseComb=multi ;;
	esac
	echo "${expression}" | awk '{ gsub(/ (AND|OR) /, "\n"); print }' > "${tmp}/licenses"
	while read -r part; do
		name=$(licenseName "${part}")
		if [ -z "${name}" ]; then
			hold "the license \"${expression}\" needs a person"
			license=
			return
		fi
		license="${license:+${license} }${name}"
	done < "${tmp}/licenses"
	file=$(grep -E '^[^/]+/(LICEN[CS]E|COPYING)(\.(txt|md|rst))?$' "${tmp}/list" | head -n 1)
	if [ -n "${file}" ] && [ -n "${licenseComb}" ]; then
		hold "the port has several licenses, so set LICENSE_FILE_<license> for each"
	elif [ -n "${file}" ]; then
		licenseFile=${file#*/}
	fi
}

# The origin of the port that installs a Python distribution.  Fails with 1
# when no port does and 2 when several might, leaving them in ${tmp}/origins.
findOrigin() {
	for dir in "${worktree}"/*/"py-$1"; do
		if [ -f "${dir}/Makefile" ]; then
			echo "${dir#"${worktree}/"}"
			return 0
		fi
	done
	pattern=$(echo "$1" | sed 's/-/[-_.]/g')
	find "${worktree}" -mindepth 3 -maxdepth 3 -path '*/py-*/Makefile' \
		-exec grep -liE "^PORTNAME=[[:space:]]+${pattern}\$" {} + |
		sed -e "s|^${worktree}/||" -e 's|/Makefile$||' > "${tmp}/origins"
	case $(grep -c . "${tmp}/origins") in
	1)	cat "${tmp}/origins" ;;
	0)	return 1 ;;
	*)	return 2 ;;
	esac
}

# Like findOrigin, but holds when there is no single port.
originOf() {
	status=0
	findOrigin "$1" || status=$?
	case ${status} in
	1)	hold "$1 has no port in the tree" ;;
	2)	hold "$1 could be any of $(tr '\n' ' ' < "${tmp}/origins")" ;;
	esac
	return "${status}"
}

# Adds the port that installs a Python distribution to a dependency variable,
# once per origin, with the port's epoch on a lower bound above 0.
addDepend() {
	variable=$1
	lower=$3
	origin=$(originOf "$2") || return 0
	if grep -qsF ":${origin}@" "${tmp}/vars/${variable}"; then
		return 0
	fi
	set -- $(make -C "${worktree}/${origin}" PORTSDIR="${worktree}" -V PKGBASE -V PORTEPOCH)
	package=$(echo "$1" | sed -E 's/^py3[0-9]+t?-//')
	if [ -z "${lower}" ]; then
		lower=">=0"
	elif [ "$2" != 0 ]; then
		lower="${lower},$2"
	fi
	echo "\${PYTHON_PKGNAMEPREFIX}${package}${lower}:${origin}@\${PY_FLAVOR}" >> "${tmp}/vars/${variable}"
}

# One record per requirement: kind|group|name|lower bound|verdict|marker,
# where kind is build, run, test, docs or extra, and verdict keep, skip or hold.
parseRequirements() {
	awk -v oldest="$1" -v self="$2" "${extraPurpose}"'
	function verdict(m,	op, rest, part) {
		gsub(/\047/, "\"", m)
		gsub(/^[ \t(]+|[ \t)]+$/, "", m)
		if (m == "")
			return "keep"
		if (m ~ /^(sys_platform|platform_system|os_name) *== *"(win32|cygwin|Windows|nt|darwin|Darwin|emscripten|ios|android)"$/)
			return "skip"
		if (m ~ /^(sys_platform|platform_system|os_name) *!= *"(win32|cygwin|Windows|nt|darwin|Darwin|emscripten|linux|Linux)"$/)
			return "keep"
		if (m ~ /^(platform_python_implementation|implementation_name) *== *"(PyPy|pypy|Jython|IronPython)"$/)
			return "skip"
		if (m ~ /^(platform_python_implementation|implementation_name) *!= *"(PyPy|pypy)"$/)
			return "keep"
		if (m !~ /^python_(full_)?version *(<=|>=|<|>) *"3\.[0-9]+(\.0)?"$/)
			return "hold"
		match(m, /(<=|>=|<|>)/)
		op = substr(m, RSTART, RLENGTH)
		rest = substr(m, RSTART + RLENGTH)
		gsub(/[^0-9.]/, "", rest)
		split(rest, part, ".")
		if (op == "<" && part[2] + 0 <= oldest || op == "<=" && part[2] + 0 < oldest)
			return "skip"
		if (op == ">=" && part[2] + 0 <= oldest || op == ">" && part[2] + 0 < oldest)
			return "keep"
		return "hold"
	}
	$1 == "run" || $1 == "extra" || $1 == "build" {
		kind = $1
		line = substr($0, length($1) + 2)
		marker = ""
		if (i = index(line, ";")) {
			marker = substr(line, i + 1)
			line = substr(line, 1, i - 1)
		}
		gsub(/[ \t]/, "", line)
		match(line, /^[A-Za-z0-9][A-Za-z0-9._-]*/)
		name = tolower(substr(line, 1, RLENGTH))
		gsub(/[-_.]+/, "-", name)
		spec = substr(line, RLENGTH + 1)
		sub(/^\[[^]]*\]/, "", spec)
		gsub(/[()]/, "", spec)
		lower = ""
		count = split(spec, part, ",")
		for (j = 1; j <= count; j++) {
			if (part[j] ~ /^(>=|~=|==)[0-9]/)
				lower = ">=" substr(part[j], 3)
			else if (part[j] ~ /^>[0-9]/)
				lower = part[j]
		}
		sub(/\.\*$/, "", lower)
		group = ""
		if (match(marker, /extra *== *["\047][^"\047]+["\047]/)) {
			group = substr(marker, RSTART, RLENGTH)
			marker = substr(marker, 1, RSTART - 1) substr(marker, RSTART + RLENGTH)
			sub(/^extra *== *["\047]/, "", group)
			sub(/["\047]$/, "", group)
			group = tolower(group)
			gsub(/[-_.]+/, "-", group)
			gsub(/^[ \t]*and[ \t]+|[ \t]+and[ \t]*$/, "", marker)
		}
		if (kind == "extra") {
			if (group == "")
				kind = "run"
			else if (extraPurpose(group) == "test")
				kind = "test"
			else if (group ~ /^(doc|docs|documentation)$/)
				kind = "docs"
		}
		key = kind "|" group "|" name
		if (name == "" || key in seen)
			next
		seen[key] = 1
		gsub(/^[ \t]+|[ \t]+$/, "", marker)
		state = verdict(marker)
		if (name == self || kind == "extra" && (group == "all" || extraPurpose(group) == "tool"))
			state = "skip"
		print kind "|" group "|" name "|" lower "|" state "|" marker
	}' "${tmp}/requirements"
}

# Writes the dependency lines of one variable as a Makefile assignment.
assignment() {
	[ -s "${tmp}/vars/$1" ] || return 0
	sort -u "${tmp}/vars/$1" | awk -v name="$1" '
	NR == 1 { line = name "=\t" $0; next }
	{ line = line " \\\n\t\t" $0 }
	END { print line }'
}

writeMakefile() {
	{
		printf 'PORTNAME=\t%s\n' "${portname}"
		printf 'DISTVERSION=\t%s\n' "${new}"
		printf 'CATEGORIES=\t%s python\n' "${category}"
		printf 'MASTER_SITES=\tPYPI\n'
		printf 'PKGNAMEPREFIX=\t${PYTHON_PKGNAMEPREFIX}\n'
		[ -z "${distname}" ] || printf 'DISTNAME=\t%s\n' "${distname}"
		printf '\nMAINTAINER=\t%s\n' "${maintainer}"
		printf 'COMMENT=\t%s\n' "$(echo "${comment}" | sed -e 's/\$/$$/g' -e 's/#/\\#/g')"
		printf 'WWW=\t\t%s\n' "${www}"
		if [ -n "${license}" ]; then
			printf '\nLICENSE=\t%s\n' "${license}"
			[ -z "${licenseComb}" ] || printf 'LICENSE_COMB=\t%s\n' "${licenseComb}"
			[ -z "${licenseFile}" ] || printf 'LICENSE_FILE=\t${WRKSRC}/%s\n' "${licenseFile}"
		fi
		if [ -s "${tmp}/vars/BUILD_DEPENDS" ] || [ -s "${tmp}/vars/RUN_DEPENDS" ] ||
			[ -s "${tmp}/vars/TEST_DEPENDS" ]; then
			echo
			assignment BUILD_DEPENDS
			assignment RUN_DEPENDS
			assignment TEST_DEPENDS
		fi
		printf '\nUSES=\t\t%s\n' "${uses}"
		printf 'USE_PYTHON=\t%s\n' "${usePython}"
		[ "${compiled}" = yes ] || printf '\nNO_ARCH=\tyes\n'
		[ -z "${docsTool}" ] || printf '\nPORTDOCS=\t*\n'
		optionNames=$({ [ -z "${docsTool}" ] || echo DOCS; cut -d '|' -f 1 "${tmp}/options"; } |
			tr '\n' ' ' | sed 's/ $//')
		if [ -n "${optionNames}" ]; then
			printf '\nOPTIONS_DEFINE=\t%s\n' "${optionNames}"
			while IFS='|' read -r option group; do
				printf '%s_DESC=\t%s support\n' "${option}" \
					"$(echo "${group}" | awk '{ print toupper(substr($0, 1, 1)) substr($0, 2) }')"
			done < "${tmp}/options"
			echo
			[ -z "${docsTool}" ] || assignment DOCS_BUILD_DEPENDS
			while IFS='|' read -r option group; do
				assignment "${option}_RUN_DEPENDS"
			done < "${tmp}/options"
		fi
		if [ -n "${docsTool}" ]; then
			printf '\npost-build-DOCS-on:\n'
			printf '\t@cd ${WRKSRC} && ${SETENVI} ${WRK_ENV}%s \\\n' "${docsPath:+ PYTHONPATH=${docsPath}}"
			if [ "${docsTool}" = sphinx ]; then
				printf '\t\tsphinx-build-${PYTHON_VER} -b html -d ${WRKDIR}/doctrees \\\n'
				printf '\t\t%s ${WRKDIR}/html\n' "${docsDir}"
			else
				printf '\t\t${PYTHON_CMD} -m mkdocs build -f %s -d ${WRKDIR}/html\n' "${docsConfig#*/}"
			fi
			printf '\npost-install-DOCS-on:\n'
			printf '\t@${MKDIR} ${STAGEDIR}${DOCSDIR}\n'
			printf '\t(cd ${WRKDIR}/html && ${COPYTREE_SHARE} . ${STAGEDIR}${DOCSDIR} \\\n'
			printf '\t\t"! -name .buildinfo -and ! -name objects.inv")\n'
		fi
		printf '\n.include <bsd.port.mk>\n'
	} > "${portdir}/Makefile"
}

# Adds the port to its category's SUBDIR list, in sorted order.
addToCategory() {
	name=py-${portname}
	following=$(sed -n 's/^    SUBDIR += //p' "${worktree}/${categoryMakefile}" |
		{ cat; echo "${name}"; } | LC_ALL=C sort | grep -A 1 -xF "${name}" | sed -n 2p)
	awk -v name="${name}" -v following="${following}" '
	$0 == "    SUBDIR += " following && !done { print "    SUBDIR += " name; done = 1 }
	/^    SUBDIR \+= / { last = NR }
	following == "" && !done && last && last != NR { print "    SUBDIR += " name; done = 1 }
	{ print }' "${worktree}/${categoryMakefile}" > "${tmp}/category"
	cp "${tmp}/category" "${worktree}/${categoryMakefile}"
	grep -qxF "    SUBDIR += ${name}" "${worktree}/${categoryMakefile}" ||
		die "could not add ${name} to ${categoryMakefile}"
}

# The top-level modules that the listed source files import.
importsOf() {
	sed "s|^|${tmp}/src/|" | tr '\n' '\0' | xargs -0 awk '
		/^[ \t]*import[ \t]/ {
			line = $0
			sub(/^[ \t]*import[ \t]+/, "", line)
			sub(/#.*/, "", line)
			count = split(line, part, ",")
			for (i = 1; i <= count; i++) {
				module = part[i]
				gsub(/^[ \t(]+/, "", module)
				sub(/[ \t.].*/, "", module)
				if (module ~ /^[A-Za-z_]/)
					print module
			}
		}
		/^[ \t]*from[ \t]+[A-Za-z_]/ {
			module = $2
			sub(/\..*/, "", module)
			print module
		}'
}

# Leaves out the modules that the standard library, the project itself or a
# requirement provides.
unaccounted() {
	sort -u | grep -vxF __future__ | grep -vxF -f "${tmp}/stdlib" |
		grep -vxF -f "${tmp}/own" | grep -vxiF -f "${tmp}/declared" || :
}

# Holds for imports in the source that no requirement accounts for.
checkImports() {
	grep '\.py$' "${tmp}/list" |
		grep -vE '(^|/)(tests?|testing|docs?|examples?|benchmarks?)/|(^|/)(test_[^/]*|[^/]*_test|conftest|setup|noxfile|tasks)\.py$' |
		importsOf | unaccounted > "${tmp}/undeclared"
	if [ -s "${tmp}/undeclared" ]; then
		hold "these imports match no requirement, so check whether each is eager, guarded" \
			"or test-only: $(tr '\n' ' ' < "${tmp}/undeclared")"
	fi
}

# Picks the test runner from the test files, and holds for test imports that
# no requirement accounts for.
checkTests() {
	grep -E '^[^/]+/(.*/)?(tests?|testing)/.*\.py$|^[^/]+/(.*/)?conftest\.py$' "${tmp}/list" > "${tmp}/tests" || :
	[ -s "${tmp}/tests" ] || return 0
	sed "s|^|${tmp}/src/|" "${tmp}/tests" > "${tmp}/testpaths"
	if tr '\n' '\0' < "${tmp}/testpaths" |
		xargs -0 grep -qsE '^[[:space:]]*(import|from)[[:space:]]+pytest([[:space:].]|$)'; then
		uses="${uses} pytest"
	elif tr '\n' '\0' < "${tmp}/testpaths" |
		xargs -0 grep -qsE '^[[:space:]]*(import|from)[[:space:]]+unittest([[:space:].]|$)'; then
		usePython="${usePython} unittest"
	fi
	[ -n "${python}" ] || return 0
	sed -nE 's#.*/([A-Za-z_][A-Za-z0-9_]*)\.py$#\1#p' "${tmp}/tests" >> "${tmp}/own"
	importsOf < "${tmp}/tests" | grep -vxE '_?pytest' | unaccounted > "${tmp}/testimports"
	if [ -s "${tmp}/testimports" ]; then
		hold "the tests import modules that TEST_DEPENDS lacks: $(tr '\n' ' ' < "${tmp}/testimports")"
	fi
}

# What a Sphinx conf.py loads: "extension <module>" and "theme <name>" lines.
confParser='
import ast, sys
tree = ast.parse(open(sys.argv[1], encoding="utf-8").read())
found = []
theme = None
for node in ast.walk(tree):
    if isinstance(node, (ast.Assign, ast.AugAssign)):
        targets = node.targets if isinstance(node, ast.Assign) else [node.target]
        names = [t.id for t in targets if isinstance(t, ast.Name)]
        try:
            value = ast.literal_eval(node.value)
        except Exception:
            continue
        if "extensions" in names and isinstance(value, (list, tuple)):
            found += [v for v in value if isinstance(v, str)]
        if "html_theme" in names and isinstance(value, str):
            theme = value
    elif (isinstance(node, ast.Call) and isinstance(node.func, ast.Attribute)
          and node.func.attr in ("append", "extend")
          and isinstance(node.func.value, ast.Name) and node.func.value.id == "extensions"):
        for arg in node.args:
            try:
                value = ast.literal_eval(arg)
            except Exception:
                continue
            found += [value] if isinstance(value, str) else [v for v in value if isinstance(v, str)]
for name in dict.fromkeys(found):
    print("extension", name)
if theme:
    print("theme", theme)
'

# What an mkdocs.yml loads: "theme", "plugin" and "extension" lines.
mkdocsParser='
function value(text) {
	sub(/^[^:]*:[ \t]*/, "", text)
	sub(/^-[ \t]*/, "", text)
	sub(/:.*/, "", text)
	gsub(/["\047]/, "", text)
	return text
}
/^[^ \t#-]/ {
	section = $0
	sub(/:.*/, "", section)
	inTheme = 0
	indent = 0
	if (section == "theme") {
		if (value($0) != "")
			print "theme", value($0)
		else
			inTheme = 1
	}
	next
}
inTheme && /^[ \t]+name:/ { print "theme", value($0); inTheme = 0; next }
(section == "plugins" || section == "markdown_extensions") && /^[ \t]*- / {
	match($0, /-/)
	if (!indent)
		indent = RSTART
	if (RSTART != indent)
		next
	line = $0
	sub(/^[ \t]*-[ \t]*/, "", line)
	sub(/:.*/, "", line)
	gsub(/["\047]/, "", line)
	print (section == "plugins" ? "plugin" : "extension"), line
}'

# Adds the first port found among the candidate distributions to
# DOCS_BUILD_DEPENDS, and holds with the message if there is none.
addDocsCandidate() {
	message=$1
	shift
	for candidate in "$@"; do
		if findOrigin "${candidate}" >/dev/null; then
			addDepend DOCS_BUILD_DEPENDS "${candidate}" ""
			return 0
		fi
	done
	hold "${message}"
}

# Adds MkDocs and what mkdocs.yml loads to DOCS_BUILD_DEPENDS.
checkMkdocs() {
	addDepend DOCS_BUILD_DEPENDS mkdocs ""
	awk "${mkdocsParser}" "${tmp}/src/${docsConfig}" > "${tmp}/conf"
	theme=mkdocs
	while read -r what value; do
		[ "${what}" = theme ] && theme=${value}
	done < "${tmp}/conf"
	while read -r what value; do
		case ${what} in
		theme)
			case ${value} in
			mkdocs|readthedocs) ;;
			*) addDocsCandidate "mkdocs.yml uses the theme \"${value}\", which has no port" \
				"mkdocs-${value}" "mkdocs-${value}-theme" ;;
			esac
			;;
		plugin)
			case ${value} in
			search)
				;;
			blog|group|info|meta|offline|optimize|privacy|projects|social|tags|typeset)
				[ "${theme}" = material ] ||
					hold "mkdocs.yml uses the plugin \"${value}\" without the material theme"
				;;
			mkdocstrings)
				addDepend DOCS_BUILD_DEPENDS mkdocstrings ""
				docsPath=${srcPath}
				hold "mkdocs.yml uses mkdocstrings, so add its handler (such as mkdocstrings-python)" \
					"and what the package imports to DOCS_BUILD_DEPENDS"
				;;
			*)
				addDocsCandidate "mkdocs.yml uses the plugin \"${value}\", which has no port" \
					"mkdocs-${value}-plugin" "mkdocs-${value}" "${value}"
				;;
			esac
			;;
		extension)
			case ${value} in
			pymdownx.*)
				addDepend DOCS_BUILD_DEPENDS pymdown-extensions "" ;;
			material.*)
				[ "${theme}" = material ] ||
					hold "mkdocs.yml uses the extension \"${value}\" without the material theme"
				;;
			abbr|admonition|attr_list|codehilite|def_list|extra|fenced_code|footnotes|legacy_attrs|legacy_em|md_in_html|meta|nl2br|sane_lists|smarty|tables|toc|wikilinks)
				;;
			*)
				hold "mkdocs.yml uses the extension \"${value}\", so add its port to DOCS_BUILD_DEPENDS" ;;
			esac
			;;
		esac
	done < "${tmp}/conf"
}

# Adds Sphinx and what conf.py loads to DOCS_BUILD_DEPENDS.
checkSphinx() {
	addDepend DOCS_BUILD_DEPENDS sphinx ""
	if [ -z "${python}" ] ||
		! "${python}" -I -c "${confParser}" "${tmp}/src/${docsConfig}" > "${tmp}/conf"; then
		hold "${docsConfig#*/} could not be read, so add its extensions and theme to DOCS_BUILD_DEPENDS"
		return 0
	fi
	autodoc=no
	while read -r what value; do
		case ${what} in
		extension)
			case ${value} in
			sphinx.ext.autodoc*|sphinx.ext.autosummary)
				autodoc=yes
				continue ;;
			sphinx.ext.*)
				continue ;;
			sphinxcontrib.*|sphinxext.*)
				name=$(echo "${value}" | tr 'A-Z._' 'a-z--') ;;
			*)
				name=$(echo "${value%%.*}" | tr 'A-Z_' 'a-z-') ;;
			esac
			addDepend DOCS_BUILD_DEPENDS "${name}" ""
			;;
		theme)
			case ${value} in
			alabaster|agogo|basic|bizstyle|classic|default|epub|haiku|nature|pyramid|scrolls|sphinxdoc|traditional)
				;;
			*theme*|furo)
				addDepend DOCS_BUILD_DEPENDS "$(echo "${value}" | tr 'A-Z_' 'a-z-')" "" ;;
			*)
				hold "conf.py uses the theme \"${value}\", so check that DOCS_BUILD_DEPENDS provides it" ;;
			esac
			;;
		esac
	done < "${tmp}/conf"
	if [ "${autodoc}" = yes ]; then
		docsPath=${srcPath}
		hold "conf.py uses autodoc, so check that DOCS_BUILD_DEPENDS has what the package imports"
	fi
}

requireTools fetch git jq pkg portclippy portfmt portlint
prepareWorktree
[ -f "${worktree}/${categoryMakefile}" ] || die "no such category: ${category}"
[ ! -e "${portdir}" ] || die "${port} is already in the tree"

from="PyPI project ${project}"
fetch -qo "${tmp}/json" "https://pypi.org/pypi/${project}/json" || die "cannot read ${from}"
if [ -z "${new}" ]; then
	jq -r '.releases | to_entries[]
		| select(any(.value[]; .packagetype == "sdist" and (.yanked | not))) | .key' \
		"${tmp}/json" | grep -E '^[0-9]+(\.[0-9]+)*(\.post[0-9]+)?$' > "${tmp}/stable" ||
		die "${from} has no stable version"
	new=$(sort -V "${tmp}/stable" | tail -n 1)
fi
sdist=$(jq -r --arg v "${new}" '.releases[$v] // [] | .[] | select(.packagetype == "sdist") | .filename' \
	"${tmp}/json" | head -n 1)
[ -n "${sdist}" ] || die "${from} has no source download for ${new}"
echo "${port}: new port at ${new} (${from})"

uses=python
case ${sdist} in
*.tar.gz)	base=${sdist%.tar.gz} ;;
*.zip)		base=${sdist%.zip}; uses="${uses} zip" ;;
*)		die "${sdist} is neither a .tar.gz nor a .zip" ;;
esac
[ "${base%-"${new}"}" != "${base}" ] || die "${sdist} does not end in its version, ${new}"
base=${base%-"${new}"}
if [ "${base}" = "${portname}" ]; then
	distname=
elif [ "${base}" = "$(echo "${portname}" | tr '-' '_')" ]; then
	distname='${PORTNAME:S/-/_/g}-${DISTVERSION}'
else
	distname="${base}-\${DISTVERSION}"
fi

summary=$(jq -r '.info.summary // empty' "${tmp}/json" | head -n 1 |
	sed -E -e 's/^[[:space:]]+//' -e 's/[[:space:].]+$//')
comment=$(echo "${summary}" | sed -E 's/^(A|An|The) //' |
	awk '{ print toupper(substr($0, 1, 1)) substr($0, 2) }')
if [ -z "${comment}" ]; then
	comment="Python package ${project}"
	hold "PyPI has no summary, so write COMMENT and pkg-descr"
elif [ "${#comment}" -gt 70 ]; then
	hold "COMMENT is longer than 70 characters"
fi
www=$(jq -r '(.info.project_urls // {}) as $u
	| [ ($u | to_entries[] | select(.key | ascii_downcase | test("^home ?page$")) | .value),
	    ($u | to_entries[] | select(.key | ascii_downcase | test("^(source|source code|repository|code|github)$")) | .value),
	    (.info.home_page // empty),
	    "https://pypi.org/project/\(.info.name)/" ]
	| map(select(. != null and . != "")) | first' "${tmp}/json")

edited=yes
license=
licenseComb=
licenseFile=
compiled=no
usePython="autoplist pep517"
docsTool=
docsDir=
docsPath=
mkdir -p "${tmp}/vars"
: > "${tmp}/options"
mkdir "${portdir}"
writeMakefile
printf '%s.\n' "${summary:-${comment}}" | fold -s -w 72 > "${portdir}/pkg-descr"
addToCategory
quietly makesum

archiveName=$(firstArchive)
archive=${worktree}/distfiles/${archiveName}
requirements "${archiveName}" > "${tmp}/requirements"
echo "== requirements"
sed -nE 's/^(python|run|extra|build) //p' "${tmp}/requirements" | sort -u
licenses=$(pmake LICENSE=MIT -V _LICENSE_LIST)
chooseLicense

oldest=$(pmake -V _PYTHON_VERSIONS | tr ' ' '\n' | sed -n 's/^3\.\([0-9]*\)$/\1/p' |
	sort -n | head -n 1)
self=$(echo "${project}" | tr 'A-Z' 'a-z' | sed -E 's/[-_.]+/-/g')
parseRequirements "${oldest}" "${self}" > "${tmp}/records"

mkdir "${tmp}/src"
tar -xf "${archive}" -C "${tmp}/src"
python=$(pmake -V PYTHON_CMD)
if [ -x "${python}" ]; then
	"${python}" -c 'import sys; print("\n".join(sys.stdlib_module_names))' > "${tmp}/stdlib"
else
	hold "${python} is not installed, so compare the imports with the dependencies by hand"
	python=
fi
sed -nE 's#^[^/]+/(src/)?([A-Za-z_][A-Za-z0-9_]*)(/.*)?\.py$#\2#p' "${tmp}/list" |
	sort -u > "${tmp}/own"
cut -d '|' -f 3 "${tmp}/records" | tr '-' '_' | sed 'p; s/^python_//' | sort -u > "${tmp}/declared"
if grep -qE '^[^/]+/src/' "${tmp}/list"; then
	srcPath='${WRKSRC}/src'
else
	srcPath='${WRKSRC}'
fi
docsConfig=$(grep -E '^[^/]+/(docs?|docs?/source)/conf\.py$' "${tmp}/list" | head -n 1) || :
if [ -n "${docsConfig}" ]; then
	docsTool=sphinx
	docsDir=${docsConfig#*/}
	docsDir=${docsDir%/conf.py}
else
	docsConfig=$(grep -E '^[^/]+/mkdocs\.ya?ml$' "${tmp}/list" | head -n 1) || :
	[ -z "${docsConfig}" ] || docsTool=mkdocs
fi

requiresPython=$(jq -r '.info.requires_python // empty' "${tmp}/json")
if [ -n "${requiresPython}" ]; then
	minimum=$(minimumPython "${requiresPython}")
	if [ -z "${minimum}" ]; then
		hold "requires-python is \"${requiresPython}\", so set USES=python by hand"
	elif [ "${minimum}" -ge 13 ]; then
		uses=$(echo "${uses}" | sed "s/^python/python:3.${minimum}+/")
	fi
fi

if ! grep -q '^build|' "${tmp}/records"; then
	echo '${PY_SETUPTOOLS}' >> "${tmp}/vars/BUILD_DEPENDS"
	echo '${PYTHON_PKGNAMEPREFIX}wheel>=0:devel/py-wheel@${PY_FLAVOR}' >> "${tmp}/vars/BUILD_DEPENDS"
fi
if ! grep -qE '^[^/]+/PKG-INFO$' "${tmp}/list" && ! grep -qE '^[^/]+/pyproject\.toml$' "${tmp}/list"; then
	hold "the source lists its dependencies only in setup.py or setup.cfg, so check them"
fi

while IFS='|' read -r kind group name lower state marker; do
	case ${state} in
	skip)	continue ;;
	hold)	hold "${name} is required only when ${marker}"; continue ;;
	esac
	case ${kind} in
	build)	variable=BUILD_DEPENDS ;;
	run)	variable=RUN_DEPENDS ;;
	test)
		variable=TEST_DEPENDS
		if [ "${name}" = pytest ]; then
			uses="${uses} pytest"
			continue
		fi
		;;
	docs)
		[ -n "${docsTool}" ] || continue
		variable=DOCS_BUILD_DEPENDS
		;;
	extra)
		option=$(echo "${group}" | tr 'a-z.-' 'A-Z__')
		grep -q "^${option}|" "${tmp}/options" || echo "${option}|${group}" >> "${tmp}/options"
		variable=${option}_RUN_DEPENDS
		;;
	esac
	case ${name} in
	cython|setuptools-rust|maturin|scikit-build|scikit-build-core|meson-python|pybind11|cffi)
		[ "${kind}" != build ] || compiled=yes ;;
	esac
	if [ "${kind}" = build ] && [ "${name}" = setuptools ]; then
		echo '${PY_SETUPTOOLS}' >> "${tmp}/vars/BUILD_DEPENDS"
		setuptoolsOrigin=$(pmake -V PY_SETUPTOOLS | sed 's/.*://; s/@.*//')
		have=$(make -C "${worktree}/${setuptoolsOrigin}" PORTSDIR="${worktree}" -V DISTVERSION)
		want=$(echo "${lower}" | tr -d '<>=')
		if [ -n "${want}" ] && [ "$(pkg version -t "${want}" "${have}")" = ">" ]; then
			hold "setuptools${lower} is newer than the tree's ${have}, so files/patch-pyproject.toml must lower it"
		fi
		continue
	fi
	addDepend "${variable}" "${name}" "${lower}"
done < "${tmp}/records"

if grep -qE '\.(c|cc|cpp|cxx|pyx|rs|f|f90)$|/Cargo\.toml$' "${tmp}/list"; then
	compiled=yes
fi
if [ "${compiled}" = yes ]; then
	hold "the source has compiled code, so check USES, USE_PYTHON=cython or cargo," \
		"and strip the .so files"
fi
checkTests
case ${docsTool} in
sphinx)	checkSphinx ;;
mkdocs)	checkMkdocs ;;
esac
[ -z "${python}" ] || checkImports
uses=$(echo "${uses}" | tr ' ' '\n' | sort -u | tr '\n' ' ' | sed 's/ $//')

writeMakefile
git -C "${worktree}" add -N -- "${port}"
echo "pkg-descr is the PyPI summary; expand it into a short paragraph before submitting."

conclude "[NEW PORT] ${port}: ${comment}"
