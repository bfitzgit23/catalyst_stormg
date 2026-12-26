# catalyst_stormg
Gentoo spec files for making stormg XFCE

## Calamares troubleshooting

(This repo's configs target **calamares 3.4.2** - pinned in the portage configs, see
`config/stages/package.mask/stage4`; the schemas are identical in 3.3.x.)

### Symptom: stuck on "loading modules (1 module …)" after launching calamares on the live ISO

This is a **disk probe hang**, not a `partition.conf` syntax problem. During startup the
`partition` module scans every storage device via KPMCore, then blocks until the scan finishes
(`PartitionViewStep::checkRequirements` -> `m_future->waitForFinished()`, verified in calamares
3.4.2 and unchanged from 3.3.x). If a device/filesystem stalls the probe, calamares never reaches
the welcome page.

Known trigger (calamares/calamares#2271): a JFS filesystem on the target disk. Other common
triggers: a flaky USB stick, a failing disk, stale LVM metadata, or a device with many partitions.

### First thing to try: `calamares-debug`

The live ISO ships a diagnostic wrapper (menu: *Calamares Diagnostics*, or run `sudo
calamares-debug` in a terminal). Instead of the wall of Qt noise that `calamares -d` produces
(and which looks identical whether it is working or hung), it:

1. **Probes every disk with a 5s timeout** and names the exact device that stalls the scan
   (Calamares itself just waits forever, with no error at all);
2. runs `calamares -d -D8` with output captured to `/root/calamares-debug-*.log` and kills it
   after 180s if hung;
3. cross-checks the calamares build for the Gentoo livecd modules and `settings.conf` against
   the module configs, so a missing config file is caught before calamares fails cryptically;
4. prints the last log lines plus a plain-English explanation of the common failure modes
   (including the gentoo `downloadstage3` / `gentoopkg` / `dracut_gentoo` / `stagechoose`
   tracebacks).

```sh
sudo calamares-debug             # full run: probe, run calamares, explain
sudo calamares-debug --probe     # just the disk probe (fast, no GUI)
sudo calamares-debug --log FILE  # explain an existing log instead of running
```

Workarounds for the probe hang:
- Clear/unmount the offending filesystem first (e.g. with GParted: `mkfs` or delete the partition),
  then re-run calamares.
- Try a different USB port / different drive; remove the live USB from the probe by booting it
  from a drive that is also the target, or disconnect non-essential disks.
- `defaultPartitionTableType` is now set to `gpt` in `partition.conf` (silences the
  "Partition-module setting *defaultPartitionTableType* is unset" warning in session.log).

### Portage: calamares pinned to 3.4.2 + the Gentoo livecd modules

`app-admin/calamares` is pinned to **3.4.2** so the schemas the configs above target cannot
silently drift:

- `config/stages/package.accept_keywords/stage4` and `.../calamares`: `=app-admin/calamares-3.4.2*`
  (only 3.4.2 revisions are keyword-accepted).
- `config/stages/package.mask/stage4`: `=app-admin/calamares-3.3.14-r1` (old config target) and
  `>=app-admin/calamares-3.4.3` (blocks newer bumps; drop that line to upgrade on purpose).
- `config/stages/package.use/calamares`: `app-admin/calamares livecd` - this applies the Gentoo
  livecd patch (TableFlipper9/gentoo-patches-3.4.2b), adding the gentoo installer modules
  `downloadstage3`, `gentoopkg`, `dracut_gentoo`, `stagechoose` plus the `calamares-pkexec`
  launcher, and pulls in `app-portage/gemato` for stage3 PGP verification. The default
  `settings.conf` does *not* use those modules (this build installs from the bundled squashfs via
  `unpackfs`), but they are available, and `calamares-debug` understands them.

### Symptom: the ISO stops at a text login prompt instead of LightDM/XFCE

LightDM 1.32 (the Gentoo `x11-misc/lightdm` we install) defaults
`logind-check-graphical` to `true`: it waits until elogind reports the seat as
graphical before it starts the X server. elogind only reports a seat as
graphical when a DRM/KMS device exists. The live ISO has no `nvidia-drivers`
(`VIDEO_CARDS` in `config/stages/make.conf` leaves `nvidia` out), and
`root_overlay/etc/modprobe.d/` blacklists `nouveau`. Nouveau is kept out of the
build on purpose: `nouveau` and `nvk` are not in `VIDEO_CARDS` either. On a
machine whose GPU has no kernel KMS driver that leaves no DRM device at all, so
LightDM waits forever and all you see is the tty1 `login:` prompt from inittab.

Fixed in `root_overlay/etc/lightdm/lightdm.conf`: it sets
`logind-check-graphical=false` in `[LightDM]`, so LightDM starts X without
waiting for logind. This is also what the Gentoo `lightdm` ebuild tells NVIDIA
users to set. On such cards X falls back to the `vesa`/`fbdev` drivers, which
stay in `VIDEO_CARDS`.

The `nouveau` kernel module is still shipped inside
`sys-kernel/gentoo-kernel-bin`, but the `blacklist nouveau` lines stop it from
loading. Keeping the module itself out would need a custom kernel config, not
the binary dist-kernel this build uses.

If the console prompt still appears after a rebuild, the LightDM log on the ISO
is `/var/log/lightdm/lightdm.log`; `rc-service display-manager status` and
`ls /sys/class/drm` on the ISO show whether LightDM is running and whether the
GPU exposed a DRM device.

### Config notes (already applied here)

- `root_overlay/etc/calamares/settings.conf` now defines the `instances:` entry for
  `shellprocess@locale` so `locale-gen` actually runs during install.
- `root_overlay/etc/calamares/modules/services-openrc.conf` had a YAML error
  (`mandatory" false` instead of `mandatory: false`) which made the `services-openrc` module fail
  to load; fixed so the listed OpenRC services get enabled on the installed system.
- `root_overlay/etc/calamares/modules/finished.conf` now uses `reboot` instead of
  `systemctl -i reboot` (this build is OpenRC, not systemd).
- `root_overlay/etc/calamares/modules/displaymanager.conf` defaults the desktop environment to XFCE.
- The live desktop launchers in `/home/gentoo/Desktop/` are copies of
  `/usr/share/applications/*.desktop`, not symlinks. `livecd_fsscript.sh` used to
  symlink them, and `chown -R gentoo:users /home/gentoo` follows symlinks: it
  changed the target files' owner and left the desktop shortcuts owned by root,
  so `trust.sh` could not `chmod`/`gio set` them as `gentoo`. The script now
  copies the launchers and uses `chown -hR`.
- `root_overlay/etc/calamares/modules/partition.conf` now uses the `efi:` block (the top-level
  `efiSystemPartition:` alias is deprecated and only printed warnings), sets `luksGeneration`,
  and adds `essentialMounts: ["live-*", "control", "ventoy"]` so the partition step never tries
  to unmount the live system's own squashfs/USB mounts mid-install.
- `root_overlay/etc/calamares/modules/grubcfg.conf` was written for the old C++ grubcfg; on
  calamares 3.4.x/3.3.x (Python grubcfg) the null `defaults:` crashed the module with a cryptic
  traceback during install. Rewritten with the keys 3.4.x actually reads.
- `root_overlay/etc/calamares/modules/keyboard.conf` was a literal `[FILE_DOES_NOT_EXIST]`
  placeholder (invalid YAML -> confusing "failed to parse" warnings); replaced with a real
  config. `hwclock.conf` was the same placeholder; it is replaced by a minimal empty config
  (the module takes no keys, but a missing file makes calamares print "No config file for
  hwclock").
- `root_overlay/etc/calamares/modules/removeuser.conf` started with a leading space
  (` username: gentoo`), which is invalid YAML; fixed.
- `root_overlay/etc/calamares/modules/locale.conf` had `geoipUrl`/`geoipStyle` keys that the
  3.4.x locale module ignores; replaced with the proper `geoip:` documentation (GeoIP stays
  disabled).
- Removed dead Arch/systemd leftovers (`before.conf`, `shellprocess-first.conf`, `initcpio.conf`,
  `initcpiocfg.conf`, `modules/settings.conf`, `packages.bak.conf`, `unpackfs1.conf`,
  `unpackfs2.conf`, `postcfg.conf`, `ucode.conf`, `software.yaml.save*`, `drivers.yaml`,
  `net_drivers.conf`, `net_software.conf`, `software.yaml`, `luks.conf`,
  `windowexpander.conf`) and the corrupted `etc/calamares/launch.sh` (it was a saved GitHub HTML
  page, and nothing referenced it). `packages.conf`, `license.conf` and `shellprocess-base.conf`
  are also unreferenced by `settings.conf` but were kept (they reference existing files/values).
- New `calamares-debug` diagnostic tool ships in `root_overlay/usr/local/bin/` (plus a
  "Calamares Diagnostics" desktop entry) - see the troubleshooting section above.

### Timeshift (pre-configured backup/restore)

`app-backup/timeshift` (GURU, `~amd64`) is part of the live image, so it is present on the
installed system too.

- `root_overlay/etc/timeshift/timeshift.json` ships the defaults used by both the live session and
  the installed system: RSYNC mode (no BTRFS subvolume assumptions), `do_first_run: false` so the
  setup wizard never appears, daily/weekly/monthly schedules (5/3/2 kept), and `/home`, `/root`,
  caches, logs, `/var/db/repos`, `/usr/src` and the virtual filesystems excluded.
- The one value that cannot be baked in is the backup device: Timeshift stores snapshots under
  `/timeshift` on a selected filesystem. The Calamares `shellprocess` instance
  `timeshift-setup` runs `root_overlay/usr/local/bin/stormg-timeshift-setup` in the target
  chroot after `services-openrc`; it reads the `UUID=` source of `/` from the target `/etc/fstab`
  and writes it into `backup_device_uuid`. Re-run it by hand after moving `/` to another device.
- `config/stages/package.use/timeshift` turns on `x11-libs/xapp`'s `vala` and `introspection`
  flags: Timeshift's GURU ebuild depends on `xapp[vala]`, xapp-3.x defaults both flags off, and
  its `REQUIRED_USE` only allows `vala` together with `introspection`.
- `services-openrc.conf` enables `cronie` (the `virtual/cron` default provider) because
  Timeshift's schedule is driven by cron.
- The first boot of an installed system runs the one-shot OpenRC service
  `timeshift-initial-snapshot` (`root_overlay/etc/init.d/timeshift-initial-snapshot` ->
  `usr/local/bin/stormg-timeshift-baseline`). It creates one `Initial StormG snapshot` baseline,
  but only when no snapshot exists yet *and* `df` shows enough free space for the included files
  plus 10% and 1 GiB headroom; otherwise it records the reason and does nothing. The snapshot runs
  in the background so the first boot is not blocked, and the outcome lives in
  `/var/lib/timeshift-initial-snapshot.state` (delete that file to re-arm) and
  `/var/log/timeshift-initial-snapshot.log`.

### Building the ISO (anywhere): `autocatalyst.sh`

The two `*.spec` files bake in a build-host path (`/home/bennji/Desktop/catalyst_stormg/…`).
`autocatalyst.sh` de-hardcodes that: it copies the specs into `./build/`, swaps the baked-in
prefix for the real repo location, **obtains a current gentoo tree** (plus `guru` and
`steam-overlay`) — so it does *not* depend on the stale bundled snapshot — then installs
`catalyst` + host packages, fetches a stage3, builds the snapshot, and runs livecd-stage1 then
livecd-stage2.

The bundled `overlay/` tree is gitignored, so a clean checkout (docker image, GitHub Actions
runner) has no `overlay/var/db/repos/*` to copy. In that case the script runs `emerge --sync`
(falling back to `emerge-webrsync` when `rsync` is unavailable or blocked) to create
`/var/db/repos/gentoo`, copies that synced tree into `$DATA_DIR/repos/gentoo`, and shallow-clones
`guru` / `steam-overlay` from GitHub.

`$DATA_DIR` holds everything big and disposable: the imported trees and their git objects,
catalyst's `storedir` and the distfiles cache. It defaults to `$WORKDIR`,
but to `/var/tmp/stormg-data` inside a container — a bind-mounted workspace (Docker Desktop on
Windows/macOS) manages only a few hundred small files per *minute*, so importing the 134k-file
portage tree there takes ~4 hours. Only the finished ISO is copied back into `$WORKDIR`.

**Resuming after a failure:** just run the same command again. The script reuses the
already-downloaded stage3 tarball, re-imports the synced tree *in place* (keeping its git
history, so an unchanged tree keeps the same treeish), and catalyst's own autoresume picks its
chroots back up in `storedir` instead of restarting from stage1. For that to work `DATA_DIR` must
survive between runs, which the named `stormg-data` volume in the container command below does.
Delete it with `docker volume rm stormg-data` to force a clean rebuild.

Catalyst keys a build off `version_stamp`, so the chroot lives in
`storedir/tmp/livecd-stage1-amd64-stormg-<MM-DD-YYYY>`. Resuming the next day with a freshly
stamped date would therefore create a *new* chroot and re-emerge all 600+ packages from scratch.
`autocatalyst.sh` avoids that: unless `BUILD_DATE` is set, it adopts the stamp of the newest
unfinished build — a stage1 chroot without its tarball, or a stage1 tarball whose stage2 never
finished (catalyst only removes a stage2's autoresume directory when that build completes) — so a
re-run days later resumes the same chroots (the ISO keeps that original date; remove the chroots
or set `BUILD_DATE` to start a fresh one). Stamps are compared as dates, not by directory mtime:
resuming an older chroot touches it, and mtime order would then point at the wrong build.
`--only stage2` (or `--only=stage2`) resumes just the second half; it still installs catalyst and
bind-mounts the `DATA_DIR` storedir/distfiles, so it works in a fresh container too.

A stage1 that already produced its tarball is **not** built again: a plain
`docker compose run --rm build` goes straight to stage2, because emerging the 600+ livecd packages
again would cost hours and stage2 only consumes that tarball. `--rebuild-stage1` (or `--only
stage1`, or a fresh `BUILD_DATE`) forces it, and skipping stage1 also skips the gentoo-tree sync so
the specs keep naming the snapshot the finished stage1 was built from.

`config/stages/make.conf` deliberately lists every `VIDEO_CARDS` value **except `nvidia`**.
`VIDEO_CARDS="*"` also enables `video_cards_nvidia`, which makes `x11-base/xorg-drivers` depend on
`x11-drivers/nvidia-drivers` — and that ebuild builds kernel modules, so it dies in the stage1
chroot with `Kernel not configured; no .config found in /usr/src/linux` (the ISO ships a prebuilt
binary kernel the modules could never match anyway). A `"* -nvidia"` entry is not possible:
portage rejects `-` in `USE_EXPAND` variables (`Invalid '-' operator in non-incremental variable`).
Nouveau, `xf86-video-*` and the Mesa drivers stay enabled, so NVIDIA cards still boot on the ISO.

The live kernel comes from `sys-kernel/gentoo-kernel-bin`, not `sys-kernel/gentoo-kernel`. With
`boot/kernel/gentoo/distkernel: yes`, catalyst's `kmerge.sh` reads `boot/kernel/gentoo/sources` as
the kernel *package* and runs dracut on the `bzImage` that package installs; the default
(`sys-kernel/gentoo-kernel`) compiles the whole kernel from source instead (over three hours for
this machine). `config/stages/package.use/gentoo-kernel-bin` pins `-initramfs`, the same flag
kmerge forces, so the stage2 merge of the already-installed kernel is a no-op — re-installing the
same kernel version makes `installkernel` rename `/boot/vmlinuz-*` to `*.old`, after which
catalyst's `mv vmlinuz-* /boot/gentoo` fails (silently: the livecd controller runs without
`set -e`) and the ISO's grub entries point at a kernel that is not there.

catalyst's dist-kernel path also passes a literal `vmlinux*` to the tar that packs
`/tmp/kerncache/<kernel>-kernel-initrd-<stamp>.tar.bz2`, and a binary dist-kernel installs no
`vmlinux`. The build then prints `tar: vmlinux*: Cannot stat: No such file or directory` and
`tar: Exiting with failure status due to previous errors`, and tar exits 1 — but the archive is
still written and `extract_kernels` uses it, so this is noise rather than a failure. `autocatalyst.sh`
patches the installed `kmerge.sh` (idempotently, after installing catalyst) to pass the glob only
when it matches, so the log stays clean.

```sh
chmod +x autocatalyst.sh
sudo ./autocatalyst.sh                 # stage1 + stage2, all defaults
sudo ./autocatalyst.sh --only stage2   # resume from an existing stage1
sudo ./autocatalyst.sh --dry-run       # print the exact commands without running them
sudo ./autocatalyst.sh --stage3 URL    # pin a specific stage3; else latest desktop-openrc is auto-detected
./autocatalyst.sh                      # re-runs: reuses an already-downloaded stage3 tarball
```

Options / env overrides:
- `--only stage1` / `--only stage2` — run just one half of the build (both spellings work).
- `--rebuild-stage1` — rebuild stage1 even though its tarball already exists (see above).
- `--stage3 <url>` / `STAGE3_URL` — pin the stage3 tarball (auto-detects latest otherwise).
- `--snapshot <ref>` — pin the gentoo treeish for the snapshot (default: fresh `HEAD` after sync).
- `BUILD_DATE=MM-DD-YYYY` — pin the date stamped into `version_stamp`, the stage1
  `source_subpath`, `livecd/iso` and `livecd/volid`. Default: the stamp of the newest unfinished
  build, else today; set it explicitly to force a new build date.
- `-j <jobs>` / `CATALYST_JOBS` — make jobs (default `nproc`).
- `--keep` — don't regenerate `$WORKDIR/catalyst.conf` before stage2.
- `REPO_DIR`, `WORKDIR` — override where the repo and the build live.
- `DATA_DIR` — where the bulky, disposable build data lives (trees, `storedir`, distfiles).
  Default: `WORKDIR`, or `/var/tmp/stormg-data` inside a container.

**Why it works on a live GUI ISO:** catalyst is Gentoo-only (it drives `emerge` + a stage3
chroot), but a system booted from the live GUI ISO is already Gentoo, so this script runs
directly there — it just needs the repo checkout + internet to fetch the stage3 tarball.

**Building on other distros (Arch/Ubuntu/…):** a *native* catalyst build outside Gentoo is not
possible. The supported route is to run this script inside a Gentoo container — same tooling
Gentoo Release Engineering uses:

```sh
# Ubuntu/Debian/Arch/Fedora — any box with Docker (or Podman):
#  1. official stage3 image provides a Gentoo rootfs
#  2. bind-mount this repo inside it
#  3. keep the bulk build data in a named volume, so a failed run resumes
docker run -it --rm --privileged \
  --name stormg-build \
  -v "$PWD":/build-stormg \
  -v stormg-data:/var/tmp/stormg-data \
  -e REPO_DIR=/build-stormg \
  -e DATA_DIR=/var/tmp/stormg-data \
  -w /build-stormg \
  gentoo/stage3:amd64-openrc \
  bash ./autocatalyst.sh
```

PowerShell (Docker Desktop on Windows) — note the colon is **inside** the quotes:

```powershell
docker run -it --rm --privileged `
  --name stormg-build `
  -v "${PWD}:/build-stormg" `
  -v stormg-data:/var/tmp/stormg-data `
  -e REPO_DIR=/build-stormg `
  -e DATA_DIR=/var/tmp/stormg-data `
  -w /build-stormg `
  gentoo/stage3:amd64-openrc `
  bash ./autocatalyst.sh
```

cmd.exe:

```bat
docker run -it --rm --privileged --name stormg-build ^
  -v "%CD%:/build-stormg" ^
  -v stormg-data:/var/tmp/stormg-data ^
  -e REPO_DIR=/build-stormg ^
  -e DATA_DIR=/var/tmp/stormg-data ^
  -w /build-stormg ^
  gentoo/stage3:amd64-openrc ^
  bash ./autocatalyst.sh
```

Re-run the exact same command to resume. Once stage1 has finished you can jump straight to
stage2 (and keep editing the specs) by appending `--only stage2`, and `--dry-run` prints the
planned catalyst invocations without touching the volume. If a previous container was left
behind, `docker rm -f stormg-build` frees the name.

**Simplest, and immune to shell quoting:** the repo ships a [compose.yaml](compose.yaml), so the
`-v` path is resolved by Compose instead of by your shell:

```sh
docker compose run --rm build              # stage1 + stage2 (or resume)
docker compose run --rm build --only stage2
docker compose run --rm build --dry-run
```

The build data lives in the Compose-managed `stormg-data` volume (shown as
`<project>_stormg-data`); `docker compose down -v` throws it away for a clean rebuild.

> `docker: invalid reference format` from a Windows shell means the `-v` colon landed outside the
> quotes: `-v "$PWD":/build-stormg` is split by PowerShell into two arguments (`C:\...\repo` and
> `:/build-stormg`), and Docker reads the stray one as the image name. Use
> `-v "${PWD}:/build-stormg"` (PowerShell) or `-v "%CD%:/build-stormg"` (cmd.exe). Likewise the
> trailing `\` in the bash block is not a continuation in PowerShell/cmd — use the blocks above.

(For Podman: same command with `podman` and add `--userns=keep-id` / `--privileged` as needed;
running needs `--privileged` so catalyst can mount the stage3 chroot.) The image does not need a
pre-synced portage tree or `git` — the script syncs the tree and installs both itself. The ISO
lands in `build/StormG_xfce_<MM-DD-YYYY>.iso`; because the workspace is bind-mounted, the file
survives the container (so GitHub Actions can upload it as an artifact). Set `DATA_DIR` to override
where the disposable bulk data goes. The date is autodetected
at build time (name comes from `livecd/iso` in `livegui-stage2.spec`, which `autocatalyst.sh`
stamps with the current date).

**GitHub Actions:** `.github/workflows/build-iso.yml` runs the same container and uploads the ISO
from `build/`. GitHub-hosted runners are limited to 6 hours (and 4 cores / limited disk), which a
full live GUI ISO can exceed; the workflow exposes `runs_on`, `timeout_minutes` and
`catalyst_args` inputs (Actions → Run workflow) so it can target a larger or self-hosted runner.
`DATA_DIR` points at `.stormg-data` in the workspace and is saved with `actions/cache`, so a
re-run restores the synced tree, distfiles, bumped stage3 and catalyst chroots and resumes instead
of starting over (a cache save over GitHub's 10 GB limit only warns; the build still ran).

### GPU applet (XFCE panel chip, AMD + NVIDIA)

A bar chip that reports the discrete GPU and gives one menu for the usual
laptop-GPU tasks, on machines that render with the Intel iGPU and offload to an
AMD or NVIDIA dGPU. It is the XFCE counterpart of the Hyprland/Quickshell bar
chip that the same author ships elsewhere; both call the same `gpu-switch.sh`.

| Path | Installed to | What it is |
|---|---|---|
| `root_overlay/etc/skel/.local/bin/gpu-chip.sh` | `~/.local/bin/` | genmon output: `<txt>GPU 48°C</txt>` (just `GPU` while the dGPU is parked), a tooltip with vendor, sensors, VRAM and the desktop renderer, and the click target |
| `root_overlay/etc/skel/.local/bin/gpu-switch.sh` | `~/.local/bin/` | the menu: *Run App on <dGPU>*, *Switch Primary GPU to Intel (Battery)*, *Switch Primary GPU to <dGPU> (Performance)*, *Check Active GPUs*; also the verbs `run CMD…`, `status`, `intel`, `amd`, `nvidia`, `config` |
| `root_overlay/usr/local/bin/install-gpu-chip.sh` | `/usr/local/bin/` | wires the chip + `SUPER+G` into an *existing* user (root, idempotent, `--check` to report only) |

Both scripts detect the card themselves: `0x10de` = NVIDIA (values from
`nvidia-smi`, falling back to sysfs when the driver or the daemon is absent) and
`0x1002` = AMD (`amdgpu` sysfs). Offload uses `__NV_PRIME_RENDER_OFFLOAD=1
__GLX_VENDOR_LIBRARY_NAME=nvidia` on NVIDIA and `DRI_PRIME=1` on AMD.

New users get the chip through `/etc/skel`: `xfce4-panel.xml` carries it as
panel item 14 (between the separators and the clock) and
`xfce4-keyboard-shortcuts.xml` binds `SUPER+G`. `livegui-stage1.spec` pulls in
`xfce-extra/xfce4-genmon-plugin` (the widget) and `xfce-extra/xfce4-notifyd`
(without a notification daemon, `notify-send` fails silently and the switch
feedback falls back to a popup window).

Notes worth knowing before editing the XFCE config:

- **Switching the primary GPU needs a re-login.** Under X11 the primary is
  `Option "PrimaryGPU"` in `/etc/X11/xorg.conf.d/20-gpu-primary.conf`, read by
  Xorg at startup; the script writes it with `sudo -n` and tells the user. On
  NVIDIA the kernel also needs `nvidia_drm.modeset=1` for PRIME to take over.
- **Do not patch `xfce4-panel.xml` under a running session.** `xfce4-panel`
  rewrites the file from memory on exit and `xfconfd` caches the channel, so
  edits made that way are silently reverted. Set the values with
  `xfconf-query` while the panel is stopped (that is what the installer does);
  the skel copy is for fresh home directories, where nothing is running yet.
- genmon 4.x stores `command`, `update-period`, `use-label` (lowercase) and
  writes its defaults over anything it does not recognise.

### Known remaining work
- `overlay/` is gitignored, so it is not part of a fresh clone. `autocatalyst.sh` handles that by
  syncing a portage tree (`emerge --sync`, falling back to `emerge-webrsync`) when
  `overlay/var/db/repos/gentoo` is absent, then copying the synced tree into `$DATA_DIR/repos`.
  The `snapshot_treeish` in the `*.spec` files is autodetected: the committed specs say `HEAD`,
  and `autocatalyst.sh` rewrites the line to the synced gentoo tree HEAD (or `--snapshot <ref>`)
  before building. Note: `profile: default/linux/amd64/23.0/desktop` must still exist in that tree
  (23.0 profiles are still shipped, but this is the thing to re-check on a future sync).
- Catalyst builds the ISO's loader images with `grub-mkrescue` **inside the livecd chroot**, so
  that chroot's `sys-boot/grub` must be built for both `pc` and `efi-64`
  (`config/stages/package.use/vim`). With only `grub_platforms_efi-32`, `/usr/lib/grub` holds just
  `i386-efi`, so `grub-mkrescue` has neither an `i386-pc` core image for BIOS/CSM nor an
  `x86_64-efi` image for 64-bit UEFI. `targets/support/create-iso.sh` does not check
  `grub-mkrescue`'s exit status, so the build still "succeeds" and leaves an ISO with no loader a
  normal machine can use.
- The ISO boot theme is the repository-local `cdtar/grub-theme-natural-gentoo-remastered.tar.bz2`.
  `autocatalyst.sh` copies it into `build/cdtar/` and points the generated spec at that absolute
  path, so Catalyst's early cdtar lookup does not depend on the checkout path. The theme directory
  inside the tarball is named `gentoo_frosted`, because Catalyst 4.2.0 writes a hardcoded
  `set theme=/boot/grub/themes/gentoo_frosted/theme.txt` into the ISO's `grub.cfg`; a tarball
  shipping any other directory name leaves `grub.cfg` pointing at a theme that is not on the disc.
  The spec must not set `livecd/grub_theme`: 4.2.0 does not list that key among livecd-stage2's
  valid values, and stage2 stops with `argument "livecd/grub_theme" not recognized`. Catalyst
  master accepts the key, but only to override that same default path, so omitting it works on both.
- Pre-existing modified `overlay/var/db/repos/gentoo/dev-python/*/Manifest` files are from the stale
  bundled snapshot — not our edits; leave them alone.
- The committed `*.spec` still contain the hardcoded `/home/bennji/...` prefix by design; the
  build-time fix lives in `autocatalyst.sh`.
