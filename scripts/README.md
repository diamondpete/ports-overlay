# Scripts

## update-dotnet-port.py

Updates a dotnet port to a new upstream tag, in place:

```sh
./scripts/update-dotnet-port.py net-p2p/jackett v0.24.2419
```

It rewrites four files and then prints what it changed, so review with
`git diff` before committing:

| File | What changes |
| --- | --- |
| `Makefile` | `DISTVERSION` |
| `pkg-plist` | entries for files upstream added or removed |
| `Makefile.nuget` | the NuGet package set the new tree restores |
| `distinfo` | checksums for every `.nupkg` plus the GitHub tarball |

Checksums already recorded in `distinfo` are reused, so only genuinely new
packages get downloaded.

### Where the package set comes from

In order of preference:

1. `--packages-dir DIR` — a NuGet global-packages folder from a restore you
   already ran (`dotnet restore <project> --packages DIR`). Its `<id>/<version>/`
   layout *is* the DISTFILES list, so this is exact.
2. A real `dotnet restore`, run automatically when a .NET SDK is on `PATH`
   (override the binary with `--dotnet`, or skip with `--no-restore`).
3. Walking `api.nuget.org` directly, when no SDK is available.

Option 3 is an approximation and is labelled `UNVERIFIED` in the output. It
cannot reproduce a restore: measured against the hand-maintained list at
jackett 0.24.2288 it emitted 357 packages where the port needed 300, keeping
every version the walk visits — including ones NuGet's conflict resolution
discards — while still missing 16 a restore genuinely needs.

Two rules keep it from doing damage.

**It never writes its own output as the answer.** It walks *both* tags and
applies the difference to the list already in `Makefile.nuget`, which a real
restore produced. Errors identical at both tags cancel out. Rebuilding the list
wholesale instead bakes every one of them into the diff.

**It only ever adds.** An unused `.nupkg` in `${DISTDIR}/nuget` costs a
download and nothing else; a missing one fails the restore outright:

```
error NU1101: Unable to find package System.IO. No packages exist with this id
```

The walk cannot distinguish a package that is truly gone from one it fails to
reach — picking a dependency group per target framework does not always follow
NuGet down to the same leaves — so removals are reported with `?` and left in
place. A restore prunes exactly and needs no such caveat.

Consequently the fallback cannot bootstrap a new port, and refuses to run when
the old and new tags match. Build before trusting its output.

### Pruning

Because the fallback only ever adds, the list drifts upward: at jackett
0.24.2451 it held 309 packages, 72 of them surplus versions of an id it also
listed at another version, several ids carrying three or four.

`--prune` rebuilds the set instead of extending it, and changes the walk in two
ways.

**It walks only `DOTNET_TFM`**, the framework named in the port's `do-build`
publish line. Every project in the jackett graph multi-targets — `Jackett.Server`
is `net9.0;net471`, `Jackett.Common` and `DateTimeRoutines` are
`netstandard2.0;net9.0` — and an unconstrained restore pulls all of it: the
ASP.NET Core 2.3.x stack, the `NETStandard.Library` 1.6.1 galaxy of `System.*`
4.3.0 packages and their `runtime.*` satellites, and a 21 MB
`Microsoft.NETFramework.ReferenceAssemblies.net471` pack, none of which the
`net9.0` publish opens.

**It keeps one version per id**, which turns out to matter far less than the
scoping does: at jackett it drops three packages where the scoping drops 256.
`walk()` is right that NuGet fetches versions it goes on to eclipse, so most of
the surplus in the old list was duplication *across* frameworks rather than
within one, and the scoping alone accounts for it.

A restore that cannot find an eclipsed version resolves upward and says so:

```
warning NU1603: Microsoft.Extensions.Options 8.0.2 depends on
Microsoft.Extensions.Primitives (>= 8.0.0) but Microsoft.Extensions.Primitives
8.0.0 was not found. Microsoft.Extensions.Primitives 9.0.19 was resolved instead.
```

That is harmless on its own — 9.0.19 is the winner whether or not 8.0.0 is
present, so the published assemblies do not move — but the keep list below
silences it.

Together they took jackett from 309 packages and 122 MB of `${DISTDIR}/nuget` to
51 and 33 MB.

For that to hold, the port has to build one framework and mean it, which takes
more than constraining the restore in `do-build`. `dotnet publish -f` bounds the
build but not the restore publish runs for itself: that second restore re-reads
the projects, sees every framework again, and stops with `NU1101` on everything
the prune dropped, however tightly the first restore was scoped. So `post-patch`
cuts the other frameworks out of the projects instead, where no restore can put
them back:

