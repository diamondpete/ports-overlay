PORTNAME=	playwright
DISTVERSION=	1.66.1
CATEGORIES=	www python
MASTER_SITES=	PYPI
PKGNAMEPREFIX=	${PYTHON_PKGNAMEPREFIX}

MAINTAINER=	yuri@FreeBSD.org
COMMENT=	High-level API to automate web browsers
WWW=		https://playwright.dev/python/ \
		https://github.com/Microsoft/playwright-python

LICENSE=	APACHE20
LICENSE_FILE=	${WRKSRC}/LICENSE

BUILD_DEPENDS=	${PY_SETUPTOOLS} \
		${PYTHON_PKGNAMEPREFIX}setuptools-scm>=0:devel/py-setuptools-scm@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}wheel>=0.45.1:devel/py-wheel@${PY_FLAVOR}
LINUX_DEPENDS=	linux-${LINUX_BASE}-alsa-lib>=0:audio/linux-${LINUX_BASE}-alsa-lib \
		linux-${LINUX_BASE}-at-spi2-atk>=0:accessibility/linux-${LINUX_BASE}-at-spi2-atk \
		linux-${LINUX_BASE}-atk>=0:accessibility/linux-${LINUX_BASE}-atk \
		linux-${LINUX_BASE}-cairo>=0:graphics/linux-${LINUX_BASE}-cairo \
		linux-${LINUX_BASE}-cups-libs>=0:print/linux-${LINUX_BASE}-cups-libs \
		linux-${LINUX_BASE}-dbus-libs>=0:devel/linux-${LINUX_BASE}-dbus-libs \
		linux-${LINUX_BASE}-dri>=0:graphics/linux-${LINUX_BASE}-dri \
		linux-${LINUX_BASE}-gstreamer1>=0:multimedia/linux-${LINUX_BASE}-gstreamer1 \
		linux-${LINUX_BASE}-libxkbcommon>=0:x11/linux-${LINUX_BASE}-libxkbcommon \
		linux-${LINUX_BASE}-nspr>=0:devel/linux-${LINUX_BASE}-nspr \
		linux-${LINUX_BASE}-nss>=0:security/linux-${LINUX_BASE}-nss \
		linux-${LINUX_BASE}-pango>=0:x11-toolkits/linux-${LINUX_BASE}-pango
RUN_DEPENDS=	${PYTHON_PKGNAMEPREFIX}greenlet>=3.1.1:devel/py-greenlet@${PY_FLAVOR} \
		node26>=0:www/node26
TEST_DEPENDS=	${PYTHON_PKGNAMEPREFIX}asyncio-atexit>=0:devel/py-asyncio-atexit@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}autobahn>=0:www/py-autobahn@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}cryptography>=0:security/py-cryptography@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}objgraph>=0:devel/py-objgraph@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}pillow>=0:graphics/py-pillow@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}pixelmatch>=0:graphics/py-pixelmatch@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}pyee>=0:devel/py-pyee@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}pyopenssl>=0:security/py-pyopenssl@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}pytest-asyncio>=0:devel/py-pytest-asyncio@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}pytest-rerunfailures>=0:devel/py-pytest-rerunfailures@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}pytest-timeout>=0:devel/py-pytest-timeout@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}pytest-xdist>=0:devel/py-pytest-xdist@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}service-identity>=0:security/py-service-identity@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}twisted>=26.4.0:devel/py-twisted@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}zope.interface>=0:devel/py-zope.interface@${PY_FLAVOR} \
		pulseaudio>=0:audio/pulseaudio

USES=		cpe display:test pytest python:3.10+
CPE_VENDOR=	microsoft
CPE_TARGET_SW=	linux
USE_PYTHON=	autoplist concurrent pep517
# Chromium (via ports) Test Results
#   common: 4 passed
#   reference count: 2 passed
#   sync:  3885 passed, 86 skipped, 6 xfailed
#   async: 3991 passed, 86 skipped, 6 xfailed
# Firefox (via ports) Test Results
#   common: 4 passed
#   reference count: 2 passed
#   sync:  3698 passed, 275 skipped, 4 xfailed
#   async: 3800 passed, 279 skipped, 4 xfailed
# Firefox (via Linux) Test Results
#   common: 4 passed
#   reference count: 2 passed
#   sync:  3680 passed, 274 skipped, 4 xfailed
#   async: 3782 passed, 278 skipped, 4 xfailed
#
# Skipped Tests
# padding_and_border: www/chromium's Noto Serif overflows the border, upstream's image uses DejaVu
# headed (FIREFOX off): the Linux Firefox crashes on Xvfb
# should_play_video_smoke (FIREFOX off): the Linux Firefox hangs playing MP4/Ogg
PYTEST_IGNORED_TESTS=	should_take_into_account_padding_and_border

