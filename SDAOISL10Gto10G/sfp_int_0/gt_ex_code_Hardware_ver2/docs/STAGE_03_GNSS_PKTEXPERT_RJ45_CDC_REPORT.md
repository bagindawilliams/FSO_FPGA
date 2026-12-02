# Stage 03 — CDC, VOA recovery, GNSS timing and Ethernet fault stress

**Author:** Baginda Mi'raj Williamsyah (WiComAI Lab, Kookmin University)  
**Organization:** WiComAI Lab, Kookmin University & ETRI  
**Baseline:** `v2.9-K29-GOLDEN`  
**Target:** Dual ALINX AXKU062, AMD Xilinx Kintex UltraScale xcku060-ffva1156-2-i

The portable baseline exercises L07–L11 and adds the four RX expiry phase cases to L05. It reproduces three protocol defects relevant to handover. RX can acknowledge the expected DATA frame as expiry takes away its write admission. MGMT duplicates can reach telemetry extraction even when the RX history recognizes them. The XGMII parser can commit a prefix on a copper fault word and recognizes only lane-0 starts in the compact-gap sweep. The ingress guard discarded whole packets under oversubscription, and the measured CDC transfers preserved data, length and feedback ordering.

## L07 — Independent clocks and optical attenuation recovery

The CDC bench drives the production `eth_packet_cdc`, `eth_rx_segment_cdc` and fabric `gth64b66b_tx`. It extracts the complete two-clock local/peer feedback queue body from `sda_encoder.v` to avoid elaborating unrelated FPGA primitives. The harness generates four independently phased clocks at 312.5 MHz, 200.0 MHz and two 322.265625 MHz optical clocks. The TX and RX periods are skewed in opposite directions by nominal 100 ppm, and a second instance reverses all polarities. Simulation time resolution is 1 fs. The scoreboard checks every data word, 14-bit segment length, last bit and feedback tag/ACK bit. It also checks held segment valid/data/length/last under backpressure, gearbox bit reversal, pointer wrap and scheduled 64B/66B pauses.

| Clock polarity | Packets | Packet words checked | Local feedback | Peer feedback | Gearbox words | Scheduled pauses | Final 12-bit gearbox pointer | Lost or slipped |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Ethernet/RX faster, logic/TX slower | 224 | 7,168 | 224 | 224 | 8,400 | 264 | 208 | 0 |
| Ethernet/RX slower, logic/TX faster | 224 | 7,168 | 224 | 224 | 8,400 | 264 | 208 | 0 |