```make
DOTNET_TFM=	net10.0

post-patch:
	${REINPLACE_CMD} -e "s|<TargetFrameworks>.*</TargetFrameworks>|<TargetFrameworks>${DOTNET_TFM}</TargetFrameworks>|" \
		-e "s|net9\.0|${DOTNET_TFM}|g" \
		${WRKSRC}/src/Jackett.Server/Jackett.Server.csproj \
		${WRKSRC}/src/Jackett.Common/Jackett.Common.csproj \
		${WRKSRC}/src/DateTimeRoutines/DateTimeRoutines.csproj
```

The framework-gated `ItemGroup`s upstream keeps for the frameworks that are now
gone simply stop matching. The second expression exists because
`lang/dotnet` is newer than upstream's framework: the FreeBSD SDK ships
targeting and host packs for its own version only, so jackett has to build
`net10.0`, and the references upstream gates on `net9.0` would otherwise stop
matching too. The walk does the same: a project that does not target the
port's framework has its newest `netX.Y` rewritten to it before it is read.

A real restore runs before post-patch, so when `dotnet-ports.json` sets `tfm`
the script applies the same cut to the extracted projects first, following
`ProjectReference`s all the way down, and deletes the `PackageReference`s named
in `drop_refs` — the ones post-patch deletes. Without that, jackett's restore
pulls the whole `net471` graph back in, about 240 packages.

The script reads `DOTNET_TFM` straight out of the Makefile rather than from
`dotnet-ports.json`, so the walk, the patch and the publish cannot disagree about
which framework the port builds. A port that does not set it cannot be pruned.

### The keep list

Some packages a restore wants cannot be derived, so `dotnet-ports.json` names
them and `--prune` hands them back:

```json
"keep": ["Microsoft.Extensions.Primitives:8.0.0"]
```

jackett needs that one entry: `Microsoft.Extensions.Options 8.0.2` resolves
`Primitives (>= 8.0.0)` to the 8.0.0 nupkg, reads it, and only then discards it
for 9.0.19 — so the file has to be there even though nothing ships out of it.
That is the `NU1603` above, and the list is how a build's findings get recorded
so the next prune does not undo them.

A pinned version is a version that can go stale, so each run checks whether
anything in the pruned set still resolves to it and reports the ones nothing
asks for any more:

```
  note: nothing left in the set resolves to these, so the keep list
  in dotnet-ports.json has outlived them and can probably lose them:
    ? Microsoft.Extensions.Primitives:8.0.0
```

Removals are the one thing the walk cannot get right on its own, so treat the
output as a hypothesis and build the port. To make a failure easier to place,
the report splits what it dropped:

```
  nuget removed, eclipsed by a version that stays (22):
  nuget removed, off the framework the port builds (236):
```

A restore that stops with `NU1101` names the package to put back, and `keep` is
where it goes. `--prune` needs no old tag to diff against, so it runs against the
current `DISTVERSION` as an audit, and it refuses to run with `--packages-dir`,
which is already exact.

### Per-port configuration

`dotnet-ports.json` maps a port directory to its restore project and to the
upstream source trees that feed `pkg-plist`:

```json
"net-p2p/jackett": {
    "restore_project": "src/Jackett.Server/Jackett.Server.csproj",
    "tfm": "net10.0",
    "keep": ["Microsoft.Extensions.Primitives:8.0.0"],
    "plist_maps": [
        {
            "plist": "%%DATADIR%%/Definitions/",
            "source": "src/Jackett.Common/Definitions/",
            "include": ["*.yml"]
        }
    ]
}
```

`include` and `exclude` are optional lists of shell globs matched against the
file name — jackett's `Definitions/` ships a `schema.json` that never lands in
the package, for instance. `keep` is optional and only `--prune` reads it.
`tfm` is optional: it pins every walk to the one framework the port
publishes, so a project that multi-targets does not drag in packages only
its other frameworks need.

### What it deliberately does not touch

`pkg-plist` lines that are *build output* rather than upstream sources — the
assemblies and native libraries directly under `%%DATADIR%%` — are left alone.
They come from the publish step and from the FreeBSD dotnet runtime pack, so
only a build can tell you when they change. The script warns whenever the
package set moved, since that is when those lines are most likely stale.

