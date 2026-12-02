# Stage 04 handover fixes and Vivado signoff

- **Author:** Baginda Mi'raj Williamsyah (WiComAI Lab, Kookmin University)
- **Organization:** WiComAI Lab, Kookmin University & ETRI
- **Target:** Dual ALINX AXKU062, xcku060-ffva1156-2-i
- **Implementation reference:** v2.9-K29-GOLDEN

## RTL disposition

- Reassembly stores the byte remainder beside the terminal flag and data. The same-address bypass and both elastic entries carry it through a stall or replay. The egress packet CDC packs the remainder into two high count bits of the 17-bit descriptor. The ingress descriptor retains the full word count. The formatter emits TERM on lanes 0–3 and the epoch ledger records each qualified terminal once.
- The ingress normalizer presents START on lane 0, including raw compact-gap frames with START on another lane. The parser requires a contiguous data prefix, a legal TERM and idle suffix, and at least 64 L2 bytes. Its abort discards the hardware guard descriptor. The direct simulation path rolls back the uncommitted segmenter suffix. The hardware guard remains 512 words, including two preamble words.
- RX expiry gives a verified DATA commit priority over a mature timer on the arrival edge. The pending-expiry and expected-head claim bits keep that head stable until the word-zero write transfers ownership to the RAM slot. The most recent skipped TXFN is retained for immediate stale-ACK classification. Older tags follow the existing modular-age policy. No full-width comparison feeds the same-cycle head increment.
- The CRC-verified MGMT history insertion decision controls extraction. A dedicated MGMT pipeline stage aligns the first beat to that decision. Replays keep their peer ACK.
- Three asynchronous event FIFOs carry registered RX, TX and Ethernet observations into the 100 MHz domain. Ordered boundaries freeze the counters into a VIO shadow bank. Overflow and timeout status qualify the result. Constraints bound first-stage data crossings and waive recovery checks only at the new asynchronous reset synchronizers. RS correction activity requires a separate validated observation point.

## Verification results

The portable RX comparison passed 18/18. Icarus and XSim verified the guarded Mod-4 sweep through 2,040 bytes and the malformed dispositions. The native Verilog-2001 bench delivered 64, 65, 66, 67, 1,518 and 2,000-byte frames, with all four TERM lanes, zero forwarded malformed prefixes and six clean egress credits. [Verification matrix](VERIFICATION_AND_STRESS_TEST_REPORT.md)

Both simulators carried 1,000 optical records with 250 of each frame type. The gearbox accepted 779,250 data words and observed 24,352 scheduled pauses and zero unexpected bubbles. The linked and isolated RS symbol sweeps reported zero correction failures and zero silent corruption across the tested placements.

The expiry test exercised four phase cases. A competing verified commit moved expiry from cycle 2,304 to the first quiet edge at 2,305. The extended run drained 17,172 words across 36 DATA records and ended with zero valid or receiving slots. With the sink stalled, all 16 receive slots filled and subsequently reclaimed in order. The MGMT test delivered 64 extractions and acknowledged both duplicate tags. The RJ45 test accepted all seven compact-gap cases and dropped both fault prefixes. The VIO bench used vendor XPM models to check the legacy page, upper slice, snapshot freeze, clear and stopped-clock timeout.

| Unaligned duplex direction | UDP offered | Verified received | Original DATA | Injected failures | Replays |
| --- | ---: | ---: | ---: | ---: | ---: |
| Gio to Luqman | 1,024 | 1,024 | 1,194 | 59 | 59 |
| Luqman to Gio | 1,024 | 1,024 | 1,194 | 60 | 60 |

The full-board XSim run delivered all 1,024 unaligned datagrams in each direction through two complete `SDAOISL10Gto10G_top` instances connected at the vendor GTH serial boundary. Each transmitter masked one coded payload word every twentieth optical frame. Each direction recorded 179 masked frames among 3,596 completed frames. The checkers verified the lab addresses, sequence, exact payload length and Ethernet FCS and observed zero extra deliveries after the final drain. The board model uses `SIM_MODE=1` and elaborates the same indexed OOW selector as the selected RTL. A separate clean serial run passed 24/24 each way. A diagnostic that enabled the full legacy mask every twentieth frame stalled at seven deliveries per direction before the run was stopped.

The table records the separate hardware-mode protocol fixture. Both Icarus and XSim used post-FEC DATA corruption and live reverse-header feedback. Its scoreboard checks MAC/IP addresses, exact UDP payload, XGMII length and Ethernet FCS on every frame. The RS sweep injects symbol errors before decode and verifies CRC disposition.

