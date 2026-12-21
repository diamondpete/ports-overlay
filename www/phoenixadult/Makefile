PORTNAME=	phoenixadult
DISTVERSION=	1.0.0a583
CATEGORIES=	www
MASTER_SITES=	https://codeberg.org/PhoenixAdultProvider/PhoenixAdult/archive/
DISTNAME=	${PA_COMMIT}
DIST_SUBDIR=	${PORTNAME}

MAINTAINER=	ports@FreeBSD.org
COMMENT=	Plex metadata provider for scene videos from adult sites
WWW=		https://codeberg.org/PhoenixAdultProvider/PhoenixAdult

LICENSE=	GPLv3+
LICENSE_FILE=	${WRKSRC}/LICENSE

BUILD_DEPENDS=	${PYTHON_PKGNAMEPREFIX}setuptools>=61:devel/py-setuptools@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}wheel>=0:devel/py-wheel@${PY_FLAVOR}
RUN_DEPENDS=	${PYTHON_PKGNAMEPREFIX}argon2-cffi>=23.1:security/py-argon2-cffi@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}babel>=2.16:devel/py-babel@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}cachetools>=5.3:devel/py-cachetools@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}ddgs>=9.0:www/py-ddgs@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}dnspython>=2.6:dns/py-dnspython@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}fastapi>=0.115:www/py-fastapi@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}filelock>=4.3:sysutils/py-filelock@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}ftfy>=6.1:textproc/py-ftfy@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}httptools>=0.8.0:www/py-httptools@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}httpx2>=2.0:www/py-httpx2@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}Jinja2>=3.1:devel/py-Jinja2@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}lxml>=5.0:devel/py-lxml@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}packaging>=22:devel/py-packaging@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}parsel>=1.9:textproc/py-parsel@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}pillow>=11.0:graphics/py-pillow@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}psutil>=6.0:sysutils/py-psutil@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}pydantic2>=2.9:devel/py-pydantic2@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}python-dateutil>=2.9:devel/py-python-dateutil@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}python-dotenv>=1.0:www/py-python-dotenv@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}python-multipart>=0.0.20:www/py-python-multipart@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}python-slugify>=8.0:textproc/py-python-slugify@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}pyyaml>=5.1:devel/py-pyyaml@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}rapidfuzz>=3.10:devel/py-rapidfuzz@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}sqlite3>=0:databases/py-sqlite3@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}starlette>=0.40:www/py-starlette@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}text-unidecode>=1.3:converters/py-text-unidecode@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}text2digits>=0.1:textproc/py-text2digits@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}uvicorn>=0.34:www/py-uvicorn@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}uvloop>=0.15.1:devel/py-uvloop@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}w3lib>=1.21:www/py-w3lib@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}watchfiles>=0.20:devel/py-watchfiles@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}websockets>=13.0:devel/py-websockets@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}zxcvbn>=4.4:security/py-zxcvbn@${PY_FLAVOR}
TEST_DEPENDS=	${PYTHON_PKGNAMEPREFIX}httpx>=0.28.1:www/py-httpx@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}pytest-asyncio>=1.5:devel/py-pytest-asyncio@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}pytest-httpx2>=1.0:devel/py-pytest-httpx2@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}pytest>=8.3,1:devel/py-pytest@${PY_FLAVOR} \
		${PYTHON_PKGNAMEPREFIX}respx>=0.23.1:www/py-respx@${PY_FLAVOR}