TEST_ARGS=	--disable-plugin-autoload \
		-p \
		asyncio \
		-p \
		rerunfailures \
		-p \
		timeout \
		-p \
		xdist \
		-n \
		${MAKE_JOBS_NUMBER} \
		--maxschedchunk=1 \
		--reruns \
		3 \
		-o \
		tmp_path_retention_policy=failed
TEST_ENV=	PYTHONPATH=${STAGEDIR}${PYTHONPREFIX_SITELIBDIR}

TEST_WRKSRC=	${WRKDIR}/test

PLIST_FILES=	${PYTHONPREFIX_SITELIBDIR:S;${PREFIX}/;;}/playwright/driver/node

LINUX_BASE=	${linux_ARGS}

XARCH:=		${ARCH:S/amd64/x64/:S/aarch64/arm64/}

_FIREFOX_SKIPPED_TESTS=		${_PYTEST_ALL_IGNORED_TESTS} \
				${FIREFOX_IGNORED_TESTS}

OPTIONS_DEFINE=		CHROMIUM FFMPEG FIREFOX LINUX
OPTIONS_DEFAULT=	CHROMIUM FFMPEG FIREFOX
CHROMIUM_DESC=		Use www/chromium for Chromium
FFMPEG_DESC=		Use multimedia/ffmpeg for video recording
FIREFOX_DESC=		Use www/firefox-playwright for Firefox
LINUX_DESC=		Install Linux libraries for downloaded browsers

CHROMIUM_RUN_DEPENDS=	chromium>=0:www/chromium
CHROMIUM_VARS=		_TEST_BROWSERS+=chromium
FFMPEG_RUN_DEPENDS=	ffmpeg>=0:multimedia/ffmpeg
FIREFOX_RUN_DEPENDS=	firefox-playwright>=0:www/firefox-playwright
FIREFOX_VARS=		_TEST_BROWSERS+=firefox
FIREFOX_VARS_OFF=	FIREFOX_IGNORED_TESTS+=should_ignore_page_pause_when_headed \
			FIREFOX_IGNORED_TESTS+=should_play_video_smoke \
			FIREFOX_IGNORED_TESTS+=test_headful
LINUX_RUN_DEPENDS=	dejavu>=0:x11-fonts/dejavu \
			${LINUX_DEPENDS}
LINUX_USES=		linux:rl9
LINUX_VARS=		_TEST_BROWSERS+=firefox

post-patch:
	@${REINPLACE_CMD} \
		-e 's|^license = "Apache-2.0"|license = {text = "Apache-2.0"}|' \
		-e 's|^requires = .*|requires = ["setuptools", "setuptools-scm", "wheel"]|' \
		${WRKSRC}/pyproject.toml

post-install:
# replace node binary from the zip archive with JS scripts with the FreeBSD native binary
	@cd ${STAGEDIR}${PYTHONPREFIX_SITELIBDIR}/playwright/driver && \
		${RM} -f node && \
		${LN} -s ${LOCALBASE}/bin/node
# patch JS scripts: process.platform
	@${GREP} -rl 'process.platform === "linux"' ${STAGEDIR}${PYTHONPREFIX_SITELIBDIR} | \
		${GREP} "\.js$$" | \
		${XARGS} ${REINPLACE_CMD} -i '' \
			-e 's/process.platform === "linux"/(process.platform === "linux" || process.platform === "freebsd")/'
	@${GREP} -rl 'process.platform !== "linux"' ${STAGEDIR}${PYTHONPREFIX_SITELIBDIR} | \
		${GREP} "\.js$$" | \
		${XARGS} ${REINPLACE_CMD} -i '' \
			-e 's/process.platform !== "linux"/(process.platform !== "linux" \&\& process.platform !== "freebsd")/'
