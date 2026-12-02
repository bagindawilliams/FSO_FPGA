# Stage 01 — Ethernet FCS, segmentation and capacity

Author: Baginda Mi'raj Williamsyah (WiComAI Lab, Kookmin University)

**Project** — SDA OISL v2.1.2 10G-to-10G modem, dual ALINX AXKU062  
**Baseline** — `v2.9-K29-GOLDEN`

## Test boundary

Both standalone Icarus runs use the real K29 packet logic. Both benches completed with `[RESULT] STATUS=PASS` in baseline verification mode. All seven aligned sizes passed strict FCS and all nine unaligned sizes reproduced the baseline defect. The guarded fixture connects `xgmii_rx_parser`, `eth_packet_cdc`, `eth_preamble_remover`, `packaging_and_segmentation`, `eth_rx_segment_cdc`, `fso_payload`, `deframer`, `ethernet_frame_reassembly` and `eth_tx_back_end_top`. The backend instantiates its production packet CDC, MAC packer and XGMII formatter. The deframer and reassembler use `SIM_MODE=0`. The isolated fixture supplies packet words and exact final byte count directly into the segmenter and models clean termination credit at the backend bypass.

The fixture transfers pre-FEC optical payloads to the real deframer using a two-bank channel model that supplies a sequence-numbered DATA header with a valid CRC-16. The real payload generator and receive deframer append and check the optical CRC-32. The capacity fixture offers optical launch slots at intervals of 779, 779, 779 and 780 cycles on the 312.5 MHz test clock, giving an exact 2.4936 µs mean frame period. The Mod-4 fixture uses available channel slots without fixed pacing. The fixtures use a common test clock and an equal-width FWFT behavioral FIFO model with two pointer synchronization stages. The measured scope covers the RTL packet admission and framing logic. Physical PCS behavior, vendor FIFO timing, CDC skew, ARQ retransmission traffic and optical FEC are outside this test boundary.

The bench runner invokes `./scripts/run_fast_iverilog.sh` for both tops with simulator caps of 180 seconds for L01/L12 and 480 seconds for L15. The benches run without waveform dumps. The compact package contains the SystemVerilog fixture and benches. The full archive includes `run_stage01.sh` and the complete logs. Run both from the repository with `bash codex_stress_suite/new_torture_benches/run_stage01.sh`.

## L01 and L12 — XGMII framing and FCS

The observer requires lane-0 `/S/`, checks the following six `55` data octets and `D5`, then incorporates each data byte through the lane immediately preceding `/T/`. The reflected CRC-32 uses polynomial `0xEDB88320`, all-ones initialization and final complement. The good whole-frame residue is `0x2144DF1C`. The `/S/` character occupies the first octet position of the eight-position XGMII preamble/SFD interval. CRC begins at the first destination-address octet. Test frames include a generated FCS and a deterministic byte pattern. The single-frame sweep checks every egress octet, including inserted zeros.

| Input bytes | Egress bytes | Zero-pad bytes | Observed /T/ lane | Residue | Strict FCS |
| --- | --- | --- | --- | --- | --- |
| 64 | 64 | 0 | 0 | `0x2144DF1C` | PASS |
| 65 | 68 | 3 | 0 | `0x9D6CDF7E` | FAIL |
| 66 | 68 | 2 | 0 | `0xB1C2A1A3` | FAIL |
| 67 | 68 | 1 | 0 | `0xC622F71D` | FAIL |
| 68 | 68 | 0 | 0 | `0x2144DF1C` | PASS |
| 127 | 128 | 1 | 0 | `0xC622F71D` | FAIL |
| 128 | 128 | 0 | 0 | `0x2144DF1C` | PASS |
| 129 | 132 | 3 | 0 | `0x9D6CDF7E` | FAIL |
| 512 | 512 | 0 | 0 | `0x2144DF1C` | PASS |
| 1512 | 1512 | 0 | 0 | `0x2144DF1C` | PASS |
| 1513 | 1516 | 3 | 0 | `0x9D6CDF7E` | FAIL |
| 1514 | 1516 | 2 | 0 | `0xB1C2A1A3` | FAIL |
| 1515 | 1516 | 1 | 0 | `0xC622F71D` | FAIL |
| 1518 | 1520 | 2 | 0 | `0xB1C2A1A3` | FAIL |
| 2000 | 2000 | 0 | 0 | `0x2144DF1C` | PASS |
| 2040 | 2040 | 0 | 0 | `0x2144DF1C` | PASS |

