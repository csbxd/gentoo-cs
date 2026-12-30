# Copyright 2026 Gentoo Authors
# Distributed under the terms of the GNU General Public License v2

EAPI=8

inherit cuda

DESCRIPTION="CUDA peer read/write correctness and copy bandwidth checks"
HOMEPAGE="https://github.com/csbxd/gentoo-cs"
S="${WORKDIR}"
LICENSE="MIT"
SLOT="0"
KEYWORDS="~amd64"

BDEPEND=">=dev-util/nvidia-cuda-toolkit-12"
RDEPEND=">=dev-util/nvidia-cuda-toolkit-12"

src_prepare() {
	default
}

src_compile() {
	"${EPREFIX}/opt/cuda/bin/nvcc" -O3 -std=c++17 \
		--compiler-bindir "$(cuda_gccdir)" \
		-gencode arch=compute_75,code=compute_75 \
		"${FILESDIR}/cuda-p2p-check.cu" -o cuda-p2p-check || die
}

src_install() {
	dobin cuda-p2p-check
	insinto /usr/share/${PN}
	doins "${FILESDIR}/cuda-p2p-check.cu"
}