# patch JS scripts: env var PLAYWRIGHT_HOST_PLATFORM_OVERRIDE
	@${REINPLACE_CMD} \
		-i '' \
		-e 's/if (process.env.PLAYWRIGHT_HOST_PLATFORM_OVERRIDE) {/if (true) {/' \
		-e 's/process.env.PLAYWRIGHT_HOST_PLATFORM_OVERRIDE/"ubuntu24.04-${XARCH}"/' \
		${STAGEDIR}${PYTHONPREFIX_SITELIBDIR}/playwright/driver/package/lib/coreBundle.js

post-install-CHROMIUM-on:
# use www/chromium
	@${REINPLACE_CMD} \
		-i '' \
		-e 's|findExecutablePath(chromium.dir, "chromium")|"${LOCALBASE}/bin/chrome"|' \
		-e 's|findExecutablePath(chromiumHeadlessShell.dir, "chromium-headless-shell")|"${LOCALBASE}/bin/chrome"|' \
		-e 's|_install: (force) => this._downloadExecutable(chromium, force, chromiumExecutable)|_install: () => Promise.resolve()|' \
		-e 's|_install: (force) => this._downloadExecutable(chromiumHeadlessShell, force, chromiumHeadlessShellExecutable)|_install: () => Promise.resolve()|' \
		${STAGEDIR}${PYTHONPREFIX_SITELIBDIR}/playwright/driver/package/lib/coreBundle.js

post-install-FFMPEG-on:
# video recording runs multimedia/ffmpeg
	@${REINPLACE_CMD} \
		-i '' \
		-e 's|findExecutablePath(ffmpeg.dir, "ffmpeg")|"${LOCALBASE}/bin/ffmpeg"|' \
		-e 's|_install: (force) => this._downloadExecutable(ffmpeg, force, ffmpegExecutable)|_install: () => Promise.resolve()|' \
		${STAGEDIR}${PYTHONPREFIX_SITELIBDIR}/playwright/driver/package/lib/coreBundle.js

post-install-FIREFOX-on:
# use www/firefox-playwright
	@${REINPLACE_CMD} \
		-i '' \
		-e 's|findExecutablePath(firefox.dir, "firefox")|"${LOCALBASE}/bin/firefox-playwright"|' \
		-e 's|_install: (force) => this._downloadExecutable(firefox, force, firefoxExecutable)|_install: () => Promise.resolve()|' \
		${STAGEDIR}${PYTHONPREFIX_SITELIBDIR}/playwright/driver/package/lib/coreBundle.js

pre-test:
	@${MKDIR} ${TEST_WRKSRC}
	@${CP} -R ${WRKSRC}/tests ${WRKSRC}/pyproject.toml ${TEST_WRKSRC}

pre-test-LINUX-on:
	@${SETENVI} ${WRK_ENV} ${TEST_ENV} ${PYTHON_CMD} -m playwright install firefox

do-test:
	@cd ${TEST_WRKSRC} && status=0; \
	for browser in ${_TEST_BROWSERS:O:u}; do \
		case $${browser} in \
		firefox) \
			select="--browser firefox"; \
			filter='${_FIREFOX_SKIPPED_TESTS:C/^(.)/and not \1/:tW:C/^and //}' ;; \
		chromium) \
			select="--browser chromium --browser-channel chromium"; \
			filter='${_PYTEST_FILTER_EXPRESSION}' ;; \
		esac; \
		for api in common test_reference_count_async.py sync async; do \
			tmp=$$(${MKTEMP} -d /tmp/pw-$${api}.XXXXXX); \
			pulse="${SETENVI} HOME=$${tmp} XDG_RUNTIME_DIR=$${tmp} ${LOCALBASE}/bin/pulseaudio"; \
			$${pulse} --daemonize=yes -n --exit-idle-time=-1 \
				--load=module-null-sink \
				--load="module-native-protocol-unix socket=$${tmp}/pulse.sock auth-anonymous=1"; \
			${SETENVI} ${WRK_ENV} ${TEST_ENV} TMPDIR=$${tmp} \
				PULSE_SERVER=unix:$${tmp}/pulse.sock \
				${PYTHON_CMD} -m pytest \
				-k "$${filter}" -rs -v -o addopts= \
				${TEST_ARGS} $${select} tests/$${api} || status=1; \
			$${pulse} --kill; \
			while $${pulse} --check; do sleep 0.1; done; \
			${RM} -r $${tmp}; \
		done; \
	done; \
	exit $${status}

.include <bsd.port.mk>
