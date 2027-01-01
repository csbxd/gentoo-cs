# Copyright 2026-2027 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8
inherit cmake

DESCRIPTION="RIFE video interpolation for Bilibili, YouTube and optional HTML5 video sites"
HOMEPAGE="https://github.com/csbxd/modeld"
SRC_URI="
	https://github.com/csbxd/modeld/releases/download/v${PV}/modeld-${PV}.tar.gz
	https://github.com/csbxd/modeld/releases/download/v${PV}/modeld-browser-${PV}.crx
"
S="${WORKDIR}/modeld-${PV}"

LICENSE="MIT"
SLOT="0"
KEYWORDS="~amd64 ~arm64"
IUSE="+chrome chromium test"
REQUIRED_USE="|| ( chrome chromium )"
RESTRICT="!test? ( test )"

COMMON_DEPEND="dev-cpp/cpp-httplib:=[ssl] dev-libs/openssl:="
DEPEND="${COMMON_DEPEND} dev-cpp/nlohmann_json"
RDEPEND="${COMMON_DEPEND}"
BDEPEND="virtual/pkgconfig test? ( >=net-libs/nodejs-22.18.0 )"

src_configure() {
	local mycmakeargs=(
		-DMODELD_CLIENT=OFF
		-DMODELD_SERVER=OFF
		-DMODELD_BROWSER=ON
		-DBUILD_TESTING=$(usex test)
	)
	cmake_src_configure
}

src_test() {
	cmake_src_test
	MODELD_BROWSER_HOST="${BUILD_DIR}/modeld-browser-host" node --test tests/*.test.mjs || die
}

src_install() {
	cmake_src_install
	insinto /usr/share/modeld
	newins "${DISTDIR}/modeld-browser-${PV}.crx" browser.crx

	sed "s|/usr/bin/modeld-browser-host|${EPREFIX}/usr/bin/modeld-browser-host|" \
		browser/native-host.json > "${T}/native-host.json" || die
	if use chrome; then
		insinto /etc/opt/chrome/native-messaging-hosts
		newins "${T}/native-host.json" org.csbxd.modeld.browser.json
		insinto /etc/opt/chrome/policies/managed
		newins browser/chrome-policy.json modeld-browser.json
	fi
	if use chromium; then
		insinto /etc/chromium/native-messaging-hosts
		newins "${T}/native-host.json" org.csbxd.modeld.browser.json
		insinto /etc/chromium/policies/managed
		newins browser/chrome-policy.json modeld-browser.json
	fi
	docinto docs
	dodoc docs/browser.md docs/api.md docs/architecture.md docs/playback-diagnostics.md
	dodoc docs/validation-2.2.0{,-browser,-playback}.json docs/validation-2.2.1-popup.json
	dodoc docs/validation-2.2.2-popup.json docs/validation-2.3.0{,-browser,-cadence,-popup}.json
	dodoc docs/validation-2.3.2.json docs/validation-2.3.3.json docs/validation-2.3.5.json
}

pkg_postinst() {
	elog "Use modeld >= 2.3 for optional YouTube and generic HTML5 video support."
	elog "Select 60 or 120 FPS in the Bilibili quality menu. The native DASH player keeps the audio and clock."
	elog "Universal detection and YouTube support are the first switches in the toolbar popup."
	elog "Open the toolbar popup for live rates, buffering and drops. No status overlay covers the video."
	elog "After the signed extension updates to 2.3.5, reload open Bilibili video tabs."
	elog "Enable optional sites in the popup, then reload the player. Alt+Shift+I toggles interpolation."
	elog "The native host reads your existing modeld client configuration. API keys stay local."
}
