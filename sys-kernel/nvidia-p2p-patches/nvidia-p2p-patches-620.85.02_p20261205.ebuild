# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

DESCRIPTION="Version-matched aikitoria BAR1 P2P patches for NVIDIA open kernel modules"
HOMEPAGE="https://github.com/aikitoria/open-gpu-kernel-modules"
S="${WORKDIR}"

LICENSE="GPL-2 MIT"
SLOT="0"
KEYWORDS="~amd64"

RDEPEND="~x11-drivers/nvidia-drivers-620.85.02[modules]"
BDEPEND="app-arch/xz-utils"

src_install() {
	xz -dc "${FILESDIR}/9999-aikitoria-620.85.02-bar1-p2p.patch.xz" \
		> "${T}/9999-aikitoria-620.85.02-bar1-p2p.patch" || die
	insinto /etc/portage/patches/x11-drivers/nvidia-drivers-620.85.02
	doins "${T}/9999-aikitoria-620.85.02-bar1-p2p.patch"
}

pkg_postinst() {
	elog "Rebuild x11-drivers/nvidia-drivers-620.85.02 after installing this patchset."
	elog "It is applied by Gentoo's eapply_user during the driver's src_prepare."
	elog "Each GPU needs full-VRAM BAR1 coverage and IOMMU passthrough."
	elog "Disable RMForceStaticBar1=0 overrides; this patch needs static BAR1."
	elog "Update/remove this version-matched patchset before upgrading NVIDIA."
}