Source pacing limits outstanding packet occupancy to twelve packet lengths so the asynchronous tests isolate ordering from deliberate guard overload. The gearbox write source throttles before its fixture occupancy reaches 1,100 words and checks every non-pause read after the startup reserve. The 8,400 transfers cross two 4,096-word pointer boundaries. Production connects the gearbox clocks to the same `tx0_clk`. The independent-clock bench is a functional sensitivity check and cannot establish silicon CDC safety for a differently clocked instantiation. The portable asynchronous FIFO is a behavioral model of XPM and supplies no metastability or route skew evidence. [sda_encoder.v, lines 170–500](../gt_ex.srcs/sources_1/new/sda_encoder.v#L170) · [gth64b66b_tx.v, lines 147–185](../gt_ex.srcs/sources_1/new/gth64b66b_tx.v#L147)

The VOA subtest uses two protocol cores with `LOOPBACK_ARQ_DIRECT=0`. The simulated forward channel injects deterministic nonzero XOR errors into real K29 RS codewords and replays the decoded header and payload into the receiving deframer. The return optical header stream stays clean during impairment, and retransmission uses the live peer NAK. The bench uses clean record replay when the impairment budget is zero. The supervisor harness executes the locked button, VIO reset-stretch, per-domain reset release, QPLL-owner FSM and link-status logic. The SFP, PCS block-lock, preamble-lock and QPLL inputs are modeled digital levels. The run measures neither received optical power nor BER at a VOA setting. [VOA testbed specification](VOA_AND_OPTICAL_BER_TESTBED_SPEC.md) · [SDAOISL10Gto10G_top.v, lines 740–1,101 and 1,159–1,189](../gt_ex.srcs/sources_1/new/SDAOISL10Gto10G_top.v#L740)

| Zone | Test vector | CRC and ARQ outcome | Strict XGMII delivery |
| --- | --- | --- | ---: |
| 1 | Clean optical records | 0 NAK, 0 RETX | 5/5 |
| 2 | 8 damaged RS symbols in the header, 8 per payload lane on one DATA frame | Entire header and payload corrected bit-exactly, 0 NAK, 0 RETX | 5/5 |
| 3 | 8 damaged header symbols, 9 per payload lane on one DATA frame | Header recovers, 22 decoded payload words differ, 1 local CRC NAK, 1 peer NAK, 1 clean RETX | 5/5 |
| 4 → 1 | 20 µs LOS, block and preamble lock low, one VIO master reset | All domain resets assert, release synchronously and full-up waits for both optical locks | 5/5 after relock |
| 4 → 1 | 498.72 µs LOS, equivalent to 200 nominal optical frame periods | Automatic relock without VIO and delivery of five new packets in the same session | 5/5 after relock |

The outage rows check that optical loss alone leaves the owner QPLL FSM in normal operation and leaves the session-reset outputs released. The VIO case then deliberately starts a new digital session while LOS is active. The test restores RX readiness, then block lock, then preamble lock. The ordered release prevents premature `fso_full_up_100m`. The extended fade preserves the session and the packet sequence resumes where it stopped. The physical CDR, analog lock acquisition and vendor PHY timing remain lab measurements.

## L05/L07 — Expected-head commit at RX expiry

The hardware-mode `deframer` receives CRC-valid headers and complete 1,908-byte DATA payloads. A verified IDLE at `FFFE` sets the expected head to `FFFF`, then verified DATA `0000` queues out of order. The reorder fixture uses holdoff configuration 1, multiplier 1 and retry count 0 to make expiry one optical interval. A calibration run without the head measures the expiry at test cycle 2,304. Each directed case positions the actual `data_commit_valid` edge relative to that calibrated edge and counts real reorder RAM writes for `FFFF`.

| Offset | Commit cycle | Observed expiry | ACK | NAK | `FFFF` RAM words written | `slot_receiving` after replay | Ordered DATA words |
| ---: | ---: | ---: | ---: | ---: | ---: | --- | ---: |
| −2 | 2,302 | Suppressed | 1 | 0 | 477 | `0000` | 954 |
| −1 | 2,303 | 2,304 | 1 | 0 | 1 | `8000` | 477 |
| 0 | 2,304 | 2,304 | 1 | 0 | 0 | `0000` | 477 |
| +1 | 2,305 | 2,304 | 1 | 0 | 0 | `0000` | 477 |

The final 477 words in each row are the queued `0000` frame. At −1, word 0 sets a receiving slot, but the later write predicate rechecks the window against the advanced head. The remaining writes are denied, and the partial slot survives the observed replay interval. At 0 the commit handshake and expiry can both proceed, then the write gate sees an obsolete window. At +1 the CRC-valid tag still elicits a positive ACK without a stored payload. The directed bench checks handover requirements with `STRICT_EXPIRY_RESERVATION=1` and reproduces the frozen K29 behavior with the default. [deframer.v, lines 285–289 and 425–444](../gt_ex.srcs/sources_1/new/deframer.v#L285) · [arq_rx_reorder_ddr4_wrapper.v, lines 1,104–1,151, 1,340–1,355 and 1,915–2,023](../gt_ex.srcs/sources_1/new/arq_rx_reorder_ddr4_wrapper.v#L1104) · [arq_rx_controller.v, lines 797–826](../gt_ex.srcs/sources_1/new/arq_rx_controller.v#L797)

## L08 — Behavioral and synthesis-define comparison

| Comparison | Observed result |
| --- | --- |
| `SIM_MODE=0` versus `SIM_MODE=1`, clean DATA | 477 ordered words per mode, bit-exact with the same final-beat position |
| Abort pulsed at payload word 100 | Hardware mode emitted zero ordered words and no positive head ACK. Simulation mode emitted all 477 words under its abort bypass. |
| Ordinary versus `-DSYNTHESIS`, hardware branch | Identical deterministic L07/L08 scoreboard records, including expiry, VOA and ordered output checks |

The hardware branch registers ingress, retains CRC-verified commit context and evaluates atomic reorder admission. The standalone branch bypasses the ingress and RX2 register boundaries, suppresses the abort input, uses live deframer context and bypasses strict commit-port admission. These intentionally different paths explain latency and abort dispositions. `-DSYNTHESIS` selects binary cached decisions in the reorder in place of simulator unknown-state fallbacks. The comparison covers defined inputs in the listed cases. Placed implementation and Vivado timing signoff are Stage 04 gates. [deframer.v, lines 153–217, 240–289 and 416–471](../gt_ex.srcs/sources_1/new/deframer.v#L153) · [arq_rx_reorder_ddr4_wrapper.v, lines 1,104–1,151](../gt_ex.srcs/sources_1/new/arq_rx_reorder_ddr4_wrapper.v#L1104)

## L09 — GNSS timestamp arithmetic and MGMT ARQ

The framer test drives the external `tx_phy_ts_picosec`, TOD and `mgmt_trigger_1hz` inputs and checks the serialized header after the production receiver's CRC-16/parser path. The framer uses a 41-bit sum to add 2,313,200 ps, subtracts 1,000,000,000,000 ps for carry and increments the 6-bit seconds field modulo 60. [ethernet_fso_framer.v, lines 92, 327–336 and 390–391](../gt_ex.srcs/sources_1/new/ethernet_fso_framer.v#L327) · [header_generator.v, lines 89–98](../gt_ex.srcs/sources_1/new/header_generator.v#L89)

| Input sub-second ps | Input TOD | Transmitted sub-second ps | Transmitted TOD |
| ---: | ---: | ---: | ---: |
| 999,997,686,798 | 59 | 999,999,999,998 | 59 |
| 999,997,686,799 | 59 | 999,999,999,999 | 59 |
| 999,997,686,800 | 59 | 0 | 0 |
| 999,999,999,999 | 58 | 2,313,199 | 59 |

The accumulator is the GNSS-side reference model. It compares integer whole picoseconds and a modulo-33 remainder against an independent 96-bit rational calculation. At 322.265625 MHz, counting only 3,103 ps per cycle would lose 9,765,625 ps per nominal second. The reference adds one ps at each 33rd cycle. The 312.5 MHz reference uses 3,200 ps exactly.

| Epoch | Pulse | Jitter cycles | 322.265625 MHz time in ps | Remainder / 33 | 312.5 MHz time in ps |
| ---: | --- | ---: | ---: | ---: | ---: |
| 1 | Present | −2 | 999,999,993,793 | 31 | 999,999,993,600 |
| 2 | Present | +2 | 2,000,000,006,206 | 2 | 2,000,000,006,400 |
| 3 | Present | 0 | 3,000,000,000,000 | 0 | 3,000,000,000,000 |
| 4 | Held over | 0 | 4,000,000,000,000 | 0 | 4,000,000,000,000 |
| 5 | Held over | 0 | 5,000,000,000,000 | 0 | 5,000,000,000,000 |
| 6 | Held over | 0 | 6,000,000,000,000 | 0 | 6,000,000,000,000 |
| 7 | Reacquired | 0 | 7,000,000,000,000 | 0 | 7,000,000,000,000 |

All rows match the rational reference with zero cumulative arithmetic error. The three missed pulse epochs are accelerated by evaluating elapsed ticks arithmetically. Oscillator drift and an on-board PPS capture circuit are outside these results. The board top currently ties `mgmt_trigger_1hz=0`, `tod_seconds_in=15`, TX seconds to 15 and TX fractional time to zero. The RX and ranging inputs also use literals. [SDAOISL10Gto10G_top.v, lines 515–524](../gt_ex.srcs/sources_1/new/SDAOISL10Gto10G_top.v#L515)

One corrupted MGMT frame yields one local NAK and zero extractions on the bad attempt. Its retransmission restores the original 16-bit TXFN, `FRAME_TYPE=2'b10` and all 478 stored payload words including the CRC. The test interleaves DATA and IDLE with MGMT scheduling, observes two delivered DATA segments and fills all 64 history entries using distinct MGMT tags. Immediate replay and replay of the oldest retained tag both earn a positive ACK and leave the history insertion count unchanged. Both also reach `u_mgmt_extraction`, for 66 extractions from 64 unique tags. The demultiplexer gates the verified payload stream by frame type, while the ARQ history affects its own insertion/sequence-advance path. This directed result refines the interpretation of duplicate suppression in the Stage 00 static audit. `STRICT_MGMT_EXACTLY_ONCE=1` makes the same workload require exactly 64 extractions. [arq_rx_controller.v, lines 471–482 and 798–826](../gt_ex.srcs/sources_1/new/arq_rx_controller.v#L471) · [frame_demultiplexer.v, lines 88–117](../gt_ex.srcs/sources_1/new/frame_demultiplexer.v#L88)

## L10 — PacketExpert-style oversubscription

The source sends one XGMII word per 3.2 ns clock, using 15 idle octets between consecutive aligned frames of mixed sizes. The hardware-guarded chain has the real ingress parser, packet and segment CDCs, segmentation, verified deframer, reassembler and egress formatter. The post-FEC optical payload fixture grants one frame per 2.4936 µs, corresponding to a nominal 6,121.270 Mbps optical payload ceiling before application overhead. Frame lengths include the Ethernet FCS and exclude preamble/SFD. The accepted packet checks cover increasing sequence number, 0x8100 VLAN TPID and tag where applicable, PRBS31 body, exact length, preamble/SFD and reflected `0x2144DF1C` FCS residue.

| Frame bytes | VLAN | Offered | Delivered | Ingress drops |
| ---: | --- | ---: | ---: | ---: |
| 1,512 | Tagged | 54 | 18 | 36 |
| 1,520 | Tagged | 54 | 26 | 28 |
| 68 | Untagged | 53 | 20 | 33 |
| 128 | Untagged | 53 | 19 | 34 |
| 512 | Untagged | 53 | 18 | 35 |
| 1,024 | Untagged | 53 | 21 | 32 |
| **Total** | Mixed | **320** | **122** | **198** |

All 122 emissions passed the per-frame checks. Egress drops, bad FCS, corrupt bytes, torn packets and merged packets were all zero. The 198 missing packet IDs reconcile exactly with ingress guard drops. After traffic returned below the fixture's service rate, the next 12/12 frames were delivered with zero additional drops. Exact acceptance counts depend on the offered mix and buffering phase.

## L11 — Copper ordered sets, lock bounce and compact gaps

| Stimulus | Baseline result |
| --- | --- |
| Local fault `0100009C`, `rxc=0001` | Ordered set outside a packet emitted no Ethernet frame. Mid-packet injection caused the CRC-valid prefix to be forwarded. The next normal packet was intact. |
| Remote fault `0200009C`, `rxc=0001` | Same disposition as local fault. |
| PCS block lock low for 80 cycles | The backend steady-link flag cleared, formatter reset was observed and the first packet offered after steady relock passed. |

The fault vectors deliberately include a valid FCS before the injected ordered set and continue with extra data before an actual `/T/`. That separates control-character classification from raw packet CRC. K29 recognizes start only when the lane-0 byte is `FB` and control is `0001`. During a frame, it interprets the first control word as a termination boundary without requiring code `FD`.

| Idle octets between `/T/` and next `/S/` | Next start lane | Next frame forwarded |
| ---: | ---: | --- |
| 9 | 2 | No |
| 10 | 3 | No |
| 11 | 0 | Yes |
| 12 | 1 | No |
| 13 | 2 | No |
| 14 | 3 | No |
| 15 | 0 | Yes |

The non-lane-0 cases are deliberate byte-packed stress vectors at the parser boundary. Hardware qualification must establish which start lanes the configured PCS presents and where its DIC and width conversion normalize starts. The Stage 04 strict profile checks whole-frame abort on either fault and complete handling of the requested compact-gap interface, at the parser or via input normalization. [xgmii_rx_parser.v, lines 51–98](../gt_ex.srcs/sources_1/new/xgmii_rx_parser.v#L51) · [eth_tx_back_end_top.v, lines 295–318 and 388–441](../gt_ex.srcs/sources_1/new/eth_tx_back_end_top.v#L295)

## Stage 04 surgical RTL fix specification

| Work item | Change and acceptance condition |
| --- | --- |
| Ethernet exact-byte termination and FCS | Carry exact final-byte metadata from the 14-bit reassembly length through packet CDC, packing, held/replayed output and formatter. For one through three valid bytes, place `FD` on the first unused lane and emit control idles afterward. For four, terminate on lane 0 of the next beat. Preserve the incoming FCS and count a clean terminal credit only when the real `/T/` emits. Pass all Mod-4, back-to-back preamble/SFD, FCS residue, minimum IPG and replay/reset cases with `STRICT_ALL_MOD4_PASS=1`. |
| Receive parser and guard | Classify legal start, legal `/T/`, idle, error and Local/Remote Fault explicitly. Validate a contiguous data prefix and a legal control suffix. Runt or malformed/truncated frames must abandon their current packet admission as a unit, even if a prefix carries a valid FCS. Extend abort/discard alongside parser/guard so held words cannot commit a descriptor. Accept compact-gap starts through the selected PCS normalization contract and assert legal wire gap accounting and no merging. Run both Stage 01 malformed cases and `STRICT_RJ45_FAULT_ABORT=1` with lock loss before, between and within packets. |
| RX expiry ownership and feedback | Make CRC-verified expected-head reservation, the expiry decision and positive ACK eligibility coherent at the same edge. Preserve the winning tagged reservation across drain and finalization, even across a 16-bit wrap, and prevent a later moving window from silently cutting off an already-accepted burst. Cancel aborted/uncommitted reservations atomically. Distinguish successfully delivered duplicates from skipped or expired tags when choosing ACK. Run `STRICT_EXPIRY_RESERVATION=1` at all four offsets and check write count, slot reclamation, feedback and delivery under backpressure, wrap, reset and retry exhaustion. |
| MGMT once-only delivery and GNSS | Feed a CRC/age/history-qualified MGMT delivery decision to `u_mgmt_extraction` and hold that decision with the entire verified burst. Keep duplicate ACK behavior and the 64-entry history. Require 64/64 unique telemetry events and zero duplicate extractions under the strict MGMT parameter. Replace board literals only when the verified GNSS PPS/TOD interface is wired. Capture PPS safely across clock domains, carry `3103+1/33` at 322.265625 MHz or 3200 ps at 312.5 MHz, define holdover and phase reconciliation, and recheck the actual transmit latency after implementation. |
| Super-jumbo capacity and overload | Reconcile the 512-word ingress and egress guard policies, 4,080-word initial segment admission, 3,969-word observed reassembly ceiling and the packer word limit as one end-to-end capacity contract. Keep word/descriptor reservation and partial-packet rollback atomic. Require the supported maximum to traverse both hardware guards and exercise the Table 2-18 1,900/1,904-byte knife edges, the nine-frame 16,380-byte target and the 10 Gb/s-to-optical oversubscription sweep. If the product retains a lower bound, expose and verify the actual limit. |
| TX schedule, FEC and interoperability | Preserve TXFN-bound IDLE generation, payload stability under genuine stalls, four tracker credits across sixteen physical addresses and five retries. Reproduce the accelerated Stage 02 asymmetric progress stop with instrumentation before proposing scheduler changes. Complete mixed scheduler-to-PCS pacing and peer-feedback tests with a full board-top model. Resolve payload CRC octet order with the ETRI interoperability reference before changing either endpoint, and keep header CRC, FEC correction/detection and mixed back-to-back traffic in regression. |
| VOA telemetry and recovery | Add saturating or documented modulo 32-bit counts for received optical frames, corrected RS symbols, FEC-fixed frames, CRC failures/NAKs, RETX launches and clean Ethernet completions. Count frame outcomes once at their existing strobes. Reuse a coherent low-rate VIO snapshot/clear handshake or an equivalent register interface. Snapshot and clear per domain before collecting a measurement window, and keep combinational fanout out of the protected timing cones. Confirm Zone 2 counters rise with zero packet loss and Zone 3 counters separate corrected frames from CRC rejection and retry. Verify both optical-only and explicit master-reset recovery. |
| Implementation signoff | Preserve tagged K29 evidence and apply approved fixes on the dedicated Stage 04 branch. Rerun all 15 layers with strict defect checks, then run Vivado simulation and timing. Require WNS ≥ 0.000 ns, TNS = 0.000 ns and zero failing endpoints before handover. Retest the full-duplex Gio/Luqman path with real Mod-4 FCS at the lab NICs. |

## Reproduction and integrity

Run `codex_stress_suite/new_torture_benches/run_stage03.sh` from the workspace. Its `cdc`, `gnss` and `copper` arguments select standalone subsets. The runner uses Icarus Verilog, defaults to a 480-second wall timeout per simulation, sets `+DUMP_WAVES=0`, links repository-relative RS memory files and records transcripts in `codex_stress_suite/logs/`. The extraction helper logs hashes of the copied locked blocks. The uploaded package includes all three new benches, the runner, the extraction helper and both reports. The full archive includes the complete transcripts.

| Evidence | Log in the full archive |
| --- | --- |
| CDC, RX expiry and VOA | `logs/STAGE_03_L07_L08_iverilog.log` |
| Hardware paths with synthesis definitions | `logs/STAGE_03_L07_L08_synthesis_iverilog.log` |
| Exact scoreboard comparison | `logs/STAGE_03_L08_compile_equivalence.log` |
| Locked block source hashes | `logs/STAGE_03_L07_locked_blocks.log` |
| PPS, header carry and MGMT | `logs/STAGE_03_L09_iverilog.log` |
| PacketExpert, faults, PCS bounce and DIC | `logs/STAGE_03_L10_L11_iverilog.log` |
| Protected-tree Git and SHA-256 checks | `logs/STAGE_03_integrity.log` |

Protected-tree Git status and the diff against `v2.9-K29-GOLDEN` are empty. All 160 manifest checks pass. The managed workspace makes the Git index read-only, so the Stage 03 files are present in the worktree and export without a stage commit.
