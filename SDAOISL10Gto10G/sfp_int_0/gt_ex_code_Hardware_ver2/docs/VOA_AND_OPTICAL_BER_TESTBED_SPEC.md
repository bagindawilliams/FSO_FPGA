# Optical Channel Attenuation (VOA), Link Budget, and Hardware BER/ARQ Testbed Specification

- **Organization:** WiComAI Lab, Kookmin University & ETRI
- **Project:** 10G-to-10G LEO Optical Inter-Satellite Link Modem (`SDA OISL v2.1.2` + `IEEE 802.3 10GBASE-R`)
- **Author:** Baginda Mi'raj Williamsyah (WiComAI Lab, Kookmin University)
- **Target Hardware:** Dual ALINX AXKU062 (`AMD Xilinx Kintex UltraScale xcku060-ffva1156-2-i`)
- **Document ID:** `DOC-ETRI-OISL-VOA-SPEC-v1.0`
- **Last Updated:** `2026-11-27`

---

## 1. Purpose & Scope

This specification defines the physical optical testbed inventory, optical link budget, manual Variable Optical Attenuator (VOA) calibration procedure, four-zone physical-to-protocol operating regimes, and FPGA hardware telemetry counter requirements for experimental Bit Error Rate (`BER`), Frame Error Rate (`FER`), Reed-Solomon Forward Error Correction (`RS-FEC`), and Selective-Repeat Hybrid ARQ (`SR H-ARQ`) characterization.

This document serves two operational roles:
1. **Laboratory Hardware Reference:** Guides deterministic VOA calibration and safe optical power handling on the dual-board `PC1 (Gio) <-> FPGA1 <-> FPGA2 <-> PC2 (Luqman)` bench.
2. **RTL Verification & Stage 03/04 Mandate:** Defines exact attenuation-induced error/loss profiles for `STAGE_03` (`L07` optical brownout/LOS recovery) and specifies the non-intrusive 32-bit telemetry counters to be exposed in `STAGE_04` without perturbing the `322.265625 MHz` (`WNS = +0.003 ns`) timing closure.

---

## 2. Laboratory Optical & Transceiver Inventory

### 2.1 Active Purchased Testbed Components (`1310 nm` Short/Medium-Haul Baseline)

| Item # | Equipment / Component | Brand / Model | Interface & Key Optical Parameters | Role in Dual-FPGA OISL Testbed |
| :---: | :--- | :--- | :--- | :--- |
| **A1** | SFP+ 10GBASE-LR Transceiver (Host NICs) | **Intel** `E10GSFPLR` | `1310 nm`, Duplex `LC/PC`, SMF, `10.3125 Gbps` | Installed in PC1 (Gio) & PC2 (Luqman) Intel X520-DA2 (`82599ES`) NICs |
| **A2** | SFP+ 10G LR Transceiver (FPGA Optical Link) | **NEXTU** `NEXT-SFP10G-LR` | `1310 nm`, Duplex `LC/PC`, SMF (`10 km` class) | Installed in AXKU062 FPGA 1 & FPGA 2 GTH optical cages (`322.265625 MHz`) |
| **A3** | Single-Mode Patch Cords (`OS2`) | **NEXTU** `NKFP92ELLLSM003` | `OS2` `9/125 um` SMF, Duplex `LC-LC`, `3 m` | Interconnects `PC1 <-> FPGA1`, `FPGA1 <-> FPGA2`, and `FPGA2 <-> PC2` |
| **A4** | **Manual Variable Optical Attenuator (VOA)** | **Fiberpia** (`0.9–1.0 m` In-Line) | Single-Mode (`1260–1650 nm`), `LC/PC`, multi-turn screw | Controlled forward-path channel loss injection for `RS-FEC` & `SR H-ARQ` testing |
| **A5** | Optical Connector / Adapter Contact Cleaner | **IN Network** | Dry-cloth / one-click ferrule cleaner (`1.25 mm` / `2.5 mm`) | Mandatory ferrule cleaning prior to every VOA / OPM calibration run |
| **A6** | Visual Fault Locator (VFL) | **Fiberpia** | `650 nm` visible red laser | Fiber continuity, macro-bend, and TX-to-RX polarity verification |
| **A7–A8** | Hybrid Optical Adapters | **V-Link** | `FC(M)-LC(F)` & `SC(M)-FC(F)` SMF | Adapts `FC/PC` & `SC` test instruments to `LC/PC` patch cords |
| **A9** | **Dual Optical Power Meter (OPM)** | **Fiberpia** (6-Wavelength) | Calibrated wavelengths incl. `1310 nm`, `1490 nm`, `1550 nm` (`SC`/`LC`) | Ground-truth measurement of `P_TX` (`dBm`), `P_RX` (`dBm`), and VOA insertion loss (`dB`) |
| **A10** | `FC-LC` Patch Cord (`1 m`) | **V-Link** | Single-Mode `FC/PC` to `LC/PC`, `1 m` | Connects `FC/PC` light source / adapters to `LC` path |
| **A11** | **Stabilized Optical Light Source (OLS)** | **Fiberpia** | Triple wavelength: `1310 nm / 1490 nm / 1550 nm`, `FC/PC` | Standalone offline calibration of VOA attenuation curve (`dB` vs. screw turns) |

