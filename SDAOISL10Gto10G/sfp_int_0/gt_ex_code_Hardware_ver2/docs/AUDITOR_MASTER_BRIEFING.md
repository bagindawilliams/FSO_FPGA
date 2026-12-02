# Master System Architecture, Candidate Physics & Red-Team Briefing

- **Organization:** WiComAI Lab, Kookmin University & ETRI
- **Lead Author / Architect:** Baginda Mi'raj Williamsyah (WiComAI Lab, Kookmin University)
- **Target Platform:** Dual ALINX AXKU062 (`AMD Xilinx Kintex UltraScale xcku060-ffva1156-2-i`, Vivado 2025.2)
- **Active Golden Baseline:** `v2.9-K29-GOLDEN` (`WNS = +0.003 ns`, `TNS = 0.000 ns`, `WHS = +0.004 ns`, `0 / 140,521` failing endpoints, `22%` LUT, `2.968 W`)

---

## 1. Purpose of This Document for the External Auditor / Thought Partner
This document bridges high-level system specifications and low-level RTL/physical implementation realities so you can critically audit every `STAGE_XX_UPLOAD_PACKAGE.zip` produced by our autonomous verification agent (`Codex CLI`) inside `gt_ex_codex`.

---

## 2. Critical Physical & Timing Lessons Learned (`Candidate A` -> `K29`) — DO NOT VIOLATE!
1. **Why Full Re-Synthesis / Heavy Cone Edits Regressed (`K24`..`K25`):**
   - The `322.265625 MHz` (`3.103 ns`) recovered RX clock (`rxoutclk_out[0]_1`) and TX clock (`txoutclk_out[0]_1`) host the closed-loop Selective Repeat H-ARQ state machines (`u_arq_rx_reorder` and `u_arq_tx_controller`).
   - Adding wide combinational comparators or CARRY8 chains on `expected_txfn_r` caused `-0.28 ns` to `-1.01 ns` regressions.
2. **How `K29` Achieved `100%` Timing Closure (`+0.003 ns`, `0` Failing Endpoints):**
   - **Floorplan & Clock Roots (`02_k29_place_pre.tcl`):** Enforced `USER_CLOCK_ROOT = X2Y2` on `rx0_clk` & `clk_out2_200m`, `X3Y1` on `tx0_clk`, and soft micro-pblock `SLICE_X132Y150:SLICE_X136Y156` on GTH RX gearbox sync logic.
   - **Zero-LUT / 1-FF Pre-Decode in `arq_rx_reorder_ddr4_wrapper.v`:** Pre-registered 12-bit upper page equality (`k29_data_page_eq_q`, `k29_nd_page_eq_q`), word-0 write strobe (`k29_wr_is_word0_q`), and 3-LUT6 `0-CARRY8` modular age check (`0x6000`), paired with `phys_opt_design -clock_opt` and 4-round surgical post-route net unroute/replication (`06_k29_postroute_physopt_post.tcl`).
   - **Auditor Rule:** Any future RTL bug fix proposed in Stage 4 MUST preserve these exact `322.266 MHz` pipeline boundaries (<= 3 LUT levels per stage on `rx0_clk`/`tx0_clk`).

---

## 3. Live Dual-Board Hardware Symptom & Primary Suspects (`PC Gio <-> FPGA1 <-> FPGA2 <-> PC Luqman`)
- **Testbed Nodes:**
  - **PC1 (Gio):** `192.168.10.1/24` (`enp1s0f0`, MAC `1c:fd:08:7b:a7:84`), Intel X520-DA2 (`82599ES`, `ixgbe`), 1310 nm SFP+ LR.
  - **PC2 (Luqman):** `192.168.10.2/24` (`enp1s0f0`, MAC `1c:fd:08:7b:a6:b0`), Intel X520-DA2 (`82599ES`, `ixgbe`), 1310 nm SFP+ LR.
