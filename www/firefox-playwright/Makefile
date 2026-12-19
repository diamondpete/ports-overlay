PORTNAME=	firefox-playwright
DISTVERSION=	162.0.2
CATEGORIES=	www
MASTER_SITES=	MOZILLA/firefox/releases/${DISTVERSION}${DISTVERSIONSUFFIX}/source \
		MOZILLA/firefox/candidates/${DISTVERSION}${DISTVERSIONSUFFIX}-candidates/build1/source
DISTNAME=	firefox-${DISTVERSION}
DISTFILES=	${DISTNAME}.source${EXTRACT_SUFX}
EXTRACT_ONLY=	${DISTNAME}.source.tar.xz

MAINTAINER=	lazeraman@gmail.com
COMMENT=	Firefox with the Juggler protocol for Playwright
WWW=		https://www.firefox.com/ \
		https://playwright.dev/

NOT_FOR_ARCHS=		i386
NOT_FOR_ARCHS_REASON=	fails to build: rust needs more address space than platform can provide

BUILD_DEPENDS=	nspr>=4.32:devel/nspr \
		nss>=3.134:security/nss \
		libevent>=2.1.8:devel/libevent \
		png>=1.6.45:graphics/png \
		dav1d>=1.0.0:multimedia/dav1d \
		libvpx>=1.15.0:multimedia/libvpx \
		${PYTHON_PKGNAMEPREFIX}sqlite3>=0:databases/py-sqlite3@${PY_FLAVOR} \
		v4l_compat>=0:multimedia/v4l_compat \
		nasm:devel/nasm \
		yasm:devel/yasm \
		zip:archivers/zip
RUN_DEPENDS=	noto-basic>=0:x11-fonts/noto-basic

USE_GECKO=	gecko
USE_MOZILLA=	-sqlite

USES=		tar:xz
CPE_PRODUCT=	firefox

# keep in sync with www/py-playwright
PLAYWRIGHT_VERSION=	1.66.0

USE_GITHUB=	nodefault
GH_TUPLE=	microsoft:playwright:v${PLAYWRIGHT_VERSION}:playwright

# helpful when testing beta
WRKSRC=		${WRKDIR}/firefox-${DISTVERSION}

EXTRA_PATCHES=	${WRKDIR}/bootstrap.diff:-p1

MOZILLA_PLIST_DIRS=	bin lib
MOZ_OPTIONS=	--enable-application=browser \
		--with-app-name=${MOZILLA}

.include "${.CURDIR}/../../www/firefox/Makefile.options"

.include <bsd.port.options.mk>

.if ${ARCH} != powerpc64
BUILD_DEPENDS+=	${LOCALBASE}/share/wasi-sysroot/lib/wasm32-wasip1/libc++abi.a:devel/wasi-libcxx${LLVM_VERSION} \
		${LOCALBASE}/share/wasi-sysroot/lib/wasm32-wasip1/libc.a:devel/wasi-libc@${LLVM_VERSION} \
		wasi-compiler-rt${LLVM_VERSION}>=0:devel/wasi-compiler-rt${LLVM_VERSION}
MOZ_OPTIONS+=	--with-wasi-sysroot=${LOCALBASE}/share/wasi-sysroot
.endif

# 162.0.1 fixes the StartupCache stall itself and drops the argument Playwright's hunk passes
post-extract:
	@${TAR} -xf ${DISTDIR}/${DISTFILE_playwright} \
		-C ${WRKDIR} playwright-${PLAYWRIGHT_VERSION}/browser_patches/firefox
	@${AWK} '/^diff --git /{skip = ($$3 == "a/startupcache/StartupCache.cpp")} !skip' \
		${WRKSRC_playwright}/browser_patches/firefox/patches/bootstrap.diff > ${WRKDIR}/bootstrap.diff

post-patch:
	@${REINPLACE_CMD} -e 's|%%LOCALBASE%%|${LOCALBASE}|g' \
		${WRKSRC}/browser/app/nsBrowserApp.cpp
	@${CP} -R ${WRKSRC_playwright}/browser_patches/firefox/juggler ${WRKSRC}/juggler

post-install:
	${INSTALL_DATA} ${WRKSRC_playwright}/browser_patches/firefox/preferences/playwright.cfg \
		${STAGEDIR}${PREFIX}/lib/${MOZILLA}
	${MKDIR} ${STAGEDIR}${PREFIX}/lib/${MOZILLA}/defaults/pref
	${INSTALL_DATA} ${WRKSRC_playwright}/browser_patches/firefox/preferences/00-playwright-prefs.js \
		${STAGEDIR}${PREFIX}/lib/${MOZILLA}/defaults/pref

.include <bsd.port.mk>