`Makefile.nuget` is written in plain byte order, matching the `:O` modifier
`shells/powershell/nuget.mk` applies. The first run normalises a few lines that
had drifted from that order.

## porttest

Builds a port and every dependency `make test` walks through — `FETCH`,
`EXTRACT`, `PATCH`, `BUILD`, `LIB`, `RUN` and `TEST_DEPENDS` — in a poudriere
jail, then leaves you in the jail to run `make test` by hand:

```sh
./scripts/porttest devel/py-pytest-services
```

With no argument it takes the origin of the port you are standing in. An
argument that starts with `/` or `.` is a port directory, tested as it is: the
script copies it into a temporary tree, registers that as the `porttest`
overlay ahead of all others, and removes it on exit. Use it for a port that
`portupdate` left in its checkout:

```sh
porttest /usr/local/poudriere/portupdate/devel/py-rapidfuzz
```

The port itself is always rebuilt, even when its version has not changed: a
first `poudriere bulk -C` builds just that origin, since `-C` cleans every
origin on its command line and the interactive run lists the dependencies too.
The dependencies are reused from the repository. If the port fails to build,
the shell still opens, with its dependencies installed and the port left out,
so you can rerun the failing step by hand, and the script exits 1 once you
leave it.

| Option | Effect |
| --- | --- |
| *(none)* | `HEAD` tree, no overlay |
| `-h`, `--help` | shows the options |
| `-O tree` | adds the `tree` overlay, ahead of the `-o` ones; repeatable |
| `-o` | adds the `overlay` and `ports` overlays (`-O overlay -O ports`) |
| `-p tree` | uses the `tree` ports tree, e.g. `-p 2026Q4` |
| `-r` | stays root, see below |
| `-s option` | forces `option` on for the port under test; repeatable |
| `-u option` | forces `option` off for the port under test; repeatable |

`-s` and `-u` go into the per-run make.conf as `_SET_FORCE` and
`_UNSET_FORCE`, which outrank saved options, and into the dependency lookup, so
the jail gets the dependencies of that option set. To test only
`www/py-playwright`'s Chromium, without its Firefox runs:

```sh
./scripts/porttest -o -u FIREFOX www/py-playwright
```

Dependencies are read from the first overlay with a copy of the port when
`-o` is given, `overlay` before `ports`, which is the copy poudriere builds;
otherwise from the tree under `/usr/local/poudriere/ports/<tree>`.
The lookup reads `/usr/local/etc/poudriere.d/make.conf` in place of the host's
`/etc/make.conf`, so it picks the same `DEFAULT_VERSIONS` as the jail. It does not
read the per-jail, per-tree or per-set `make.conf` files.

The interactive shell runs as `nobody`, not root, because service fixtures
spawn real daemons and some refuse to start as root — `memcached` exits with
`must add '-u root' to start as root`, so every test behind that fixture errors
out after the twenty-second watcher timeout. The script writes
`BUILD_AS_NON_ROOT=yes` to the per-jail, per-tree config file, which poudriere
reads last and so wins over `poudriere.conf`, and removes it again on the way
out. It refuses to run if that file already exists rather than clobber it.

The same file sets `USE_TMPFS=no`, so the jail, its `/wrkdirs` and `/tmp` live
on disk. `TMPFS_BLACKLIST` does not help here: it covers the builds poudriere
runs itself, while `make test` in the shell uses the jail's own tmpfs, capped
by `TMPFS_LIMIT`. Large suites such as `www/py-playwright`'s fill that.

Pass `-r` to stay root instead (`./scripts/porttest -r news/sabnzbd`), for
suites such as permission tests that expect it. The file then holds
`BUILD_AS_NON_ROOT=no`, which has to be explicit because poudriere defaults to
non-root whenever `CCACHE_DIR` is unset.

With `CCACHE_DIR` set, a non-root run needs `CCACHE_DIR_NON_ROOT_SAFE=yes` in
`poudriere.conf`, or poudriere refuses it outright:

```
BUILD_AS_NON_ROOT + CCACHE_DIR manual action required.
```

That flag also makes poudriere default to non-root, so add
`BUILD_AS_NON_ROOT=no` beside it to keep plain bulk builds as root. The flag only
promises that `nobody` can write the cache, so set that up once on the host. The
builders' `nobody` is uid and gid 65534, the host's `nobody` group:

```sh
echo "umask = 002" >> /var/cache/ccache/ccache.conf
find /var/cache/ccache -type d -exec chmod 2775 {} +
find /var/cache/ccache -type f -exec chmod 0664 {} +
chown -R :nobody /var/cache/ccache
mkdir -p /var/cache/ccache/tmp && chmod 1777 /var/cache/ccache/tmp
```

Without the last line, ccache cannot write its temporary files and every
compile fails with `Failed to create temporary file for /root/.ccache/tmp/...`.

It also writes `<category>_<port>_SET_FORCE+=NLS DOCS` to the per-jail, per-tree
`make.conf`, so the port under test is built with NLS, and its translation
tests have a locale to load, and with DOCS, so its documentation build is
tested too; `-u DOCS` turns that off. The `_SET_FORCE` form beats a saved options file,
and because it is keyed on the origin, dependencies keep their own options.
Like the config file, it is removed on exit and the script refuses to run if
one already exists.

Running as `nobody` does not supply `USER`. The test phase is launched with
`SETENVI`, which is `env -i`, and `WRK_ENV` carries only `HOME`, `LANG`,
`MACHINE_ARCH`, `PWD`, `GIT_CEILING_DIRECTORIES`, `__MAKE_CONF`, `PATH`,
`TERM`, `TMPDIR`, `OSVERSION` and the `UNAME_*` set. A port whose suite reads
`os.environ["USER"]` has to pass it itself:

```make
_TEST_USER!=	id -un
TEST_ENV=	USER=${_TEST_USER}
```

## portupdate

Updates a port in the ports tree to its latest PyPI or GitHub release, commits
it as `category/port: update to <version>` and writes a `git format-patch -k`
against `origin/HEAD` into the current directory:

```sh
./scripts/portupdate devel/py-pytest-asyncio
```

With no argument it takes the origin of the port you are standing in.

| Option | Effect |
| --- | --- |
| *(none)* | update, commit and write the patch, without building |
| `-f` | discards unfinished edits to any port in its checkout, for good |
| `-h`, `--help` | shows the options |
| `-i` | opens a `porttest` shell to run `make test`, and commits unless the port failed to build |
| `-k` | runs `-t` and `-i` even when something needs a person; the port is still left uncommitted |
| `-n` | shows the result, then undoes it |
| `-t` | runs `poudriere testport` first and commits only if it passes |
| `-v version` | uses this version instead of the latest one |

It needs `git`, `jq`, `portfmt`, `portlint` and `pkg`. It loads `portlib`
from the directory the script really lives in, so install the two side by side,
or link to the script.

It works in its own checkout, `/usr/local/poudriere/portupdate`, so a running
poudriere never sees the edits. Each run starts from a fresh `origin/HEAD`, and
refuses to start while the checkout has unfinished edits, unless you pass `-f`.

A run does the following:

1. Finds the newest stable version, within the port's `PORTSCOUT` limits. On
   GitHub it uses releases, or tags if the project has no releases.
2. Sets the version, drops `PORTREVISION` and runs `make makesum`. A Cargo port
   also gets `make cargo-crates-merge`. Dependencies written `>0` become
   `>=0`.
3. Compares what the old and new sources say they require. It removes packages
   that are no longer required from `RUN_DEPENDS`, adds a new unconditional run
   or build requirement to `RUN_DEPENDS` or `BUILD_DEPENDS` when the tree has
   its `py-` port, rewrites the bound of one the port already lists there to
   upstream's, printing a note when the tree's port does not meet the new bound
   yet, and raises the Python version
   in `USES` once the project needs 3.13 or newer. It ignores changes to lint, docs and dev extras, and to test
   extras, unless the tests gain a package that `TEST_DEPENDS` lacks.
4. Applies `portfmt` to the whole Makefile, puts its variables in the order
   `portclippy` asks for, then runs `portclippy` and `portlint -A`.

It leaves the edits uncommitted, and prints the commands to finish by hand, if:

- the requirements changed in any other way, or could not be compared; for each
  change it shows the old and new form, what the Makefile lists for it, and the
  tree's `py-` port with its version and the dependency line to add
- upstream's tests use a new package that `TEST_DEPENDS` lacks
- `portlint -A` found an error
- the port does not use autoplist, or has a `pkg-plist` as well
- `-t` failed, or the port failed to build under `-i`

It stops early if PyPI renamed the download, if the port sets `GH_TAGNAME` or
`GH_TUPLE`, if it uses Go modules, or if its version comes from another file.

