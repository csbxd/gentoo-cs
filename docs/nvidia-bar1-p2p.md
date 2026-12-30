# Version-managed BAR1 P2P for two modified RTX 4080 SUPER cards

The tested machine keeps its existing PCIe slots: GPU0 is `0000:01:00.0`
(NUMA 3), GPU1 is `0000:81:00.0` (NUMA 1), and `nvidia-smi topo -m` reports
`SYS`. Both are on one EPYC 7302P / TYAN S8030GM2NE host. Cross-root/NUMA
topology did not prevent working P2P in the tested configuration.

## Packages and pinned source

`sys-kernel/nvidia-p2p-patches-620.85.02_p20261205-r1` installs two user
patches scoped to `x11-drivers/nvidia-drivers-620.85.02`:

```text
/etc/portage/patches/x11-drivers/nvidia-drivers-620.85.02/
    9999-aikitoria-620.85.02-bar1-p2p.patch
    9999-z-uvm-ampere-ada-bar1-p2p-sys-noncoherent.patch
```

The first patch is generated from NVIDIA tag `620.85.02` to aikitoria commit
[`f8d5c0005347681010352dac482f9081fa015033`](https://github.com/aikitoria/open-gpu-kernel-modules/commit/f8d5c0005347681010352dac482f9081fa015033),
limited to `kernel-open/` and `src/`. It includes BAR1 P2P and shared-console
mapping support. The later experimental hugepage host-registration change
and the mixed-generation `libcuda` binary patch are excluded. These two
cards are the same generation, so their stock 620.85.02 userspace is retained.

The second patch ([upstream PR #56](https://github.com/aikitoria/open-gpu-kernel-modules/pull/56))
fixes UVM handling of BAR1 peer memory on Ampere and Ada. It maps
`UVM_APERTURE_SYS_NON_COHERENT` to noncoherent system memory in the copy
engine and page table entries, preserving the system address for peer copies.

The ebuild decompresses both patches and installs them as plain text.
The driver ebuild renames the source tree, then applies them in filename order
through `eapply_user`. Building and installing the NVIDIA modules remains a
normal Portage operation. The patchset depends on the matching driver version;
update or remove the patchset before upgrading to a different driver release.

```text
# /etc/portage/package.accept_keywords/50-nvidia-p2p
sys-kernel/nvidia-p2p-patches ~amd64
dev-util/cuda-p2p-check ~amd64
```

```sh
emerge -av sys-kernel/nvidia-p2p-patches
emerge -1av =x11-drivers/nvidia-drivers-620.85.02
emerge -av dev-util/cuda-p2p-check
```

Skip the driver rebuild only if the installed driver was already built with
both identical patches. The driver build log lists each applied patch.

## BAR1 and boot configuration

The [aikitoria driver](https://github.com/aikitoria/open-gpu-kernel-modules)
requires BAR1 coverage of the usable VRAM and IOMMU passthrough. Each card
advertises only 16 GiB natively. The existing `geforce-bar1-resize` package
arms the volatile `0x610` override and resizes both windows before NVIDIA
loads. Its per-card identity checks matched `10de:2702/10de:8986`.

```bash
# /etc/geforce-bar1-resize.conf on this tested host
CARDS="0000:01:00.0 0000:81:00.0"
SIZE=32G
ROUTE=auto
LAYOUT=off
DRIVER_OPTION=off
CONSOLE=skip
declare -A CARD=(
    [0000:01:00.0]="ids=10de:2702/10de:8986 size=32G route=0x610 driver_option=off"
    [0000:81:00.0]="ids=10de:2702/10de:8986 size=32G route=0x610 driver_option=off"
)
```

`DRIVER_OPTION=off` is intentional: `RMForceStaticBar1=0` conflicts with the
static mapping this P2P path needs. Run the resizer's `driver-option --write`
after updating its configuration and inspect other NVIDIA registry overrides.
The tested host keeps `NVreg_EnableResizableBar=1`; no static-BAR1-disable
override remains.

The persistent GRUB command line and `/etc/kernel/cmdline` contain:

```text
gpu_unlock.targets=0000:01:00.0,0000:81:00.0 iommu=pt
```

Keep all existing root/console parameters. On this AMD kernel, IOMMU was
already enabled; `iommu=pt` changed the GPU domains from `DMA-FQ` to
`identity`. The redundant `amd_iommu=on` token suggested by upstream was
rejected by this kernel and removed. No ACS override was needed on this host.
Passthrough is a platform DMA policy and removes DMA translation/isolation
for devices in identity domains; it is not just a CUDA setting.

The unlock module runs from initramfs first, then the BAR1 service runs from
the root filesystem before udev/module coldplug, then NVIDIA binds the cards.
The main initramfs contains `gpu_unlock` and its firmware, with NVIDIA modules
omitted. Both the one-shot test entry and a subsequent normal default boot
were verified. Final readbacks show `SS0=0x88888888`, `SS1=0x8` on both cards.

## Data and performance verification

`dev-util/cuda-p2p-check` is a small standalone CUDA program. It requires
exactly two visible GPUs and refuses to run transfers unless both directions
report CUDA peer access. For a larger system select the desired pair with
`CUDA_VISIBLE_DEVICES`. Stop GPU applications before allocating test buffers.

```sh
cuda-p2p-check 1
cuda-p2p-check 30
```

The large test allocates 30 GiB on each GPU. A kernel on each GPU directly
reads the other GPU's buffer and checks every word against an index-dependent
pattern. It also writes the other GPU's buffer, followed by owner-side
verification. The pattern includes the high index bits to detect aliasing
above 16 GiB. This cannot pass merely through `cudaMemcpyPeerAsync` falling
back to a host staging buffer.

Copy throughput uses a 256 MiB transfer, 32 repetitions per trial and the
median of five trials. Bidirectional throughput is the aggregate of both
concurrent directions. The 4-byte copy latency uses GPU events over 1000
copies per trial; it includes CUDA copy-command/queue overhead and is not a
physical PCIe round-trip measurement.

Final normal-boot results, NVIDIA 620.85.02 / kernel 7.3.11-s8030:

| Item | Result |
| --- | ---: |
| BAR1, each GPU | 32 GiB / 34359738368 resource bytes |
| IOMMU domain, each GPU | identity |
| CUDA peer access, both directions | supported |
| GPU0 to GPU1 copy | 26.313 GB/s |
| GPU1 to GPU0 copy | 26.313 GB/s |
| Concurrent bidirectional aggregate | 51.130 GB/s |
| 4-byte copy, GPU0 to GPU1 | 5.767 microseconds |
| 4-byte copy, GPU1 to GPU0 | 5.829 microseconds |
| 30 GiB direct read/write per GPU | passed, zero mismatches |
| Native cross-GPU atomics | not supported |

Ten numerical tensor cases passed on each card. Short 8192-square BF16/FP32
accumulation checks gave 186.95 and 187.92 TFLOPS, confirming the tensor
unlock also works on both cards. There were no Xid, AER, OOM or invalid boot
parameter errors on the final boot. These are boot and short functional
checks; suspend/resume, hot-reset and long-duration stability were not tested.

Sanitized raw results are in
[`benchmarks/dual-4080s-bar1-p2p-20261230.json`](benchmarks/dual-4080s-bar1-p2p-20261230.json).
Private host logs are under `/home/bxd/p2p-test-20261230/`. `modeld.service`
was restored to active/enabled; `strata.service` remains inactive/disabled.

## Host file audit and recovery

Manually edited host configuration:

* `/etc/geforce-bar1-resize.conf`
* `/etc/default/grub`
* `/etc/kernel/cmdline`
* `/boot/grub/custom.cfg`
* `/etc/portage/package.accept_keywords/50-nvidia-p2p`
* `/etc/portage/package.env/50-nvidia-p2p`
* `/etc/portage/env/nvidia-p2p-build.conf`

Both patch files, checker executable/source and NVIDIA modules are Portage
managed. GRUB configuration and initramfs were regenerated with their normal
tools. The old single-card test entries referenced removed 6.18 images and
were replaced with valid entries for the current kernel.

Pre-change configuration, initramfs and NVIDIA module backups are in
`/root/p2p-setup-20261230/`. `/boot/initramfs-7.3.11-s8030-pre-p2p.img` is
retained. GRUB ID `dual-gpu-p2p-rescue` boots the current kernel and the saved
image with NVIDIA modules blacklisted and BAR1/modeld services masked, so the
ASPEED console and SSH can be used for recovery.

For a full rollback, boot that rescue entry, restore the saved boot/BAR1
configuration, remove the patchset, then rebuild the matching NVIDIA driver
through Portage and regenerate the boot configuration/initramfs. Inspect the
version-scoped user-patch directory before the stock rebuild; a locally
modified configuration-protected patch may need separate handling.