### 2.2 Long-Haul Expansion Components (`1550 nm` ER Experiment)

| Item # | Equipment / Component | Brand / Model | Interface & Key Optical Parameters | Safety & Operational Note |
| :---: | :--- | :--- | :--- | :--- |
| **B1** | SFP+ 10GBASE-ER Transceiver (`40 km`) | **HILINK** `10G-ER-1550` | `1550 nm` EML laser, Duplex `LC`, SMF (`40 km`) | High launch power (`0` to `+4.0 dBm`), APD/PIN overload typically `-1.0 dBm` |
| **B2** | Fixed Single-Mode Optical Attenuator (`5 dB`) | **NETmate** `NM-LUPC05` | `LC/UPC`, Single-Mode, `5 dB` fixed pad | **Mandatory RX protection**; combine with VOA (`>= 8–10 dB` total) for short `3 m` ER tests |

---

## 3. Fiberpia Manual In-Line VOA Technical Specifications

The **Fiberpia Single-Mode Manual VOA (`0.9–1.0 m` `LC/PC` patch-cord type)** operates via a precision multi-turn mechanical blocking/air-gap screw across a `9/125 um` `OS2` single-mode fiber core:

| Parameter | Specification / Practical Lab Value | Engineering Implication |
| :--- | :--- | :--- |
| **Operating Wavelength Window** | `1260 nm – 1650 nm` (covers both `1310 nm` LR and `1550 nm` ER) | Single VOA supports both current `NEXT-SFP10G-LR` and future `HILINK 1550 nm ER` |
| **Minimum Insertion Loss (Fully Open)** | `0.8 dB – 1.5 dB` (typical `~1.2 dB` incl. `LC/PC` mated pair) | Baseline link loss even at `0` turns is `~1.2 dB` |
| **Dynamic Attenuation Range** | **`~1.5 dB` to `>= 55–60 dB`** continuous | Exceeds required `13–18 dB` (`1310 nm` LR) and `22–28 dB` (`1550 nm` ER) error thresholds |
| **Adjustment Resolution (Manual Screw)** | `~0.1 dB – 0.2 dB` per fine fractional turn (`1/8` turn near cliff) | Sufficient to resolve the narrow `~1.5 dB` FEC-to-ARQ waterfall region if pre-calibrated |
| **Mechanical Backlash / Hysteresis** | `0.2 dB – 0.4 dB` between CW and CCW rotation | **Always approach target attenuation monotonically from low loss -> high loss (CW)** |
| **Return Loss (`LC/PC`)** | `>= 45–50 dB` | Prevents laser reflection instability on DFB `1310 nm` transmitters |
| **Maximum Safe Optical Input Power** | `+20 dBm` (`100 mW`) | Completely safe for `+4 dBm` ER and `0 dBm` LR transceivers |

> **CRITICAL HARDWARE PROTECTION RULE (`1550 nm` ER Transceivers):**
> Never connect `HILINK 10GBASE-ER (40 km)` transceivers back-to-back over a `3 m` patch cord without pre-verified attenuation! Always pre-set the VOA to **`>= 10 dB`** using the Fiberpia OLS (`1550 nm`) + Fiberpia OPM **before** plugging the fiber into the receiving SFP+ RX port to prevent receiver photodiode saturation or permanent damage.

---

## 4. Optical Link Budget & Four Operating Regimes (`NEXT-SFP10G-LR` @ `1310 nm`)

### 4.1 Transceiver Optical Power Envelope (`NEXT-SFP10G-LR` & `Intel E10GSFPLR`)
- **Launch Power ($P_{\text{TX}}$):** `-6.0 dBm` (min) to `-0.5 dBm` (max); typical lab bench output $\approx \mathbf{-2.0\text{ dBm}}$ (`-3.5` to `-1.5 dBm`).
- **Receiver Overload ($P_{\text{RX,max}}$):** `+0.5 dBm` (safe at `0 dB` extra attenuation for `10GBASE-LR`).
- **OMA Sensitivity ($P_{\text{RX,sens}}$ @ $\text{BER} = 10^{-12}$):** `-14.4 dBm` guaranteed worst-case; typical room-temperature silicon cliff occurs between **`-15.0 dBm` and `-17.5 dBm`**.
- **LOS Assert / De-Assert Window:** Typically asserts `sfp_loss_in = 1` around `-18 dBm` to `-24 dBm` (with `~1–2 dB` electrical hysteresis).

