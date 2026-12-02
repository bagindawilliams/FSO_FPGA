# Stage 02 — Optical FEC, ARQ rollover and full-duplex packet delivery

Author: Baginda Mi'raj Williamsyah (WiComAI Lab, Kookmin University)

**Project** — SDA OISL v2.1.2 10G-to-10G modem, dual ALINX AXKU062  
**Baseline** — `v2.9-K29-GOLDEN`

## Test configuration

The portable runner uses `iverilog -g2012` and bounded `vvp` invocations. Stage 02 benches contain no waveform dump tasks. The wrapper passes `+DUMP_WAVES=0`, and each build obtains relative symlinks for `alpha_value.mem`, `decimal_value.mem` and `error.mem`. The RS model reproduces the two-stage Port B read path expected by the RTL. The Ethernet packet CDC uses a portable equal-width FWFT model. Hardware-specific transceiver primitives and the physical optical/PCS links are beyond this portable fixture.

L02 and L03 exchange deterministic header, payload and codeword records between Icarus tops. This preserves the exact sequence transferred between RTL blocks while giving each clocked stage its own reset. An initial monolithic Icarus setup yielded unknown parity. The isolated codec and the staged transport supply the evidence for the final results. The IDLE, MGMT and header generators, CRC, RS encoder/decoder, scrambler, LPC stages and GTH fabric gearbox use locked K29 modules. The source bench represents DATA payload data and a RETX replay of the same pattern. The separate ARQ bench exercises snapshot-backed retransmission. The byte-symbol faults are applied at the `descrambler → RS decoder` boundary to control their count per lane. LPC bit faults are injected on the 24-bit channel before `lpc_dec`.

L04 and L05 run one hardware-mode protocol node with direct feedback and a controlled loopback channel. L06 and L13 first use direct feedback on a single node, then cross-couple two independent `SIM_MODE=0` protocol nodes at the post-FEC interface. They use the production framer, payload mux, snapshot RAM, deframer, receive controller, reorder buffer, reassembly and Ethernet backend. The dual run selects only the incoming peer's decoded ACK/NAK for local TX tracking. Its local receiver generates feedback that traverses the reverse direction in the actual OISL header. Direct packet input is at the segmenter boundary with size, FCS and contents preserved. This covers the protocol cores and XGMII egress, with full board-top CDC and analog/PCS interoperability remaining separate verification work.

## L02 — Mixed frames, IDLE PRBS and optical output pacing

| Check | Observed |
| --- | --- |
| Scheduled frames | 304 (76 each of DATA, IDLE, MGMT and RETX) |
| Accepted IDLE words checked | 36,252 |
| AXI cycles held by seeded backpressure | 48,550 |
| RS header / payload symbols emitted | 9,728 / 620,160 |
| 24-bit optical beats / unexpected gaps | 315,856 / 0 |
| Corrected LPC channel data-bit inversions | 38 |
| Verified GTH fabric words / scheduled pause cycles | 236,892 / 7,404 |
| Unexpected active gearbox bubbles | 0 |

The scheduled fresh sequence crossed `FFFE → FFFF → 0000 → 0001`. The RETX selection replayed the DATA frame numbered `FFFE` between `0000` and `0001` and kept the outgoing header type set to DATA. Each IDLE PRBS word was compared against a 25-bit `{9'b0, TXFN} + 1` sequence using the `sr[0] ^ sr[3]` recurrence. The scoreboard independently rejected changes to payload valid, last or data while a payload beat was held by a deterministic stall.

The channel corpus packs the 9-byte preamble and 3,108 coded bytes per frame into a contiguous 24-bit test stream. The GTH fabric test repacks those bytes into 32-bit input words and verifies the actual `SIM_MODE=0` elastic reader and output bit reversal. Scheduled 64B/66B pause cycles are a gearbox control operation. The active-word scoreboard checks for underflow between every frame and verifies every output word. This zero-unexpected-bubble result applies to the prefetched corpus and fabric gearbox. It leaves continuous upstream scheduling through the complete board-top TX CDC path open.

## L03 — FEC limits and CRC byte order

