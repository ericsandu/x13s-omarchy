# X13s (SC8280XP) iris hardware encoder: silent hard reset, attempts and findings

Canonical copy. Fleet agents read a mirror in hermes-shared `knowledge/x13s-iris-encoder-research.md`; update both. The decode-only packaging is in [`video/`](../video/README.md).

Status (2026-12-10): **parked.** Hardware video **decode** works and is the supported state. Hardware **encode**
hard-resets the laptop every time the encode engine runs its first job. Nothing tried on the kernel side prevents it.
Production stays decode-only: `qcom-iris-va-dkms` 0.1-1 (module srcversion `164CEB8358054A84EBFD8E4`) and
`qcom-va-driver` 1.2.0.r3392309-2 (encoder discovery only with `IRIS_VAAPI_ENCODE=1`).

## 1. Symptom

- Any path that makes the iris encoder run a job resets the whole SoC in under a second: ffmpeg `h264_vaapi`,
  `v4l2-ctl` on the encoder node, and a minimal V4L2 program. VA-API is not needed to trigger it.
- There is no panic, no oops and no kernel log line. A network log stream (journalctl -kf over SSH plus a 1 s heartbeat)
  stops dead. The persistent journal loses its last 40-60 s. Afterwards the BIOS splash is sometimes glitched.
- Reset count on 2026-12-10: three before the bisect (08:40, 08:57, 13:12 CET) and eight during it (table in section 5).
  The s2idle power-offs that day are unrelated and were classified separately (they end in `Starting System Suspend`).
- Decode (H.264, HEVC, VP9) through the same driver, firmware and power path is bit-exact and stable.

## 2. Hardware and software

- SoC SC8280XP. The video core is IRIS2 / VPU 2.0, the same family as SM8250 and SC7280 (4 VPP pipes, one codec core).
  It is driven by the iris platform data `sm8250_data` (compatible `qcom,sc8280xp-iris`, `qcom,sm8250-venus`). There is no
  separate encoder power domain or clock.
- Firmware `qcom/sc8280xp/LENOVO/21BX/qcvss8280.mbn`: HFI **gen1**, `video-firmware.1.1`, production-signed for Lenovo
  (QMC Attestation Root CA 4). The newer Windows-driver build (r14600.1, Nov 2025) is still gen1.
- Kernel `linux-omarchy` 7.3.6-47 (vanilla v7.3.6 + Omarchy iris patches, omarchy-pkgs commit `ffcda51f70`).
- Live DT: power domains venus, vcodec0, mx, mmcx; `iommus = <&apps_smmu 0x2a00 0x400>`; OPPs 240/338/366/444/533/560 MHz.
- Spec (Qualcomm 8cx Gen 3 brief): encode up to 4K60 in H.264 High, HEVC Main and HEVC Main10.
- Venus firmware caps for IRIS2 (`venus/hfi_platform_v6.c`):
  - size 128-8192, MBPS 7,833,600
  - bitrate up to 220 Mbps (H.264) and 160 Mbps (HEVC)
  - B-frames 0-1; RC OFF/CBR/VBR, no CQ
  - inputs NV12, NV12_UBWC, TP10_UBWC, P010
- The gen1 encoder in iris 7.3.6 (`iris_hfi_gen1.c` `inst_fw_cap_sm8250_enc`):
  - bitrate 32k-160M, BITRATE_MODE VBR or CBR only
  - **no BITRATE_PEAK and no I/P/B QP controls**, so VA-API CQP and peak bitrate cannot work
  - input NV12/QC08C only, so no P010 or 10-bit
  - B_FRAME is declared 0-3 while the firmware allows 0-1
  - stride is aligned to 128, height to 32

## 3. Method

- One reset-risk step per boot. The owner saves his work and gives a go before each one.
- Before each risky step a capture runs on another machine: `journalctl -kf -o short-monotonic` plus a heartbeat line
  every second (uptime, iris `runtime_status`, load). Each line is stamped with the receiver's clock, so the last heartbeat brackets the
  reset time.