With `STRICT_ALL_MOD4_PASS=0`, the regression requires the exact K29 padding and bad-residue signature for every non-aligned input and a valid residue at every aligned size. With the parameter set to 1, the same sweep requires original byte length, the correct terminal lane and a valid residue for all sizes. The clean baseline suite verdict certifies reproduction of the defect. An Intel X520 running strict FCS checks rejects the padded frames.

The zero-extra-idle ingress burst delivered **24/24** frames in order, with intact SFD, valid FCS and **zero merges**. The smallest measured egress gap was **1,923 `/I/` octets**. Full-chain optical service spacing dominates this measurement. The 15-octet threshold is the minimum the observer enforces.

| Ingress vector | Prefix bytes | Egress bytes | Egress disposition | Residue |
| --- | --- | --- | --- | --- |
| Runt | 56 | 56 | Forwarded | `0x2144DF1C` |
| Mid-frame `FE` error followed by data | 64 | 64 | Forwarded | `0x2144DF1C` |
| Truncated to idle without terminate | 60 | 60 | Forwarded | `0x2144DF1C` |
| Data without terminate or idle | Unbounded | 0 | No packet commit | — |

The run with data continuing beyond the `FE` word proves that K29 commits the prefix at the first control-bearing beat and ignores the subsequent data until another start. That prefix deliberately carries a valid FCS to show that the FCS residue alone cannot detect the malformed control history. A normal idle word after data also causes completion without an ingress `FD`. Holding the input continuously in data without a terminating control word causes no egress commit during the 800-cycle observation window. The runt and malformed completions establish a framing rejection gap independent of the Mod-4 error.

## L15 — Segmentation and packet limits

The sweep checks each optical `AB` header against its 10-bit sequence and 14-bit continuation length. The first word after `AB` must be `CDEF` with the original 14-bit size for the initial frame. For a continuation, the scoreboard compares that word with the expected packet word, including valid FCS octets where applicable. This checks that the continuation does not inject a duplicate packet header. All successful egress runs in the sweep compare packet bytes and expected K29 tail padding. Sizes include the FCS and exclude Ethernet preamble/SFD.

| Input bytes | Isolated words accepted | Isolated optical frames | Isolated Ethernet frames | Guarded optical frames | Guarded Ethernet frames | Ingress / egress drops |
| --- | --- | --- | --- | --- | --- | --- |
| 64 | 16 | 1 | 1 | 1 | 1 | 0/0 |
| 1899 | 475 | 1 | 1 | 1 | 1 | 0/0 |
| 1900 | 475 | 1 | 1 | 1 | 1 | 0/0 |
| 1901 | 476 | 2 | 1 | 2 | 1 | 0/0 |
| 1904 | 476 | 2 | 1 | 2 | 1 | 0/0 |
| 2040 | 510 | 2 | 1 | 2 | 1 | 0/0 |
| 2041 | 511 | 2 | 1 | 0 | 0 | 1/0 |
| 3803 | 951 | 2 | 1 | 0 | 0 | 1/0 |
| 3804 | 951 | 2 | 1 | 0 | 0 | 1/0 |
| 3805 | 952 | 3 | 1 | 0 | 0 | 1/0 |
| 9018 | 2255 | 5 | 1 | 0 | 0 | 1/0 |
| 9728 | 2432 | 6 | 1 | 0 | 0 | 1/0 |
| 16380 | 4080 | 0 | 0 | 0 | 0 | 1/0 |

