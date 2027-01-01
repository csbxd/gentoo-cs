# Copyright 1999-2027 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

DESCRIPTION="Google Android CLI launcher for Android development and automation"
HOMEPAGE="https://developer.android.com/tools/agents/android-cli"
SRC_URI="
	amd64? ( https://dl.google.com/android/cli/${PV}/linux_x86_64/android -> ${P}-amd64 )
	arm64? ( https://dl.google.com/android/cli/${PV}/linux_arm64/android -> ${P}-arm64 )
"
S="${WORKDIR}"

LICENSE="android"
SLOT="0"
KEYWORDS="-* ~amd64 ~arm64"
RESTRICT="bindist mirror strip"

RDEPEND="
	app-misc/ca-certificates
	amd64? ( >=sys-libs/glibc-2.16 )
	arm64? ( >=sys-libs/glibc-2.38 )
"

QA_PREBUILT="usr/bin/android"

src_unpack() { :; }

src_install() {
	newbin "${DISTDIR}/${P}-${ARCH}" android
}

pkg_postinst() {
	elog "On first use, the launcher downloads the CLI and its runtime into"
	elog "your Android user directory (normally ~/.android). These components"
	elog "are updated by Google independently of the Portage launcher package."
	elog "Run android --no-metrics --version to check the installation without metrics."
}