- After each step: `journalctl --list-boots` to confirm a reset, and a check of how the previous boot ended.
- Every kernel module built for a test is gated by a base check: vanilla + Omarchy patches must rebuild to code identical
  to the stock module (objdump md5) before the test patches go on top. Modules were loaded with `insmod` (`swap-iris.sh patched`),
  so a reboot always brings back the packaged module.
- SSH to the laptop goes through one ControlMaster (ufw allows 6 connections per 30 s). The agent has no sudo; the owner runs every
  root step.

## 4. The staged probe (`enc-stage`)

`enc-stage.c` (kept on the test machine in `~/x13s/iris-va/encode-attempts/enc-stage/`, not in this repo), run as `enc-stage <encoder node> <stage> [nv12 file]`. Each stage is cumulative and
logs every ioctl with CLOCK_BOOTTIME. After its last call it holds 15 s, then closes and waits 10 s.

| Stage | Adds | What iris sends to the firmware (7.3.6 source) | Result |
|---|---|---|---|
| 1 | open, QUERYCAP, S_FMT capture H.264, S_FMT output NV12 1280x720, S_SELECTION | open = runtime resume + core init; S_FMT sends nothing | safe |
| 2 | REQBUFS both queues, QUERYBUF, mmap | `session_open` (HFI SESSION_INIT) on the first queue_setup | safe |
| 3 | STREAMON output | set_properties, BUF_ARP persist buffer, internal buffers, session_start(input) | safe |
| 4 | STREAMON capture | the same for the output side | safe |
| 5 | QBUF all capture buffers | FTB | safe |
| 6 | QBUF one raw frame, poll 5 s | first clock/ICC vote for the session, then ETB: the engine executes | **reset** |

The driver reports the output format as 1280x736 (height aligned to 32), stride 1280, sizeimage 1413120.

## 5. Tests, in order (2026-12-10, times CET)

| # | Test | Module (srcversion) | Result | Boots (old -> new) |
|---|---|---|---|---|
| 1 | Baseline: `v4l2-ctl` 720p NV12 -> H.264, 1 frame, no VA | DKMS 0101+0102 (`164CEB83`) | reset <1-2 s after the encoder started | f65fcbd6 -> f96c4dab 15:22:46 |
| 2 | ARP_OFF after firmware boot (0103-late) + 1 s VA decode check + same encode | `6C8E8CE5` | decode ok; encode reset | f96c4dab -> 826b9e39 15:35:31 |
| 3 | 0103-late + `power/control=on` (no runtime power collapse) | `6C8E8CE5` | reset | 826b9e39 -> 6228150c 15:44:46 |
| 4 | ARP_OFF before CTRL_INIT, the venus order (0103-early) | `8010C4A3` | reset | 6228150c -> fb27e547 15:55:12 |
| 5 | enc-stage stages 1-6 | DKMS (`164CEB83`) | stages 1-5 safe; stage 6 reset right after the ETB QBUF returned | fb27e547 -> 4376c08c 16:03:09 |
| 6 | Diag A (0104): log the clock and bandwidth and hold 3 s between the clock change and the ETB | `9FDB07BA` | 487 MHz requested (533 MHz OPP), 416000 kbps; survived the 3 s hold; reset after the ETB | 4376c08c -> a0a41d69 16:11:48 |
| 7 | Diag B: same with `venc_max_freq=338000000` | `9FDB07BA` | 338 MHz confirmed; survived the hold; reset after the ETB | a0a41d69 -> a730f90a 16:23:13 |
| 8 | Diag 0105: read back CPU_CS_VCICMD (no ETB) | `750C8CE0` | no reset; VCICMD 0x0 -> 0x1 at every firmware boot or resume, still 0x1 at encoder STREAMON | a730f90a, no reset |
| 9 | DT: add SMMU SID 0x2a07 (`iommus = <.. 0x2a00 0x400>, <.. 0x2a07 0x400>`) via a boot hook; VA decode check + stage 6 | DKMS (`164CEB83`) | decode ok; reset at stage 6 (timing only, output lost) | 1fe5ce7b -> b3762c97 16:49:40 |