The shortened header code contains 32 symbols and produces 16 data bytes. The payload contains 255 symbols in each of eight lanes and produces 239 recovered 64-bit words. Fault ranges start at zero, center on the codeword midpoint, or end at the last position. Each nonzero lane mask applies to all selected positions. An over-limit parity-only or otherwise recoverable vector may yield a valid CRC with bit-exact data. A corrupt decoded vector with an accepted CRC is a silent error and fails the bench.

The linked sweep uses recovered codewords from four staged mixed records, including one record that underwent the LPC data-bit inversion. All **12/12** cases within the correction radius recovered the complete header and payload and passed both CRC checks. All **12** tested beyond-limit cases produced **zero silent errors**. The standalone symbol test repeated the same positions with a separately generated payload and produced the same mismatch counts and CRC outcomes.

| Symbols per lane | Position | Header byte mismatches | Payload 64-bit word mismatches | CRC-16 | FSO CRC-32 |
| --- | --- | --- | --- | --- | --- |
| 0 | Start | 0 | 0 | PASS | PASS |
| 0 | Middle | 0 | 0 | PASS | PASS |
| 0 | End | 0 | 0 | PASS | PASS |
| 1 | Start | 0 | 0 | PASS | PASS |
| 1 | Middle | 0 | 0 | PASS | PASS |
| 1 | End | 0 | 0 | PASS | PASS |
| 4 | Start | 0 | 0 | PASS | PASS |
| 4 | Middle | 0 | 0 | PASS | PASS |
| 4 | End | 0 | 0 | PASS | PASS |
| 8 | Start | 0 | 0 | PASS | PASS |
| 8 | Middle | 0 | 0 | PASS | PASS |
| 8 | End | 0 | 0 | PASS | PASS |
| 9 | Start | 9 | 11 | REJECT | REJECT |
| 9 | Middle | 5 | 11 | REJECT | REJECT |
| 9 | End | 0 | 2 | PASS | REJECT |
| 10 | Start | 10 | 10 | REJECT | REJECT |
| 10 | Middle | 5 | 10 | REJECT | REJECT |
| 10 | End | 0 | 0 | PASS | PASS |
| 12 | Start | 12 | 12 | REJECT | REJECT |
| 12 | Middle | 6 | 12 | REJECT | REJECT |
| 12 | End | 0 | 0 | PASS | PASS |
| 16 | Start | 16 | 18 | REJECT | REJECT |
| 16 | Middle | 8 | 18 | REJECT | REJECT |
| 16 | End | 0 | 2 | PASS | REJECT |

The fixed CRC-32 vector contains 477 32-bit words with a zero initial state, polynomial `0x04C11DB7` and no complement. K29 returned **`0x10F51C37`**, matching the reference that processes each 32-bit word's most-significant octet first. Reversing octets within every word for the Fig. 2-7 comparison returned **`0xFE76B3C7`**. A corresponding interface byte mapping is needed between implementations using the two conventions. The two values use the same logical source words and bitwise polynomial recurrence.

## L04 and L05 — TXFN wrap and controlled storm

| Check | Observed |
| --- | --- |
| Fresh sequence | `FFF4` through `00A9`, one 16-bit rollover |
| Payload-corrupted tags confirmed by local NAK | `FFFE`, `FFFF`, `0000` and `0001` |
| Recoverable Ethernet packets | 63/63 delivered bit-exact in order |
| DATA / non-DATA page-predecode comparisons | 169,538 / 354,195 |
| Word-zero write checks | 63 |
| Concurrent tracker entries / physical slots used | 4 / 16 |
| Final valid TX snapshot / RX reorder slots | 0 / 0 |
| Duplicate feedback | 1 ACK and 1 NAK |
| Retransmissions / single silent channel erasure | 10 / 1 |
| Deliberate persistent loss | TXFN `0039`, original plus five failed retries |
| TX deletion requests / final live tracker entries | 64 / 0 |
| Physical slot of exhausted frame | 9 |
| RX expiry of missing TXFN | Test cycle 65,379 |
| Silent erasure to timeout retry / NAKs for the erased attempt | 10,165 test clocks / 0 |
| Exhausted TX slot release / first delivery beyond omitted packet | Test cycles 50,939 / 65,447 |
| Out-of-order data commits | 11 |