- **Observed Lab Behavior:**
  - `hw_vio_1` confirms `fso_gtpowergood=1`, `qpll0_lock=1`, `eth_pcs_lock=1`, `rx_blk_lock=1`, `rx_pre_lock=1`, `fso_rec_state=2`, `fso_full_up_100m=1`, and active `vio_arq_crc_snapshot=0x65F`.
  - `hw_ila_1` (GTH TX), `hw_ila_2` (GTH RX), and `hw_ila_3` (XGMII Egress) show frame activity, **yet end-to-end Python UDP delivery on PC2 is not yet guaranteed across all packet sizes/bursts.**
- **Top Architectural Suspects Under Investigation in Stages 0–3:**
  1. **Non-Multiple-of-4-Byte (`Mod-4 = 1, 2, 3`) XGMII `/T/` (`0xFD`) Lane Placement & Real IEEE 802.3 FCS:** Simulation previously used 4-byte-aligned 2,000 B packets with dummy FCS `0xDEADBEEF`. Real Intel X520 silicon validates reflected IEEE 802.3 CRC-32 across exact byte boundaries (`MTU 1500` = `1,518 B` -> `Mod-4 = 2`!). Any extra zero-pad bytes before `/T/` trigger silent hardware `rx_crc_errors` drops in Intel X520!
  2. **Back-to-Back Inter-Packet Gap (`OISL-ETH-001`):** Ensuring `ethernet_frame_reassembly` -> `xgmii_tx_formatter` never merges consecutive frames when Python `socket.sendto()` bursts IP-fragmented UDP packets at 10 Gbps.
  3. **Two-Board ARQ Feedback Path (`LOOPBACK_ARQ_DIRECT = 0` vs `1`):** Ensuring TX slots release continuously beyond packet #16 via reverse optical header `ACK/NAK` (`peer_fb_*`).
  4. **Upcoming ETRI Hardware Integrations:**
     - **M5Stack M135 GNSS (`1PPS / TOD`):** Received in lab; must verify `322.265625 MHz` (`3,103.03 ps`) vs `312.5 MHz` (`3,200 ps`) timestamp math and `1 Hz MGMT` framing.
     - **GL PacketExpert & SFP+ Copper (RJ45):** Awaiting ETRI spec confirmation; must stress-test `10.0G -> 6.121G` oversubscription clean tail-drop and `10GBASE-T` fault/DIC (`9..15 B` IPG) tolerance.

---

## 4. Complete Active Golden K29 Source Inventory (`160` Locked Files)