Test 9 lost the per-ioctl lines because the probe's output went through `| grep`, which buffers. The ETB attribution comes from
timing and test 5. Whether arm-smmu actually programmed an SMR for 0x2a07 was not checked (needs root debugfs). The hook was
removed afterwards (`/etc/boot/hooks/pre.d/32-x13s-iris-sid`, boot images rebuilt).

## 6. Ruled out

| Suspect | Evidence |
|---|---|
| VA-API driver, missing controls, CQP/PEAK, P010 probe | bare V4L2 resets (tests 1, 5); missing controls return EINVAL before any HFI; iris substitutes NV12 for the P010 probe |
| Opening the encoder / firmware boot | `v4l2-ctl --list-devices` opens every node without reset; stages 1-5 are safe |
| Session setup (SESSION_INIT, properties, BUF_ARP and internal buffers, START, FTB) | stages 2-5 safe; every ioctl returned ok, so the firmware acked |
| ARP left on (CPU_CS_VCICMD 0xa0020 = ARP_OFF, the SM7325 fix) | both placements reset (tests 2, 4); the read-back shows the write sticks (test 8) |
| Runtime power collapse between jobs | test 3 |
| Encoder clock / voltage (OPP) | the change itself survives 3 s; the engine resets at 533 MHz and at 338 MHz (tests 6, 7) |
| CP ranges / IOVA window | iris cp 0/0x25800000/0x1000000/0x24800000 and dma_mask 0xe0000000 match the kona/waipio downstream pools; v7.3.6 already reserves IOVA 0..0x25800000 |
| Missing non-secure pixel SID 0x2a07 (as a flat second iommus entry) | test 9 (SMR not verified) |
| HFI gen2 firmware as a way around it | the only image (`qcom/vpu/vpu20_p4_gen2_s6.mbn`) is test-signed (unfused SoCs only) and needs a 0x700000 carveout against the X13s's 0x500000 |

Remaining explanation: the secure side (TZ/XPU) kills the SoC when the encode engine first accesses something. Neither the driver
nor the DT changes tried above remove that access. The engine-level PSHOLD reset matches the SM7325 report (section 8), but its fix does not
carry over.

## 7. Side findings

- **Clock vote:** the encoder has no clock or ICC vote until the first raw frame is queued (`iris_scale_clocks` skips instances
  with `max_input_data_size == 0`). vpu2 `calc_freq` then adds `fps * data_size * 8 * 10 / 7` as if the input were a bitstream,
  so a raw 720p NV12 frame asks for about 487 MHz (533 MHz OPP). It is harmless here but wrong for encode. Worth reporting upstream.
- `sm8250_data` has only `bw_tbl_dec`; the encoder uses the decode bandwidth table.
- **Firmware power-up:** at every runtime resume `iris_vpu_power_on` votes ICC INT_MAX and restores `core->power.clk_freq`. A fresh boot
  runs at max OPP.
- **VCICMD:** CPU_CS_VCICMD is cleared on every power collapse, so ARP_OFF has to be written on every resume.
- **Node numbering:** after `rmmod`/`insmod` the V4L2 nodes can renumber (the encoder became /dev/video3, the decoder /dev/video1). Resolve the
  encoder via `/dev/v4l/by-path/platform-aa00000.video-codec-video-index1` and check the card name.
- **Stock module location:** once the DKMS module is installed, the stock module is in
  `/var/lib/dkms/qcom-iris-va/original_module/<krel>/aarch64/`, not under `kernel/`. `prepare-iris-src.sh` falls back to it;
  the DKMS `build.sh` does not yet, so a DKMS rebuild for an already-installed kernel fails closed and keeps the module in place.
