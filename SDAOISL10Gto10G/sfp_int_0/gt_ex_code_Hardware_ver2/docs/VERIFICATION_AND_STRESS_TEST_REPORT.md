# 15-layer stress test and ETRI hardware readiness

- **Author:** Baginda Mi'raj Williamsyah (WiComAI Lab, Kookmin University)
- **Organization:** WiComAI Lab, Kookmin University & ETRI
- **Golden reference:** v2.9-K29-GOLDEN
- **Candidate branch:** fix/etri-handover-verified

| Layer | Exercised scope | Stage 04 result |
| --- | --- | --- |
| L01 | Ethernet framing, preamble and IPG | PASS. Twenty-four consecutive offered frames arrived intact. Runt, FE and idle truncation produced zero egress commits. |
| L02 | Mixed optical cadence, seed and AXI stability | PASS. Icarus and XSim each generated 1,000 records, 250 per class. The gearbox accepted 779,250 data words and observed 24,352 scheduled pauses with zero unexpected bubbles. |
| L03 | RS, LPC, scrambler and CRC | PASS. All weights 0–8 per lane recovered bit-exactly at three placements. Zero silent corruptions were observed in trials at weights 9–16. LPC recovered 125 directed flips. |
| L04 | TXFN rollover | PASS. Four wrap-region tags produced NAKs, with 63 recoverable frames delivered in order. The K29 page and word-zero look-aheads were checked. |
| L05 | Retry exhaustion, reservation and slot reuse | PASS. Six failed attempts retired the permanent hole. RX wrote and ACKed the expected head at offsets −2, −1 and 0. The stale +1 offer generated zero RAM writes and zero ACKs. All 36 recovery frames drained with no retained slots. A blocked sink filled all 16 RX slots, then drained them in order. |
| L06 | Direct and peer feedback modes | PASS. Direct loopback delivered 64/64. Both duplex protocol nodes carried ACK/NAK in reverse headers. The clean serial profile delivered 24/24 unaligned frames per direction through two complete GTH-connected board tops. |
| L07 | Clock skew and VOA recovery | PASS. Both 100 ppm polarities delivered 224/224 packets and preserved feedback and gearbox sequences. Both LOS durations relocked and delivered 5/5. |
| L08 | Simulation modes and synthesis definitions | PASS for clean ordered data and hardware compile comparison. The documented simulation-mode abort bypass retains its separate behavior. |
| L09 | PPS arithmetic, TOD carry and MGMT telemetry | PASS in the GNSS reference and hardware-mode protocol fixtures. Both duplicates received ACKs and exactly 64 unique tags reached extraction. The board top's GNSS inputs remain fixed constants. |
| L10 | PacketExpert oversubscription | PASS. Of 320 offered frames, 122 passed all wire checks and 198 dropped at ingress. Recovery delivered 12/12 with no new drops. |
| L11 | RJ45 faults, PCS bounce and compact gaps | PASS. Neither ordered set committed a prefix. All seven 9–15-byte gap cases recovered both packets, including nonzero START lanes. |
| L12 | Intel X520 receiver FCS and Mod-4 TERM placement | PASS. All 16 guarded sizes through 2,040 bytes had exact length, expected TERM lane, zero padding and residue 0x2144DF1C. The native project bench passed with vendor XPM. |
| L13 | Gio and Luqman unaligned full-duplex UDP | PASS. The complete GTH-connected board tops delivered 1,024/1,024 per direction with exact bytes and FCS. Each transmitter masked one coded payload word in 179 of 3,596 optical frames. In the hardware-mode protocol fixture, Icarus and XSim each delivered 1,024/1,024 per direction with 59 and 60 injected DATA failures and matching replays. |
| L14 | UDP certifier localhost and dry run | PASS. Localhost delivered 200/200 with zero payload CRC failures. Seven dry-run datagrams matched the CLI encoding, lengths and destination. |
| L15 | Segmentation, guarded capacity and IPv4 fragmentation | PASS for the declared 2,040-byte product limit and directed overload policy. The isolated watermarks block 16,380-byte reassembly. The captured 45-fragment datagram passed unpaced and paced replay at exact length and FCS. |

The table records simulator evidence and its interface boundaries. Analog optics, live 82599ES acceptance and on-board GNSS measurement remain lab measurements. [Stage 04 timing and verification report](STAGE_04_HANDOVER_FIX_AND_VIVADO_SIGNOFF_REPORT.md) · [Stage 03 baseline](STAGE_03_GNSS_PKTEXPERT_RJ45_CDC_REPORT.md)