| Relative Path in `gt_ex_codex` | Declared Verilog Modules | Size |
| :--- | :--- | :---: |
| `gt_ex.srcs/constrs_1/imports/imports/gt_example_top.xdc` | `(constraint / coeff / IP)` | `15209` B |
| `gt_ex.srcs/constrs_1/new/SDAOISL10Gto10G.xdc` | `(constraint / coeff / IP)` | `51407` B |
| `gt_ex.srcs/sources_1/imports/imports/gth_fso_64b66b_example_wrapper.v` | `gth_fso_64b66b_example_wrapper` | `17579` B |
| `gt_ex.srcs/sources_1/imports/imports/gth_fso_64b66b_gthe3_common_wrapper.v` | `gth_fso_64b66b_gthe3_common_wrapper` | `19937` B |
| `gt_ex.srcs/sources_1/imports/imports/gtwizard_ultrascale_v1_7_gthe3_common.v` | `gtwizard_ultrascale_v1_7_22_gthe3_common` | `37201` B |
| `gt_ex.srcs/sources_1/ip/Eth_10G_PCS_PMA_RX_TX/Eth_10G_PCS_PMA_RX_TX.xci` | `(constraint / coeff / IP)` | `24835` B |
| `gt_ex.srcs/sources_1/ip/bram_rs/bram_rs.xci` | `(constraint / coeff / IP)` | `24333` B |
| `gt_ex.srcs/sources_1/ip/clk_wiz_0/clk_wiz_0.xci` | `(constraint / coeff / IP)` | `71125` B |
| `gt_ex.srcs/sources_1/ip/cross_gth_logic/cross_gth_logic.xci` | `(constraint / coeff / IP)` | `50554` B |
| `gt_ex.srcs/sources_1/ip/cross_gth_logic_head/cross_gth_logic_head.xci` | `(constraint / coeff / IP)` | `50514` B |
| `gt_ex.srcs/sources_1/ip/cross_gth_logic_load/cross_gth_logic_load.xci` | `(constraint / coeff / IP)` | `50550` B |
| `gt_ex.srcs/sources_1/ip/cross_logic_gth/cross_logic_gth.xci` | `(constraint / coeff / IP)` | `50549` B |
| `gt_ex.srcs/sources_1/ip/cross_logic_gth_head/cross_logic_gth_head.xci` | `(constraint / coeff / IP)` | `50514` B |
| `gt_ex.srcs/sources_1/ip/cross_logic_gth_load/cross_logic_gth_load.xci` | `(constraint / coeff / IP)` | `50566` B |
| `gt_ex.srcs/sources_1/ip/delay_combiner/delay_combiner.xci` | `(constraint / coeff / IP)` | `49241` B |
| `gt_ex.srcs/sources_1/ip/eth_10g_pcs_pma_rx_0/eth_10g_pcs_pma_rx_0.xci` | `(constraint / coeff / IP)` | `24787` B |
| `gt_ex.srcs/sources_1/ip/eth_10g_pcs_pma_tx_0/eth_10g_pcs_pma_tx_0.xci` | `(constraint / coeff / IP)` | `24787` B |
| `gt_ex.srcs/sources_1/ip/gt/gt.xci` | `(constraint / coeff / IP)` | `123453` B |
| `gt_ex.srcs/sources_1/ip/gt_vio_0/gt_vio_0.xci` | `(constraint / coeff / IP)` | `187958` B |
| `gt_ex.srcs/sources_1/ip/gth_fso_64b66b/gth_fso_64b66b.xci` | `(constraint / coeff / IP)` | `121846` B |
| `gt_ex.srcs/sources_1/ip/reset_0/reset_0.xci` | `(constraint / coeff / IP)` | `11826` B |
| `gt_ex.srcs/sources_1/ip/serdes_assembler/serdes_assembler.xci` | `(constraint / coeff / IP)` | `49232` B |
| `gt_ex.srcs/sources_1/ip/serdes_framer/serdes_framer.xci` | `(constraint / coeff / IP)` | `49236` B |
| `gt_ex.srcs/sources_1/new/FEC_Demux.v` | `FEC_Demux` | `9059` B |
| `gt_ex.srcs/sources_1/new/FEC_MUX.v` | `FEC_MUX` | `3405` B |
| `gt_ex.srcs/sources_1/new/FEC_separator.v` | `FEC_separator` | `4096` B |
| `gt_ex.srcs/sources_1/new/SDAOISL10Gto10G_top.v` | `SDAOISL10Gto10G_top` | `62937` B |
| `gt_ex.srcs/sources_1/new/arq_ddr4_wrapper.v` | `arq_ddr4_wrapper` | `19785` B |
| `gt_ex.srcs/sources_1/new/arq_rx_controller.v` | `arq_rx_controller` | `50126` B |
| `gt_ex.srcs/sources_1/new/arq_rx_reorder_ddr4_wrapper.v` | `arq_rx_reorder_ddr4_wrapper` | `125280` B |
| `gt_ex.srcs/sources_1/new/arq_tx_controller.v` | `arq_tx_controller` | `68506` B |
| `gt_ex.srcs/sources_1/new/autorun.v` | `autorun` | `909` B |
| `gt_ex.srcs/sources_1/new/decoder/assembler.v` | `assembler` | `5406` B |
| `gt_ex.srcs/sources_1/new/decoder/assembler_top.v` | `assembler_top` | `2280` B |
| `gt_ex.srcs/sources_1/new/decoder/core_rx.v` | `core_rx` | `7354` B |
| `gt_ex.srcs/sources_1/new/decoder/decoder_top.v` | `decoder_top` | `2543` B |
| `gt_ex.srcs/sources_1/new/decoder/lpc_dec.v` | `lpc_dec` | `8849` B |
| `gt_ex.srcs/sources_1/new/decoder/lpc_dec_top.v` | `lpc_dec_top` | `2548` B |
| `gt_ex.srcs/sources_1/new/decoder/rs_decoder_64.v` | `rs_decoder_64` | `7492` B |
| `gt_ex.srcs/sources_1/new/decoder/rx_gth_logic.v` | `rx_gth_logic` | `29188` B |
| `gt_ex.srcs/sources_1/new/decoder/rx_logic_gth.v` | `rx_logic_gth` | `35556` B |
| `gt_ex.srcs/sources_1/new/decoder/separator.v` | `separator` | `2862` B |
| `gt_ex.srcs/sources_1/new/deframer.v` | `deframer` | `28296` B |
| `gt_ex.srcs/sources_1/new/deframer_header.v` | `deframer_header` | `4327` B |
| `gt_ex.srcs/sources_1/new/deframer_payload.v` | `deframer_payload` | `3137` B |
| `gt_ex.srcs/sources_1/new/demux_preamble_128.v` | `demux_preamble_128` | `43751` B |
| `gt_ex.srcs/sources_1/new/demux_preamble_hotswap.v` | `demux_preamble_hotswap` | `2347` B |
| `gt_ex.srcs/sources_1/new/descrambler.v` | `descrambler` | `7772` B |
| `gt_ex.srcs/sources_1/new/encoder/combiner.v` | `combiner` | `3261` B |
| `gt_ex.srcs/sources_1/new/encoder/core_tx.v` | `core_tx` | `2558` B |
| `gt_ex.srcs/sources_1/new/encoder/crc_16.v` | `crc_16` | `3934` B |
| `gt_ex.srcs/sources_1/new/encoder/crc_32.v` | `crc_32` | `11537` B |
| `gt_ex.srcs/sources_1/new/encoder/encoder_top.v` | `encoder_top` | `2868` B |
| `gt_ex.srcs/sources_1/new/encoder/framer.v` | `framer` | `4933` B |
| `gt_ex.srcs/sources_1/new/encoder/framer_top.v` | `framer_top` | `2360` B |
| `gt_ex.srcs/sources_1/new/encoder/lpc.v` | `lpc` | `6267` B |
| `gt_ex.srcs/sources_1/new/encoder/lpc_top.v` | `lpc_top` | `1497` B |
| `gt_ex.srcs/sources_1/new/encoder/rs_encoder_64.v` | `rs_encoder_64` | `1968` B |
| `gt_ex.srcs/sources_1/new/encoder/scrambler.v` | `scrambler` | `4553` B |
| `gt_ex.srcs/sources_1/new/encoder/x_gth_logic.v` | `x_gth_logic` | `29442` B |
| `gt_ex.srcs/sources_1/new/encoder/x_logic_gth.v` | `x_logic_gth` | `48814` B |
| `gt_ex.srcs/sources_1/new/error.mem` | `(constraint / coeff / IP)` | `431` B |
| `gt_ex.srcs/sources_1/new/error_inject.v` | `error_inject` | `12261` B |
| `gt_ex.srcs/sources_1/new/error_inject_hotswap.v` | `error_inject_hotswap` | `975` B |
| `gt_ex.srcs/sources_1/new/eth_axis_packet_gen.v` | `eth_axis_packet_gen` | `5162` B |
| `gt_ex.srcs/sources_1/new/eth_mac_packing_tx.v` | `eth_mac_packing_tx` | `1979` B |
| `gt_ex.srcs/sources_1/new/eth_mac_segmenter.v` | `eth_mac_segmenter` | `2845` B |
| `gt_ex.srcs/sources_1/new/eth_packet_cdc.v` | `eth_packet_cdc` | `33465` B |
| `gt_ex.srcs/sources_1/new/eth_preamble_gen.v` | `eth_preamble_gen` | `962` B |
| `gt_ex.srcs/sources_1/new/eth_preamble_remover.v` | `eth_preamble_remover` | `2968` B |
| `gt_ex.srcs/sources_1/new/eth_rx_front_end_top.v` | `eth_rx_front_end_top` | `20609` B |
| `gt_ex.srcs/sources_1/new/eth_rx_segment_cdc.v` | `eth_rx_segment_cdc` | `7131` B |
| `gt_ex.srcs/sources_1/new/eth_tx_back_end_top.v` | `eth_tx_back_end_top` | `38592` B |
| `gt_ex.srcs/sources_1/new/ethernet_frame_reassembly.v` | `ethernet_frame_reassembly` | `58379` B |
| `gt_ex.srcs/sources_1/new/ethernet_fso_framer.v` | `ethernet_fso_framer` | `22492` B |
| `gt_ex.srcs/sources_1/new/frame_demultiplexer.v` | `frame_demultiplexer` | `7290` B |
| `gt_ex.srcs/sources_1/new/fso_axis_fifo.v` | `fso_axis_fifo` | `8651` B |
| `gt_ex.srcs/sources_1/new/fso_crc_16.v` | `fso_crc_16` | `3825` B |
| `gt_ex.srcs/sources_1/new/fso_crc_16_checker.v` | `fso_crc_16_checker` | `4536` B |
| `gt_ex.srcs/sources_1/new/fso_crc_32.v` | `fso_crc_32` | `19212` B |
| `gt_ex.srcs/sources_1/new/fso_crc_32_checker.v` | `fso_crc_32_checker` | `12905` B |
| `gt_ex.srcs/sources_1/new/fso_ethernet_deframer.v` | `fso_ethernet_deframer` | `4138` B |
| `gt_ex.srcs/sources_1/new/fso_gth_bridge_hotswap.v` | `fso_gth_bridge_hotswap` | `4491` B |
| `gt_ex.srcs/sources_1/new/fso_gth_core_wrapper.v` | `fso_gth_core_wrapper` | `49786` B |
| `gt_ex.srcs/sources_1/new/fso_header_top.v` | `fso_header_top` | `2293` B |
| `gt_ex.srcs/sources_1/new/fso_idle_generator.v` | `fso_idle_generator` | `13488` B |
| `gt_ex.srcs/sources_1/new/fso_payload.v` | `fso_payload` | `13391` B |
| `gt_ex.srcs/sources_1/new/fso_payload_mux.v` | `fso_payload_mux` | `3392` B |
| `gt_ex.srcs/sources_1/new/fso_payload_top.v` | `fso_payload_top` | `16774` B |
| `gt_ex.srcs/sources_1/new/gth64b66b_rx.v` | `gth64b66b_rx` | `25003` B |
| `gt_ex.srcs/sources_1/new/gth64b66b_tx.v` | `gth64b66b_tx` | `16689` B |
| `gt_ex.srcs/sources_1/new/header_generator.v` | `header_generator` | `6794` B |
| `gt_ex.srcs/sources_1/new/header_parser.v` | `header_parser` | `4441` B |
| `gt_ex.srcs/sources_1/new/idle_discard.v` | `idle_discard` | `1209` B |
| `gt_ex.srcs/sources_1/new/mac_ip_sniffer.v` | `mac_ip_sniffer` | `2382` B |
| `gt_ex.srcs/sources_1/new/mgmt_extraction.v` | `mgmt_extraction` | `6049` B |
| `gt_ex.srcs/sources_1/new/mgmt_telemetry_generator.v` | `mgmt_telemetry_generator` | `5871` B |
| `gt_ex.srcs/sources_1/new/mux_eth_32.v` | `mux_eth_32` | `3170` B |
| `gt_ex.srcs/sources_1/new/mux_gearbox_128.v` | `mux_gearbox_128` | `5170` B |
| `gt_ex.srcs/sources_1/new/packaging_and_segmentation.v` | `packaging_and_segmentation` | `21234` B |
| `gt_ex.srcs/sources_1/new/packet_rec.v` | `packet_rec` | `2663` B |
| `gt_ex.srcs/sources_1/new/packet_send.v` | `packet_send` | `3110` B |
| `gt_ex.srcs/sources_1/new/preamble_gen.v` | `preamble_gen` | `1311` B |
| `gt_ex.srcs/sources_1/new/preamble_sda_dec.v` | `preamble_sda_dec` | `1042` B |
| `gt_ex.srcs/sources_1/new/preamble_sda_decoder.v` | `preamble_sda_decoder` | `1967` B |
| `gt_ex.srcs/sources_1/new/rs_codec/alpha_value.mem` | `(constraint / coeff / IP)` | `1022` B |
| `gt_ex.srcs/sources_1/new/rs_codec/chien_search.v` | `chien_search` | `4605` B |
| `gt_ex.srcs/sources_1/new/rs_codec/decimal_value.mem` | `(constraint / coeff / IP)` | `1022` B |
| `gt_ex.srcs/sources_1/new/rs_codec/euclid_proc.v` | `euclid_proc` | `16917` B |
| `gt_ex.srcs/sources_1/new/rs_codec/forney_math.v` | `forney_math` | `4403` B |
| `gt_ex.srcs/sources_1/new/rs_codec/inverter.v` | `inverter` | `14866` B |
| `gt_ex.srcs/sources_1/new/rs_codec/multiplier.v` | `multiplier` | `4911` B |
| `gt_ex.srcs/sources_1/new/rs_codec/rs_decoder.v` | `rs_decoder` | `7470` B |
| `gt_ex.srcs/sources_1/new/rs_codec/rs_encoder.v` | `rs_encoder` | `6499` B |
| `gt_ex.srcs/sources_1/new/rs_codec/syndrome_unit.v` | `syndrome_unit` | `7001` B |
| `gt_ex.srcs/sources_1/new/sample.mem` | `(constraint / coeff / IP)` | `2168` B |
| `gt_ex.srcs/sources_1/new/sda_decoder.v` | `sda_decoder` | `25891` B |
| `gt_ex.srcs/sources_1/new/sda_encoder.v` | `sda_encoder, k9_cdc1_ingress` | `50192` B |
| `gt_ex.srcs/sources_1/new/stream_input.v` | `stream_input` | `2001` B |
| `gt_ex.srcs/sources_1/new/tb_FEC_Demux.v` | `tb_FEC_Demux` | `6395` B |
| `gt_ex.srcs/sources_1/new/tb_FEC_RS.v` | `tb_FEC_RS` | `88651` B |
| `gt_ex.srcs/sources_1/new/tb_SDAOISL10Gto10G_top.v` | `tb_SDAOISL10Gto10G_top` | `104484` B |
| `gt_ex.srcs/sources_1/new/tb_SDAOISL10Gto10G_top_Hardwaremode.v` | `tb_SDAOISL10Gto10G_top_Hardwaremode` | `52992` B |
| `gt_ex.srcs/sources_1/new/tb_SDAOISL_batch2_recovery.v` | `tb_SDAOISL_batch2_recovery, batch2_recovery_ledger_v161, batch2_recovery_timer_v161` | `186917` B |
| `gt_ex.srcs/sources_1/new/tb_SDAOISL_batch2_sustained_tp.v` | `tb_SDAOISL_batch2_sustained_tp` | `52276` B |
| `gt_ex.srcs/sources_1/new/tb_Scrambler_LPC.v` | `tb_Scrambler_LPC` | `13970` B |
| `gt_ex.srcs/sources_1/new/tb_arq_tx_controller.v` | `tb_arq_tx_controller` | `9646` B |
| `gt_ex.srcs/sources_1/new/tb_batch2_p1_reorder_repro.v` | `tb_batch2_p1_reorder_repro` | `47205` B |
| `gt_ex.srcs/sources_1/new/tb_batch2_recovery_support.v` | `batch2_eth_cdc_unit_harness, batch2_eth_cdc_pressure_harness, batch2_pc1_nic_and_scoreboard` | `53048` B |
| `gt_ex.srcs/sources_1/new/tb_cdc3_rx_gth_logic.v` | `tb_cdc3_rx_gth_logic` | `24293` B |
| `gt_ex.srcs/sources_1/new/tb_cdc4_logic_gth.v` | `tb_cdc4_logic_gth` | `12986` B |
| `gt_ex.srcs/sources_1/new/tb_cdc_logic_gth.v` | `tb_cdc_logic_gth` | `23383` B |
| `gt_ex.srcs/sources_1/new/tb_demux_decoder.v` | `tb_demux_decoder` | `19040` B |
| `gt_ex.srcs/sources_1/new/tb_demux_preamble_128.v` | `tb_demux_preamble_128` | `8533` B |
| `gt_ex.srcs/sources_1/new/tb_demux_preamble_hotswap.v` | `tb_demux_preamble_hotswap` | `2666` B |
| `gt_ex.srcs/sources_1/new/tb_error_inject.v` | `tb_error_inject` | `12068` B |
| `gt_ex.srcs/sources_1/new/tb_eth_rx_front_end_top.v` | `tb_eth_rx_front_end_top` | `17204` B |
| `gt_ex.srcs/sources_1/new/tb_eth_tx_back_end_top.v` | `tb_eth_tx_back_end_top` | `21314` B |
| `gt_ex.srcs/sources_1/new/tb_fso_deframer_payload.v` | `tb_fso_deframer_payload` | `8913` B |
| `gt_ex.srcs/sources_1/new/tb_fso_ethernet_deframer.v` | `tb_fso_ethernet_deframer` | `21738` B |
| `gt_ex.srcs/sources_1/new/tb_fso_ethernet_deframer2.v` | `tb_fso_ethernet_deframer2` | `56278` B |
| `gt_ex.srcs/sources_1/new/tb_fso_gth_bridge_hotswap.v` | `tb_fso_gth_bridge_hotswap` | `10307` B |
| `gt_ex.srcs/sources_1/new/tb_fso_header_top.v` | `tb_fso_header_top` | `13151` B |
| `gt_ex.srcs/sources_1/new/tb_fso_payload.v` | `tb_fso_payload` | `20577` B |
| `gt_ex.srcs/sources_1/new/tb_gth64b66b_loopback.v` | `tb_gth64b66b_loopback` | `36757` B |
| `gt_ex.srcs/sources_1/new/tb_idle_MGMT.v` | `tb_idle_MGMT` | `17334` B |
| `gt_ex.srcs/sources_1/new/tb_lpc_dec_descrambler.v` | `tb_lpc_dec_descrambler` | `10166` B |
| `gt_ex.srcs/sources_1/new/tb_mux_eth_32.v` | `tb_mux_eth_32` | `6081` B |
| `gt_ex.srcs/sources_1/new/tb_mux_gearbox.v` | `tb_mux_gearbox` | `8790` B |
| `gt_ex.srcs/sources_1/new/tb_reassembly_and_backend.v` | `tb_reassembly_and_backend` | `22550` B |
| `gt_ex.srcs/sources_1/new/tb_rs_decoder_rx.v` | `tb_rs_decoder_rx` | `9749` B |
| `gt_ex.srcs/sources_1/new/tb_top.v` | `tb_top` | `2890` B |
| `gt_ex.srcs/sources_1/new/tb_x_gth_logic.v` | `tb_x_gth_logic` | `20319` B |
| `gt_ex.srcs/sources_1/new/top.v` | `top` | `8487` B |
| `gt_ex.srcs/sources_1/new/word_align.v` | `word_align` | `1289` B |
| `gt_ex.srcs/sources_1/new/xgmii_packet_gen.v` | `xgmii_packet_gen` | `6251` B |
| `gt_ex.srcs/sources_1/new/xgmii_rx_parser.v` | `xgmii_rx_parser` | `5024` B |
| `gt_ex.srcs/sources_1/new/xgmii_tx_encoder.v` | `xgmii_tx_encoder` | `3802` B |
| `gt_ex.srcs/sources_1/new/xgmii_tx_formatter.v` | `xgmii_tx_formatter` | `4439` B |
| `gt_ex.srcs/tb_SDAOISL_batch2_recovery.v` | `tb_SDAOISL_batch2_recovery, batch2_recovery_ledger_v15, batch2_recovery_timer_v15` | `177283` B |