`-t` builds in the usual `152Ramd64` jail and `HEAD` tree with the `overlay`
and `ports` overlays, so it cannot run while another build uses that jail and tree. Like any
`testport`, it can remove the port's old package until the next bulk run.

## portcreate

Creates a Python port from a PyPI project's latest release, adds it to its
category's `SUBDIR`, commits it as `[NEW PORT] category/py-name: <COMMENT>` and
writes a `git format-patch -k` against `origin/HEAD` into the current directory:

```sh
./scripts/portcreate www/py-flask-themes2
```

| Option | Effect |
| --- | --- |
| *(none)* | create, commit and write the patch, without building |
| `-f` | discards unfinished edits to any port in its checkout, for good |
| `-h`, `--help` | shows the options |
| `-i` | opens a `porttest` shell to run `make test`, and commits unless the port failed to build |
| `-k` | runs `-t` and `-i` even when something needs a person; the port is still left uncommitted |
| `-m maintainer` | sets `MAINTAINER`, instead of the `maintainer=` default at the top of the script (`ports@FreeBSD.org`) |
| `-n` | shows the result, then undoes it |
| `-p project` | looks up this PyPI project, when it is not the origin minus `py-` |
| `-t` | runs `poudriere testport` first and commits only if it passes |
| `-v version` | uses this version instead of the latest one |

It shares `portlib`, the checkout and the closing steps with `portupdate`,
and needs `fetch` as well. From PyPI and the sdist it writes:

- `DISTNAME` when the sdist's name is not the port name, and `USES=zip` for a
  `.zip` sdist;
- `COMMENT` from the summary, `WWW` from the home page or source URL, and a
  `pkg-descr` holding the summary, to expand by hand;
- `LICENSE` from the SPDX expression, the license field or the one license
  classifier, with `LICENSE_COMB` and `LICENSE_FILE` where they apply;
- `USES=python`, with `:3.N+` only when the project needs 3.13 or newer;
- `BUILD_DEPENDS` from `build-system.requires`, `RUN_DEPENDS` from the
  requirements, and `TEST_DEPENDS` from a test extra, each with upstream's
  lower bound, carrying the port's epoch when the bound is above 0;
- `USES=pytest` when the test files or a test extra use pytest, or
  `USE_PYTHON=unittest` when the tests use only unittest;
- a DOCS option when the sdist has a Sphinx `docs/conf.py` or an
  `mkdocs.yml`: `PORTDOCS=*`, an HTML build into `DOCSDIR`, and
  `DOCS_BUILD_DEPENDS` holding Sphinx or MkDocs, the docs extra, and the ports
  for the extensions, plugins and theme the configuration loads;
- a default-off option for each other extra, skipping lint, dev and `all`
  extras;
- `NO_ARCH` unless the source has compiled code.

Requirements that cannot apply on FreeBSD or on the tree's oldest Python are
left out. It leaves the edits uncommitted, and prints the commands to finish by
hand, if:

- a requirement has no port in the tree, or matches several
- a requirement depends on a marker it cannot settle
- an import in the source, or in its tests, matches no requirement
- `conf.py` uses autodoc, `mkdocs.yml` uses mkdocstrings, or either loads a
  theme, plugin or extension it cannot place
- the license, `requires-python` or a `setuptools` bound newer than the tree's
  needs a person
- the source has compiled code, or lists its dependencies only in `setup.py` or
  `setup.cfg`
- `portlint -A` found an error, or `-t` failed

## distclean

Runs `poudriere distclean -a` on the `HEAD` tree without deleting the
distfiles of overlay ports. Run it as root on the poudriere host:

```sh
distclean       # poudriere lists the stale files and asks before removing them
distclean -n    # list only
distclean -y    # remove without asking
```

`-n` and `-y` go straight to poudriere; `-p tree` picks another tree, e.g.
`-p 2026Q4`; `-h` or `--help` shows the options. Expect about 12 minutes, most of it poudriere reading the tree.

`poudriere distclean -p overlay` cannot read an overlay, which has no `Mk/`,
and without the overlays it would delete the distfiles of every overlay port
that is ahead of the tree. poudriere ignores dotfiles, so for the run the
script renames each distfile a `distinfo` in `overlay` or `ports` lists to
`.overlay-keep.<name>`, and renames it back on exit. A run that was killed
outright leaves them renamed; the next run restores them first. A bulk build
running at the same time can re-fetch a hidden distfile, which is harmless.
