# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8
inherit cmake

DESCRIPTION="Configurable Bilibili RIFE interpolation browser extension and native host"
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
}

pkg_postinst() {
	elog "Upgrade the GPU server to modeld >= 2.2 for the 120 fps option."
	elog "Select 60 or 120 FPS in Bilibili's quality menu. Select a native quality to restore DASH."
	elog "Click the Chrome toolbar icon to edit settings in place without opening a tab."
	elog "The signed extension updates through the configured Linux browser policy."
	elog "Refresh Bilibili after the update. Alt+Shift+I toggles your default target."
	elog "The native host reads your existing modeld client configuration. API keys stay local."
}