The initial register seed is applied while the TX command gate is closed. The controller then advances its live TXFN, allocating tracker entries and writing the snapshot RAM without testbench changes to tag arithmetic. The receive assertions compare the K29 per-slot 12-bit DATA and non-DATA page equality bits with their live tag/expected sequence values and check `k29_wr_is_word0_q` against the actual write index. Application credits are released at defined landmarks. Around the permanent loss the source admits two successors for the reorder buffer, then allows the configured RX holdoff to expire before resuming the remainder. The TX timer uses a scaled count of 10,000 test clocks and the RX threshold uses eight frame intervals per retry allowance. The direct feedback erasure supplies neither a header nor a payload, exercising the timeout path. The six corrupted attempts preserve the header and cause actual payload CRC failures. The packet checker explicitly accounts for the intentionally omitted sequence 39.

The 63/63 result is for this controlled stress schedule. An exploratory run without those credits reached the watchdog before delivering all recoverable packets. Timing changes across that exploratory run include channel/data admission differences. A separate regression is needed to isolate the reason for the observed loss under unpaced stress.

## L06 and L13 — Gio and Luqman packet delivery

The direct-loopback check delivered **64/64** bit-exact FCS-valid packets. The two protocol nodes use the Gio MAC/IP `1c:fd:08:7b:a7:84 / 192.168.10.1` and the Luqman MAC/IP `1c:fd:08:7b:a6:b0 / 192.168.10.2`. The frames use Ethernet II IPv4, calculated IPv4 header checksum, UDP test ports 49000 and 49001, and an IPv4 UDP checksum of zero. The 32-bit network-order UDP test sequence starts at zero. The checker compares every Ethernet byte, the preamble/SFD, terminal lane and reflected `0x2144DF1C` FCS residue.

The bidirectional workload repeats 68, 560, 1,512 and 2,000 byte frames, including the FCS. The deterministic channel applies one DATA error per twenty original frames in each direction. It changes one word of the transmitted payload while preserving the header and rejects no words at the fixture level. Errors occur on different packet positions in each direction and on single-segment DATA frames. The link emits at most one optical frame per 804 RX test-clock cycles (approximately 2.495616 µs). A two-packet application credit bound per direction keeps forward and reverse sources active concurrently. The long run uses `-DSYNTHESIS` and hardware branches for the protocol-core test, with the self-checking packet and feedback assertions still active.

| Direction | Packets offered | Bit-exact, FCS-valid packets | Original DATA frames | Payload errors | Replay frames | Peer ACKs | Peer NAKs | RAM slots touched |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Gio → Luqman | 1,024 | 1,024 (100.0%) | 1,280 | 64 (5.0%) | 64 | 1,280 | 64 | 16/16 |
| Luqman → Gio | 1,024 | 1,024 (100.0%) | 1,280 | 64 (5.0%) | 64 | 1,280 | 64 | 16/16 |

An earlier accelerated post-FEC trial offered 128 packets each way using a four-packet application credit and shorter frame spacing. The progress watchdog stopped that trial after **128/128 at Luqman and 79/128 at Gio**. The 804-cycle run uses a cadence close to the nominal optical frame period and a smaller credit window. The paced result establishes complete delivery and recycling past the four outstanding trackers and all sixteen physical slot indices.

## Reproduction and integrity

Run `bash codex_stress_suite/new_torture_benches/run_stage02.sh` from the workspace. The script supports the `fec`, `arq` and `dual` targets separately. Generated codeword records and simulator images remain under the build directories. The compact archive contains the bench sources, runner and reports. The full archive includes the execution logs. SHA-256 verification and the protected-tree Git comparison establish that the tested Golden K29 source is unchanged. The three Stage 01 HDL testbench bodies were verified against the approved Stage 01 archive after their banner update. The managed workspace's read-only Git index prevented a Stage 02 commit.