- **Firmware SMMU fault:** `arm-smmu ... iova=0x0 ... cbfrsynra=0x2a00, cb=6` is logged at every firmware boot, decode included. It is harmless.

## 8. Sources and upstream status

- SM7325 report and fix (unconditional ARP_OFF in venus `venus_firmware_cfg`; the reporter confirmed it "fixes encode completely" on
  2026-07-21): https://lore-kernel.gnuweeb.org/linux-media/CADRRrN12FvS3v3c3on69XLErB9i8ih=LgJOGaKhYYT7KrZKe2g@mail.gmail.com/T/
- Upstream ARP hook for AR50LT: "media: iris: add vpu op hook to disable ARP buffer", v9 08/19 ("ARP needs to be disabled so firmware
  can configure the ARP internal buffer as non-secure for encoder usage"):
  https://patchew.org/linux/20260731-iris-ar50lt-v9-0-d71a782001c0@oss.qualcomm.com/
- venus order: `venus/core.c` v7.3.6 calls `venus_firmware_cfg()` after `venus_boot()` and before `hfi_core_resume()`.
- SID 0x2a07: Xilin Wu, "arm64: dts: qcom: sc8280xp: add missing Iris IOMMU SID", 2026-10-30, with a TZ log
  (`NSGFSYNR1=0x2a072a07 ... TZBSP_ERR_FATAL_SMMU_FAULT`) and Konrad Dybcio's stream description (0x2a00 = video non-protected
  stream, 0x2a07 = video non-protected pixel stream): https://lore-kernel.gnuweeb.org/all/20261030-sc8280xp-iris-iommu-v1-1-1e3fb8562b3d@radxa.com/
- HFI gen2 on VPU2: Xilin Wu, "media: iris: Support HFI Gen2 on VPU2 4-pipe platforms" v2, 2026-09-15 (decode tested on
  the unfused Radxa Dragon Q8B); linux-firmware commit ecb81e72f4b8 (`qcom/vpu/vpu20_p4_gen2_s6.mbn`, test-signed).
- iris encoder series (Dikshita Agarwal, v2 2025-08-13): tested on SM8250/SM8550 at 720p NV12 only (RB5, Qualcomm-signed TZ).
  SC8280XP iris support (Baryshkov, v7 2026-05-15) was tested with decode only.
- Steev Klimaszewski tested that series on an X13s (decode). He reported an SMMU fault plus `sys error`, and said the older venus
  SC8280XP patches "would cause the machine to hard reset".
- Gen1 encoder fixes in flight: Baryshkov, 2026-12-05, "media: iris: give the gen1 encoder the visible frame size".
- There is no verified public report of working HW encode on any SC8280XP (X13s, Windows Dev Kit 2023, other 8cx Gen3). The
  altacus/x13s-linux README claims venus encode works, without logs.

## 9. If encode is picked up again

- Start from the stock module and `enc-stage` stage 5 (proven safe). Stage 6 is the only reset step.
- Candidates not tried:
  - SMMU context-bank split (non-pixel 0x2a00 with iommu-ranges `<0x25800000 0xba800000>`, pixel 0x2a07 in its own subnode).
    It needs Vikash Garodia's subnode/iommu-ranges series, which does not cover VPU2 yet.
  - Verifying that the 0x2a07 SMR was programmed.
  - A Lenovo-signed gen2 image if one ever ships.
  - Asking on linux-arm-msm with this table.
- Never use VA CQP, BITRATE_PEAK or P010/10-bit input on gen1. Pipe the probe output straight to the log, never through `grep`.
- Material on the X13s: `~/x13s/iris-va/encode-attempts/` (patches 0103-early/late, 0104/0105 diagnostics, their builds,
  `enc-stage`, the SID hook, prepare logs, and under `swizzin/` the capture script, patch generators, run logs and kernel-log captures).