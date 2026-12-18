# Shared by portupdate.sh and portcreate.sh, which source it.  Each script sets
# port, portdir, paths, outdir, tmp, dryRun, runTest, runShell and discard, and
# defines undo to throw its edits away after a dry run.

jail=152Ramd64
ptname=HEAD
overlays="overlay ports"
treesdir=/usr/local/poudriere/ports
worktree=/usr/local/poudriere/portupdate
testtree=portupdate

repo=${treesdir}/${ptname}
edited=no
registered=no

# An awk function: what an extra is for, "test", "tool" (linters, docs, dev),
# or "" (a feature).
extraPurpose='
function extraPurpose(group) {
	group = tolower(group)
	gsub(/[-_.]+/, "-", group)
	if (group ~ /^(test|tests|testing)$/)
		return "test"
	if (group ~ /^(check|checks|lint|linting|style|format|formatting|quality|typing|types|mypy|docs?|documentation|dev|develop|development)$/)
		return "tool"
	return ""
}'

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
		undo
	fi
	rm -rf "${tmp}"
}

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

requireTools() {
	[ "${runTest}" = no ] && [ "${runShell}" = no ] || set -- "$@" poudriere
	for tool in "$@"; do
		command -v "${tool}" >/dev/null || die "${tool} is not installed"
	done
}

# A separate checkout, so a running poudriere never sees the edits.
prepareWorktree() {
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
}

# Format and lint the port, show the changes, optionally test it, then commit
# and write the patch, or say why not.
conclude() {
	message=$1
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
	git -C "${worktree}" --no-pager diff -- ${paths}

	if [ "${dryRun}" = yes ]; then
		if [ -s "${tmp}/holds" ]; then
			echo "Would not commit, because:"
			cat "${tmp}/holds"
		fi
		echo "Dry run: nothing was kept."
		exit 0
	fi

	# poudriere takes one ports tree, so the port goes in as an overlay that
	# holds only it and comes before the usual ones.
	if { [ "${runTest}" = yes ] || [ "${runShell}" = yes ]; } && [ ! -s "${tmp}/holds" ]; then
		if poudriere ports -lnq | grep -qx "${testtree}"; then
			die "poudriere already has a ports tree named ${testtree}"
		fi
		mkdir -p "${tmp}/tree/${port%/*}"
		cp -R "${portdir}" "${tmp}/tree/${port}"
		poudriere ports -c -p "${testtree}" -m null -M "${tmp}/tree"
		registered=yes
		if [ "${runTest}" = yes ]; then
			poudriere testport -j "${jail}" -p "${ptname}" -O "${testtree}" $(printf ' -O %s' ${overlays}) "${port}" ||
				hold "poudriere testport failed, see above"
		fi
		if [ "${runShell}" = yes ]; then
			"$(dirname "$(realpath "$0")")/porttest.sh" -p "${ptname}" -O "${testtree}" -o "${port}" ||
				hold "the port failed to build in porttest.sh, see above"
		fi
	fi

	if [ -s "${tmp}/holds" ]; then
		echo
		echo "Not committed, because:"
		cat "${tmp}/holds"
		echo "Finish it in ${portdir}, then:"
		echo "  cd ${worktree}"
		echo "  git commit -m \"${message}\" -- ${paths}"
		echo "  git format-patch -k -o ${outdir} origin/HEAD"
		exit 1
	fi

	git -C "${worktree}" commit -q -m "${message}" -- ${paths}
	git -C "${worktree}" format-patch -k -o "${outdir}" origin/HEAD
	if [ "${runTest}" = no ] && [ "${runShell}" = no ]; then
		echo "Not build-tested."
	fi
}