## Capacity at the retained product limit

The Linux socket.sendto() test captured 44 Ethernet frames of 1,518 bytes and one frame of 433 bytes from a 65,507-byte UDP payload using a private MTU-1500 veth pair. The RTL produced 45/45 valid frames with 67,225 exactly compared L2 bytes in both pacing profiles. The isolated segmentation path exercised 9,018 and 9,728 bytes. The 16,380-byte target reached the 4,080-word TX admission watermark without a complete descriptor, and the RX probe stalled at 3,969 stored words.

| L2 frame size (bytes) | Consecutive unpaced packets before first drop | Unpaced L2 bytes before first drop | Sustained verified L2 rate (Gbps) | Sustained verified UDP goodput (Gbps) |
| ---: | ---: | ---: | ---: | ---: |
| 68 | 159 | 10,812 | 0.218158 | 0.070581 |
| 560 | 73 | 40,880 | 1.796599 | 1.649021 |
| 1,512 | 48 | 72,576 | 4.850818 | 4.703240 |
| 1,518 | 48 | 72,864 | 4.870067 | 4.722490 |
| 1,900 | 49 XSim / 52 Icarus | 93,100 XSim / 98,800 Icarus | 6.095605 | 5.948027 |
| 2,040 | 25 | 51,000 | 3.272377 | 3.198588 |

Each sustained profile ran for 128 packets and used the fixture's optical service schedule. At 1,900 bytes per frame, the largest observed unpaced prefix was 93,100 bytes in XSim and 98,800 bytes in Icarus. The different first-drop edges reflect the source and buffering phase in each run. The same frame size gave the highest sustained verified rate in the sweep, at 6.095605 Gbps L2 and 5.948027 Gbps UDP. The MTU-1500 profile reached 4.722490 Gbps UDP. The theoretical optical payload ceiling is 6.121270 Gbps.

## Vivado 2025.2 implementation

**Routed timing PASS. Programming files generated under a time-limited PCS/PMA IP license.** Vivado 2025.2 synthesized the staged Verilog and regenerated the project IP from source inputs. The selected RTL factors the expiry request ahead of the timer's ownership checks. The selected flow used Explore placement and all seven K29 hooks. It retained the ingress BRAM at RAMB36_X4Y28 and the scoped telemetry CDC constraints. The K29 finisher reached +0.004 ns on round three.

| Metric | First candidate | Before final K29 refinement | Final implementation |
| --- | ---: | ---: | ---: |
| WNS | −0.286 ns | −0.030 ns | +0.004 ns |
| TNS | −54.720 ns | −0.235 ns | 0.000 ns |
| WHS | +0.004 ns | +0.004 ns | +0.004 ns |
| THS | 0.000 ns | 0.000 ns | 0.000 ns |
| Failing setup endpoints | 667 of 143,913 | 17 of 143,989 | 0 of 143,992 |
| Failing hold endpoints | 0 of 143,480 | 0 of 143,556 | 0 of 143,559 |
| Failing pulse-width endpoints | 0 of 45,594 | 0 of 45,596 | 0 of 45,597 |
| CLB LUT use | 22.28% | 22.29% | 22.29% |
| Block RAM use | 6.34% | 6.34% | 6.34% |

Vivado routed all 96,306 routable nets and completed bitstream generation with zero routing or DRC errors. The timing check found zero unconstrained internal endpoints. The final CDC report retains the full diagnostic classifications. For the new measurement path, the request and overflow flags use two-register synchronizers. Vivado reports clock-enable warnings on the XPM FIFO storage and reset fan-out warnings where the 100 MHz master reset asynchronously asserts the RX and TX reset synchronizers. Each synchronizer releases reset in its source clock domain.

Vivado reported `Eth_10G_PCS_PMA_RX_TX` (ten_gig_eth_pcs_pma 6.0 Rev. 32) with a `design_linking` license and warned that the core can stop functioning after its evaluation interval. The supplied `.bit` and `.ltx` are the timing-closed evaluation pair. For production deployment, make a full entitlement available, regenerate the Ethernet IP output products, then repeat implementation, timing and hash checks. [Vivado IP license status](stage04_physical/ip_core_license_status.txt) · [AMD IP status guide](https://docs.amd.com/r/en-US/ug896-vivado-ip/Reporting-IP-Status)

[Final routed timing and resource reports](stage04_physical/) · [Programming artifact digests](stage04_physical/programming_artifacts.sha256)

[ETRI lab procedure and VIO map](ETRI_HANDOVER_USER_GUIDE.md)