USES=		python:3.13+ shebangfix
USE_PYTHON=	autoplist cryptography noflavors pep517 pytest
SHEBANG_FILES=	scripts/*/*.py
USE_RC_SUBR=	phoenixadult

NO_ARCH=	yes
SUB_FILES=	phoenixadult-run pkg-message
SUB_LIST=	DATADIR=${DATADIR} \
		PA_GROUP=${PA_GROUP} \
		PA_USER=${PA_USER} \
		PYTHON_CMD=${PYTHON_CMD}

WRKSRC=		${WRKDIR}/${PORTNAME}-src

PLIST_FILES=	${DATADIR_REL}/env.sample \
		${DATADIR_REL}/phoenixadult-run \
		${DATADIR_REL}/scripts/find_artwork_mismatches.py \
		${DATADIR_REL}/scripts/rebuild_from_bundles.py \
		${DATADIR_REL}/scripts/rename_studio.py \
		${DATADIR_REL}/scripts/start-with-tunnel.sh

PA_COMMIT=	6f404e66eda0e42a90a62317437f4848fbba19ee
PA_USER=	phoenixadult
PA_GROUP=	phoenixadult

OPTIONS_DEFINE=		CAIROSVG FACE IMPERSONATE PLAYWRIGHT TUNNEL
OPTIONS_DEFAULT=	FACE IMPERSONATE MAGICKNOX11 TUNNEL
OPTIONS_RADIO=		MAGICK
OPTIONS_RADIO_MAGICK=	MAGICKNOX11 MAGICKX11
CAIROSVG_DESC=		SVG clearLogo rasterization fallback (CairoSVG)
FACE_DESC=		Face-detection headshot cropping (OpenCV + YuNet)
IMPERSONATE_DESC=	Cloudflare TLS-fingerprint bypass (curl-impersonate)
MAGICKNOX11_DESC=	ImageMagick7 without X11
MAGICKX11_DESC=		ImageMagick7 with X11
MAGICK_DESC=		SVG clearLogo rasterization (librsvg + ImageMagick)
PLAYWRIGHT_DESC=	JS / AWS-WAF bypass via Playwright and native Chromium
TUNNEL_DESC=		Cloudflare quick tunnel at boot (rc.conf phoenixadult_tunnel_enable)

CAIROSVG_RUN_DEPENDS=		${PYTHON_PKGNAMEPREFIX}cairosvg>=0:graphics/py-cairosvg@${PY_FLAVOR}
FACE_RUN_DEPENDS=		${PYTHON_PKGNAMEPREFIX}numpy>=1.24:math/py-numpy@${PY_FLAVOR} \
				${PYTHON_PKGNAMEPREFIX}opencv-python-headless>=4.8:graphics/py-opencv-python-headless@${PY_FLAVOR}
IMPERSONATE_RUN_DEPENDS=	${PYTHON_PKGNAMEPREFIX}curl-cffi>=0.15:ftp/py-curl-cffi@${PY_FLAVOR}
MAGICKNOX11_RUN_DEPENDS=	magick:graphics/ImageMagick7@nox11 \
				rsvg-convert:graphics/librsvg2-rust
MAGICKX11_RUN_DEPENDS=		magick:graphics/ImageMagick7@x11 \
				rsvg-convert:graphics/librsvg2-rust
PLAYWRIGHT_RUN_DEPENDS=		chrome:www/chromium \
				${PYTHON_PKGNAMEPREFIX}playwright>=1.40:www/py-playwright@${PY_FLAVOR}
TUNNEL_RUN_DEPENDS=		cloudflared:net/cloudflared

post-extract:
	@${MV} ${WRKDIR}/${PORTNAME} ${WRKSRC}

post-install:
	@${MKDIR} ${STAGEDIR}${DATADIR} ${STAGEDIR}${DATADIR}/scripts
	${INSTALL_SCRIPT} ${WRKDIR}/phoenixadult-run ${STAGEDIR}${DATADIR}/phoenixadult-run
	${INSTALL_DATA} ${WRKSRC}/.env.example ${STAGEDIR}${DATADIR}/env.sample
	${INSTALL_SCRIPT} ${WRKSRC}/scripts/maintenance/rename_studio.py ${STAGEDIR}${DATADIR}/scripts/
	${INSTALL_SCRIPT} ${WRKSRC}/scripts/maintenance/find_artwork_mismatches.py ${STAGEDIR}${DATADIR}/scripts/
	${INSTALL_SCRIPT} ${WRKSRC}/scripts/maintenance/rebuild_from_bundles.py ${STAGEDIR}${DATADIR}/scripts/
	${INSTALL_SCRIPT} ${WRKSRC}/scripts/dev/start-with-tunnel.sh ${STAGEDIR}${DATADIR}/scripts/

.include <bsd.port.mk>