Every observed sequence-0 `AB` word was `AB000000`. For sizes admitted by both paths, both produced the same header sequence.

| Input bytes | Initial word 1 | Continuation word 0 / word 1 in order |
| --- | --- | --- |
| 64 | `CDEF0040` | — |
| 1899 | `CDEF076B` | — |
| 1900 | `CDEF076C` | — |
| 1901 | `CDEF076D` | `AB004001`/`00000080` |
| 1904 | `CDEF0770` | `AB004004`/`175FCCD5` |
| 2040 | `CDEF07F8` | `AB00408C`/`170AFDF0` |
| 2041 | `CDEF07F9` | `AB00408D`/`7C6F6255` |
| 3803 | `CDEF0EDB` | `AB00476F`/`E1D4C7BA` |
| 3804 | `CDEF0EDC` | `AB004770`/`46392C1F` |
| 3805 | `CDEF0EDD` | `AB004771`/`AB9E9184`, `AB008001`/`000000A4` |
| 9018 | `CDEF233A` | `AB005BCE`/`1003F6E9`, `AB00945E`/`C7BAADA0`, `AB00CCEE`/`7F726558`, `AB01057E`/`36291C0F` |
| 9728 | `CDEF2600` | `AB005E94`/`75685B4E`, `AB009724`/`2C1F1205`, `AB00CFB4`/`E4D7CABD`, `AB010844`/`9B8E8174`, `AB0140D4`/`5346392C` |

The 2,040-byte ceiling is `(512−2)×4` because the guard stores two preamble/SFD words. A 2,041-byte Ethernet frame needs 513 stored words. Every tested larger guarded packet produced one ingress drop, zero optical frames, and zero egress traffic. Each oversize test exercises the ingress discard path before the frame can reach the egress bridge.

