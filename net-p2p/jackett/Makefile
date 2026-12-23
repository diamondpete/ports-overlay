PORTNAME=	jackett
DISTVERSIONPREFIX=	v
DISTVERSION=	0.25.257
CATEGORIES=	net-p2p

MAINTAINER=	tremere@cainites.net
COMMENT=	Torznab proxy implementation of the Newznab API
WWW=		https://github.com/Jackett/Jackett

LICENSE=	GPLv2
LICENSE_FILE=	${WRKSRC}/LICENSE

BUILD_DEPENDS=	dotnet>=${DOTNET_VERSION}:lang/dotnet
LIB_DEPENDS=	libinotify.so:devel/libinotify \
		libunwind.so.11:devel/libunwind-devel
RUN_DEPENDS=	${LOCALBASE}/lib/libicuuc.so:devel/icu \
		dotnet:lang/dotnet-host

USES=		gssapi:mit ssl
USE_GITHUB=	yes
GH_ACCOUNT=	Jackett
GH_PROJECT=	Jackett
USE_RC_SUBR=	jackett

USERS=		jackett
GROUPS=		jackett

DOTNET_ARCH=	${ARCH:S/amd64/x64/:S/aarch64/arm64/:S/powerpc64le/ppc64le/}
DOTNET_NOWARN=	-p:NoWarn=1701%3B1702%3BASPDEPR005%3BASPDEPR008

DOTNET_CMD=	${SETENV} HOME=${WRKDIR} ${LOCALBASE}/bin/dotnet

.include <bsd.port.pre.mk>

.include "Makefile.nuget"
.include "${PORTSDIR}/shells/powershell/nuget.mk"

DOTNET_VERSION!=	${MAKE} -C ${PORTSDIR}/lang/dotnet -V DOTNETVERSION
DOTNET_TFW=		net${DOTNET_VERSION}

.if ${ARCH} == powerpc64le
PLIST_SUB+=	CORECLR="@comment " MONO=
.else
PLIST_SUB+=	CORECLR= MONO="@comment "
.endif

post-patch:
	${REINPLACE_CMD} "s/0.0.0/${DISTVERSION}/" \
		${WRKSRC}/src/Jackett.Common/Jackett.Common.csproj
	${REINPLACE_CMD} -e "s|<TargetFrameworks>.*</TargetFrameworks>|<TargetFrameworks>${DOTNET_TFW}</TargetFrameworks>|" \
		-e "s|net9\.0|${DOTNET_TFW}|g" \
		${WRKSRC}/src/Jackett.Server/Jackett.Server.csproj \
		${WRKSRC}/src/Jackett.Common/Jackett.Common.csproj \
		${WRKSRC}/src/DateTimeRoutines/DateTimeRoutines.csproj
	${REINPLACE_CMD} -E '/PackageReference Include="(Microsoft\.CSharp|Microsoft\.Extensions\.Configuration|System\.Text\.Encoding\.CodePages|System\.Text\.Json)"/d' \
		${WRKSRC}/src/Jackett.Common/Jackett.Common.csproj \
		${WRKSRC}/src/Jackett.Server/Jackett.Server.csproj

do-build:
	cd ${WRKSRC}/src && \
	${DOTNET_CMD} nuget add source ${DISTDIR}/nuget && \
	${DOTNET_CMD} nuget disable source nuget.org && \
	${DOTNET_CMD} restore Jackett.Server -s ${DISTDIR}/nuget --packages ${WRKDIR}/packages && \
	${DOTNET_CMD} publish Jackett.Server ${DOTNET_NOWARN} -f ${DOTNET_TFW} -c Release \
		-r freebsd.${_OSVERSION_MAJOR}-${DOTNET_ARCH} --sc -p:PublishReadyToRun=false -o bin/publish

do-install:
	cd ${WRKSRC}/src/bin/publish && ${COPYTREE_SHARE} . ${STAGEDIR}/${DATADIR} "! -name jackett"
	${INSTALL_PROGRAM} ${WRKSRC}/src/bin/publish/jackett ${STAGEDIR}/${DATADIR}

.include <bsd.port.post.mk>
