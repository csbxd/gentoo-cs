# Copyright 1999-2027 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

DESCRIPTION="Google Android CLI launcher for Android development and automation"
HOMEPAGE="https://developer.android.com/tools/agents/android-cli"
S="${WORKDIR}"

LICENSE="android"
SLOT="0"
KEYWORDS=""
PROPERTIES="live"
RESTRICT="bindist mirror strip"

BDEPEND="net-misc/curl"
RDEPEND="
	app-misc/ca-certificates
	amd64? ( >=sys-libs/glibc-2.16 )
	arm64? ( >=sys-libs/glibc-2.38 )
"

QA_PREBUILT="usr/bin/android"

src_unpack() {
	local platform machine
	case ${ARCH} in
		amd64) platform=linux_x86_64 machine=3e00 ;;
		arm64) platform=linux_arm64 machine=b700 ;;
		*) die "Unsupported architecture: ${ARCH}" ;;
	esac

	curl --fail --silent --show-error --location --proto '=https' \
		--retry 3 --connect-timeout 30 --max-time 300 \
		--output android "https://dl.google.com/android/cli/latest/${platform}/android" \
		|| die "Failed to fetch the Android CLI launcher"

	# Check ELF64, little-endian encoding and e_machine before installation.
	local header
	header=$(od -An -tx1 -N20 android | tr -d '[:space:]') || die
	[[ ${header} == 7f454c460201* && ${header:36:4} == "${machine}" ]] \
		|| die "Invalid Android CLI launcher for ${ARCH}"
}

src_install() {
	dobin android
}

pkg_postinst() {
	elog "On first use, the launcher downloads the CLI and its runtime into"
	elog "your Android user directory (normally ~/.android). These components"
	elog "are updated by Google independently of the Portage launcher package."
	elog "Run android --no-metrics --version to check the installation without metrics."
}