The isolated 16,380-byte packet needs 4,095 data words. The segmenter stopped accepting at 4,080 words while waiting for a packet-length descriptor that can only be published at the accepted final word. No optical segment launched. A separate downstream probe injected a correctly formatted nine-segment packet directly at the reassembly boundary, bypassing the upstream stop. It reached 3,969 accepted Ethernet data words, then backpressured without committing a packet. The registered receive watermark of 3,968 admits one extra word in flight. [packaging_and_segmentation.v, lines 115–149 and 162–176](../gt_ex.srcs/sources_1/new/packaging_and_segmentation.v#L115) · [ethernet_frame_reassembly.v, lines 636–662](../gt_ex.srcs/sources_1/new/ethernet_frame_reassembly.v#L636)

With seed `0x29A01501`, the random test offered the same 128 aligned packets from the seven-size pool in both runs. The observer checked each received byte, FCS, frame length and sequence order. For the bounded run, the source sent groups of up to six packets with normal Ethernet gaps, then waited for each group to drain. The bench confirmed that both segmenter data/descriptor pointers and the reassembly reclaim pointer caught up.

| Offered traffic | Sent | Received bit-exact | Ingress drops | Egress drops | Reassembly storage reclaimed |
| --- | --- | --- | --- | --- | --- |
| One unpaced burst | 128 | 71 | 57 | 0 | Yes |
| Bounded back-to-back bursts | 128 | 128 | 0 | 0 | Yes |

The one-burst result shows that this seed cannot meet 128/128 under continuous 10 Gb/s injection. The bounded run tests all 128 data patterns across the same pointer wrap boundaries without overflowing ingress.

## L15 — 10 Gb/s burst and sustained service

The burst source drives 4 data octets per 3.2 ns clock at 10 Gb/s. Each aligned frame is sent with two preamble words, a termination beat, then three all-idle beats. The first drop ordinal is counted in the real ingress guard. The occupancy and descriptor count are sampled at the beginning of that dropped packet. On a new packet, `can_admit` requires no FIFO/reset blocking, at most 3,582 buffered words, fewer than 30 queued descriptors and no blocked pending descriptor. The maximum consecutive admitted packets shown is the prefix immediately before the first drop from a reset, empty fixture at its fixed phase. Admitted bytes are L2 frame bytes including FCS. The burst figures depend on phase, the model’s FIFO credit visibility, and the added fixture channel buffers. [eth_packet_cdc.v, lines 211–220 and 295–346](../gt_ex.srcs/sources_1/new/eth_packet_cdc.v#L211)

| Frame bytes | First drop ordinal | Consecutive packets admitted | Consecutive bytes admitted | Occupancy at drop, words / descriptors | Paced delivered | L2 Mbps | Net UDP Mbps |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 68 | 160 | 159 | 10,812 | 589 / 30 | 128 | 218.158486 | 70.580687 |
| 560 | 74 | 73 | 40,880 | 3,669 / 25 | 128 | 1,796.599294 | 1,649.021495 |
| 1,512 | 49 | 48 | 72,576 | 3,733 / 9 | 128 | 4,850.818094 | 4,703.240295 |
| 2,040 | 26 | 25 | 51,000 | 3,584 / 6 | 128 | 3,272.377286 | 3,198.588386 |

Sustained L2 throughput is `8 × frame_bytes / (segments × 2.4936 µs)`. The net UDP-equivalent calculation subtracts 46 bytes for the untagged Ethernet MAC header, FCS, IPv4 header without options and UDP header. The 1,512-byte point is the requested aligned surrogate. A full untagged 1,500-byte IP MTU Ethernet frame is 1,518 bytes with FCS. A 2,040-byte frame requires two optical DATA frames. With this packet segmentation, a higher continuous offered rate consumes more frames per second than the modeled optical service can deliver. The profiler confirms zero loss at the service bound for the stated finite packet count. The exact ceiling follows from the schedule and frame counts, with neither hardware UDP sockets nor host scheduling involved.

For an IPv4 UDP payload of 65,507 bytes at IP MTU 1,500, the 65,515-byte IP payload (including the UDP header) splits into 44 full 1,480-byte fragments and a 395-byte final fragment. With a 20-byte IP header, 14-byte Ethernet header and 4-byte FCS, their Ethernet wire frame sizes are 1,518 and 433 bytes. The measured Mod-4 behavior predicts padding at both sizes. Pacing can address queue-overrun losses in this fragment sequence while the baseline FCS defect still prevents valid reassembly at a strict receiver. This calculation uses no socket or packet transmission.

## L14 — UDP certifier evidence

The approved external localhost self-test is represented by the existing 200/200 passing log. The Stage 00 sandbox attempt separately records a socket denial. Stage 01 reused the localhost result. Host-to-host cable and optical performance require a separate lab run. [Prior UDP self-test](../codex_stress_suite/logs/STAGE_00_L14_prior_selftest.log)

## Stage 4 acceptance criteria

- Carry an end-of-packet byte count with the final data word from reassembly RAM through the elastic output, epoch replay ledger and packet CDC into the XGMII formatter. For final counts one through three, emit `/T/` in the first unused lane with subsequent lanes set to control idle. For four, retain the next-word lane-0 termination. Preserve the input Ethernet FCS and revalidate preamble, byte order, gap and termination-credit accounting, including all four residues with strict mode enabled.
- Publish only complete ingress packets with valid preamble, legal termination and the required minimum length. Carry an explicit invalid-packet disposition to the packet guard so a runt, error character, or unexpected idle cannot commit a prefix. Regress an error followed by arbitrary payload and a valid second packet.
- Resolve the 512-word ingress and egress per-packet policy, segmenter admission watermark, reassembly watermark and egress packer word limit together before claiming the 16,380-byte ceiling. Preserve atomic packet discard on overrun and rollback, with no starvation when a complete descriptor or terminal credit is required. Rerun the size and burst tables with the final clock/IP model and recheck timing closure.

## Golden-state check

Every manifest entry matched SHA-256, and the protected-tree Git diff against `v2.9-K29-GOLDEN` was empty. The Git index is read-only in the managed workspace, so the stage files are carried directly in the archive.