### 4.2 Asymmetric Topology for Controlled Hardware ARQ Testing (MANDATORY)
To isolate forward-channel data corruption from reverse-channel `ACK/NAK` loss:
- **Forward Optical Path (Attenuated):** `FPGA 1 (Gio) SFP+ TX` $\longrightarrow$ **`Fiberpia VOA`** $\longrightarrow$ `FPGA 2 (Luqman) SFP+ RX`.
- **Reverse Optical Path (Unattenuated Clean Return):** `FPGA 2 (Luqman) SFP+ TX` $\longrightarrow$ **`Direct 3 m OS2 Patch Cord`** $\longrightarrow$ `FPGA 1 (Gio) SFP+ RX`.
  *(Guarantees `100%` error-free delivery of reverse OISL header `ACK_VALID / ACK / RXFN` frames so `TRACKER_DEPTH = 4` slot release and `NAK`-triggered retransmissions operate deterministically).*

### 4.3 The Four Physical-to-Protocol Operating Zones Across VOA Sweep

Assuming a typical measured $P_{\text{TX}} = -2.0\text{ dBm}$:

| Zone | VOA Total Loss ($\text{dB}$) | Approx. $P_{\text{RX}}$ ($\text{dBm}$) | Raw Pre-FEC Channel BER | Expected FPGA Internal Behavior (`RS-FEC`, `CRC`, `SR-ARQ`) | Expected PC2 (Luqman) UDP Delivery |
| :---: | :---: | :---: | :---: | :--- | :--- |
| **Zone 1: Clean Link** | `1.2 – 12.0 dB` | `-3.2` to `-14.0` | $< 10^{-12}$ | `RS(32,16)` & `8x RS(255,239)` report `0` corrected symbols; `NAK = 0`; `RETX = 0`. | **`100.0%` Delivered** (`0` loss, full `4.70 Gbps` max UDP goodput) |
| **Zone 2: Pure `RS-FEC` + `LPC` Regime** | `12.5 – 14.2 dB` | `-14.5` to `-16.2` | $10^{-9} \to 2\times 10^{-4}$ ($\le 8$ bad sym/lane) | Thousands of raw optical bit errors occur per second, **100% corrected** by `RS(255,239)` (`t=8` sym/lane) + 8-way interleaver + `LPC(24,16)`. Post-FEC `CRC-32` passes (`NAK = 0`, `ARQ` idle). | **`100.0%` Delivered** (`0` loss, **zero** latency/goodput penalty) |
| **Zone 3: `SR H-ARQ` Active "Knee" Zone** | **`14.3 – 15.8 dB`** *(Fine `1/8`-turn)* | **`-16.3` to `-17.8`** | $5\times 10^{-4} \to 2\times 10^{-3}$ ($> 8$ bad sym/lane bursts) | Some codewords exceed `t = 8` symbols -> `RS` uncorrectable / `FSO CRC-32` fails -> FPGA 2 transmits **`NAK`** -> FPGA 1 executes **`S_EXEC_RETX`** (`<= ARQ_MAX_RETX = 5`) -> RX reorder buffer releases packets in sequence! | **`100.0%` Delivered** (Saved by Hardware ARQ; measurable graceful goodput step-down) |
| **Zone 4: Optical Cliff / `LOS` Outage** | `> 16.5 – 60 dB` | `< -18.5` | $> 5\times 10^{-3}$ or dark fiber | Frames fail `> 5` retries (clean slot expiry) or `rx_blk_lock` / `rx_pre_lock` drops / `sfp_loss_in = 1` (`fso_full_up = 0`). Upon opening VOA back to Zone 1–2, `gen_hw_supervisor` **must auto-recover** to `fso_full_up = 1` without manual re-programming. | Traffic pauses during outage; **resumes cleanly** when VOA re-opens |

---

## 5. Deterministic VOA Calibration Protocol (Before Connecting FPGA RX)

Because the transition from **Zone 1 -> Zone 2 -> Zone 3 -> Zone 4** spans only **`~2.0 dB` (`-15.0` to `-17.0 dBm`)**, calibrate the screw position offline before running live UDP traffic:

1. **Ferrule Inspection & Cleaning:** Clean both `LC/PC` ends of the VOA, the `3 m` patch cord, and the OPM adapter using the **IN Network Contact Cleaner (A5)**.
2. **Baseline Launch Power ($P_{\text{TX}}$):** Connect `FPGA 1 SFP+ TX` -> `3 m Patch Cord` -> `Fiberpia OPM` (`1310 nm` mode). Record steady-state $P_{\text{TX,ref}}$ (`dBm`).
3. **Screw Zero-Reference:** Insert the **Fiberpia VOA** inline (`FPGA 1 SFP+ TX` -> `VOA` -> `OPM`). Rotate the screw counter-clockwise (open) until OPM reading plateaus at maximum power ($P_{\text{open}} \approx P_{\text{TX,ref}} - 1.2\text{ dB}$). Place a fine alignment mark on the screw head (`Turn 0.0`).
4. **Monotonic Lookup Table Mapping:** Rotate **clockwise only** (increasing attenuation):
   - Coarse region (`-3 dBm` down to `-13 dBm`): log `dBm` every `1.0` full turn.
   - **Critical Waterfall Region (`-13.5 dBm` down to `-18.5 dBm`):** log `dBm` every **`1/8` turn (`45 deg`)**! If you overshoot a target `dBm`, back off `2` full turns counter-clockwise and approach clockwise again to eliminate mechanical backlash.
5. *(Optional Live Power Split)*: If a passive `90:10` single-mode `LC/UPC` tap coupler is added later, connect `90%` to `FPGA 2 RX` and `10%` (`-10 dB` offset calibrated) to `Fiberpia OPM` for simultaneous real-time `dBm` + `BER` logging.

---

## 6. Verification & RTL Telemetry Requirements for `STAGE_03` and `STAGE_04`

### 6.1 `STAGE_03` Simulation Requirement (`L07` VOA Sweep & Deep-Fade Recovery)
In `STAGE_03_GNSS_PKTEXPERT_RJ45_CDC`, Layer `L07` (`tb_L07_cdc_skew_voa_los_recovery.sv`) MUST model a realistic **4-Zone VOA Sweep** on an active stream:
- `Zone 1` (`0` errors) $\rightarrow$ `Zone 2` (`<= 8` symbol errors/lane, `0` NAKs) $\rightarrow$ `Zone 3` (`> 8` symbol errors on selected frames triggering real `NAK` + `RETX` recovery) $\rightarrow$ `Zone 4` (`sfp_loss_in = 1` / loss of preamble lock for `>= 200` frames) $\rightarrow$ return to `Zone 1`, asserting automatic `gen_hw_supervisor` relock (`fso_full_up == 1`) and clean continuation of subsequent Ethernet packets with **zero FSM deadlock**.

### 6.2 `STAGE_04` Non-Intrusive Hardware BER / FER / ARQ Telemetry Requirement
Audit finding from `STAGE_00`: `SDAOISL10Gto10G_top.v` lines `1107–1151` currently packs only **6-bit modulo-64** local `NAK` and `ACK` counters into `vio_arq_crc_snapshot[11:0]`, which wrap in `< 160 us` at `401.026 kHz` frame rate and cannot quantify `Pre-FEC BER` or `FER` during VOA sweeps.

In `STAGE_04` (only if `100%` timing-safe via pipelined slow-domain `100 MHz` shadow registers and **without regenerating `.xci` VIO IP cores** if avoidable, or via spare VIO control page muxing):
1. Maintain saturating or snapshot-frozen **32-bit counters** (with synchronous `clear` & `freeze/latch` control so all counters sample the exact same measurement window $\Delta T$):
   - `cnt_rx_total_frames_32` — Total OISL frames received (denominator: $\text{Total Coded Bits} = N_{\text{frames}} \times 24,936$).
   - `cnt_rx_rs_corrected_sym_32` / `cnt_rx_fec_fixed_frames_32` — Quantifies **Zone 2 Pre-FEC Symbol/Bit Error Rate** even when `Packet Loss = 0%`!
   - `cnt_rx_crc_fail_nak_32` — Total uncorrectable frames rejected by `CRC-16` / `FSO CRC-32` (`FER` numerator in **Zone 3**).
   - `cnt_tx_retx_frames_32` — Total `SR H-ARQ` retransmitted frames launched (`S_EXEC_RETX` proof in **Zone 3**).
   - `cnt_eth_egress_good_pkts_32` — Total clean Ethernet frames emitted after the `Mod-4` `/T/` fix (matches `fso_udp_certifier.py` RX count on PC2).
2. **Strict Timing Rule:** Any event pulse from `rx0_clk` (`322.266 MHz`) or `tx0_clk` (`322.266 MHz`) MUST be registered locally with **zero combinational cone** on the critical ARQ path (`u_arq_rx_reorder` / `u_arq_tx_controller`) and accumulated slowly or safely so `WNS >= +0.000 ns` (`0` failing endpoints) is preserved.