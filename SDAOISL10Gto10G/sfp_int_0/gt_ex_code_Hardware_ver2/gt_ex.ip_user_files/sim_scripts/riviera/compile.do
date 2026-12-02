transcript off
onbreak {quit -force}
onerror {quit -force}
transcript on

vlib work
vlib riviera/xpm
vlib riviera/gtwizard_ultrascale_v1_7_22
vlib riviera/xil_defaultlib
vlib riviera/ten_gig_eth_pcs_pma_v6_0_32
vlib riviera/fifo_generator_v13_2_14
vlib riviera/proc_sys_reset_v5_0_17
vlib riviera/blk_mem_gen_v8_4_12

vmap xpm riviera/xpm
vmap gtwizard_ultrascale_v1_7_22 riviera/gtwizard_ultrascale_v1_7_22
vmap xil_defaultlib riviera/xil_defaultlib
vmap ten_gig_eth_pcs_pma_v6_0_32 riviera/ten_gig_eth_pcs_pma_v6_0_32
vmap fifo_generator_v13_2_14 riviera/fifo_generator_v13_2_14
vmap proc_sys_reset_v5_0_17 riviera/proc_sys_reset_v5_0_17
vmap blk_mem_gen_v8_4_12 riviera/blk_mem_gen_v8_4_12

vlog -work xpm  -incr "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"/2025.2/2025.2/data/ip/xpm/xpm_cdc/hdl/xpm_cdc.sv" \
"/2025.2/2025.2/data/ip/xpm/xpm_memory/hdl/xpm_memory.sv" \
"/2025.2/2025.2/data/ip/xpm/xpm_fifo/hdl/xpm_fifo.sv" \

vcom -work xpm -93  -incr \
"/2025.2/2025.2/data/ip/xpm/xpm_VCOMP.vhd" \

vlog -work gtwizard_ultrascale_v1_7_22  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_bit_sync.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gte4_drp_arb.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe4_delay_powergood.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtye4_delay_powergood.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe3_cpll_cal.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe3_cal_freqcnt.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe4_cpll_cal.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe4_cpll_cal_rx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe4_cpll_cal_tx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe4_cal_freqcnt.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtye4_cpll_cal.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtye4_cpll_cal_rx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtye4_cpll_cal_tx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtye4_cal_freqcnt.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_buffbypass_rx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_buffbypass_tx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_reset.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_userclk_rx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_userclk_tx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_userdata_rx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_userdata_tx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_reset_sync.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_reset_inv_sync.v" \

vlog -work xil_defaultlib  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../../gt_ex.gen/sources_1/ip/gth_fso_64b66b/sim/gtwizard_ultrascale_v1_7_gthe3_channel.v" \
"../../../gt_ex.gen/sources_1/ip/gth_fso_64b66b/sim/gth_fso_64b66b_gthe3_channel_wrapper.v" \
"../../../gt_ex.gen/sources_1/ip/gth_fso_64b66b/sim/gth_fso_64b66b_gtwizard_gthe3.v" \
"../../../gt_ex.gen/sources_1/ip/gth_fso_64b66b/sim/gth_fso_64b66b_gtwizard_top.v" \
"../../../gt_ex.gen/sources_1/ip/gth_fso_64b66b/sim/gth_fso_64b66b.v" \

vlog -work gtwizard_ultrascale_v1_7_22  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_bit_sync.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gte4_drp_arb.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe4_delay_powergood.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtye4_delay_powergood.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe3_cpll_cal.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe3_cal_freqcnt.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe4_cpll_cal.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe4_cpll_cal_rx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe4_cpll_cal_tx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe4_cal_freqcnt.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtye4_cpll_cal.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtye4_cpll_cal_rx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtye4_cpll_cal_tx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtye4_cal_freqcnt.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_buffbypass_rx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_buffbypass_tx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_reset.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_userclk_rx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_userclk_tx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_userdata_rx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_userdata_tx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_reset_sync.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_reset_inv_sync.v" \

vlog -work xil_defaultlib  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../../gt_ex.gen/sources_1/ip/Eth_10G_PCS_PMA_RX_TX/ip_0/sim/gtwizard_ultrascale_v1_7_gthe3_channel.v" \
"../../../gt_ex.gen/sources_1/ip/Eth_10G_PCS_PMA_RX_TX/ip_0/sim/Eth_10G_PCS_PMA_RX_TX_gt_gthe3_channel_wrapper.v" \
"../../../gt_ex.gen/sources_1/ip/Eth_10G_PCS_PMA_RX_TX/ip_0/sim/Eth_10G_PCS_PMA_RX_TX_gt_gtwizard_gthe3.v" \
"../../../gt_ex.gen/sources_1/ip/Eth_10G_PCS_PMA_RX_TX/ip_0/sim/Eth_10G_PCS_PMA_RX_TX_gt_gtwizard_top.v" \
"../../../gt_ex.gen/sources_1/ip/Eth_10G_PCS_PMA_RX_TX/ip_0/sim/Eth_10G_PCS_PMA_RX_TX_gt.v" \

vlog -work ten_gig_eth_pcs_pma_v6_0_32  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../ipstatic/hdl/ten_gig_eth_pcs_pma_v6_0_rfs.v" \

vlog -work xil_defaultlib  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../../gt_ex.gen/sources_1/ip/Eth_10G_PCS_PMA_RX_TX/synth/Eth_10G_PCS_PMA_RX_TX_ff_synchronizer_rst.v" \
"../../../gt_ex.gen/sources_1/ip/Eth_10G_PCS_PMA_RX_TX/synth/Eth_10G_PCS_PMA_RX_TX_ff_synchronizer.v" \
"../../../gt_ex.gen/sources_1/ip/Eth_10G_PCS_PMA_RX_TX/synth/Eth_10G_PCS_PMA_RX_TX_local_clock_and_reset.v" \
"../../../gt_ex.gen/sources_1/ip/Eth_10G_PCS_PMA_RX_TX/synth/Eth_10G_PCS_PMA_RX_TX_sim_speedup_controller.v" \
"../../../gt_ex.gen/sources_1/ip/Eth_10G_PCS_PMA_RX_TX/synth/Eth_10G_PCS_PMA_RX_TX_cable_pull_logic.v" \
"../../../gt_ex.gen/sources_1/ip/Eth_10G_PCS_PMA_RX_TX/synth/Eth_10G_PCS_PMA_RX_TX_block_32.v" \
"../../../gt_ex.gen/sources_1/ip/Eth_10G_PCS_PMA_RX_TX/synth/Eth_10G_PCS_PMA_RX_TX_support.v" \
"../../../gt_ex.gen/sources_1/ip/Eth_10G_PCS_PMA_RX_TX/synth/Eth_10G_PCS_PMA_RX_TX_shared_clock_and_reset.v" \
"../../../gt_ex.gen/sources_1/ip/Eth_10G_PCS_PMA_RX_TX/synth/gtwizard_ultrascale_v1_7_gthe3_common.v" \
"../../../gt_ex.gen/sources_1/ip/Eth_10G_PCS_PMA_RX_TX/synth/Eth_10G_PCS_PMA_RX_TX_gt_common_wrapper.v" \
"../../../gt_ex.gen/sources_1/ip/Eth_10G_PCS_PMA_RX_TX/synth/Eth_10G_PCS_PMA_RX_TX_gt_common.v" \
"../../../gt_ex.gen/sources_1/ip/Eth_10G_PCS_PMA_RX_TX/synth/Eth_10G_PCS_PMA_RX_TX.v" \
"../../../gt_ex.srcs/sources_1/new/tb_mux_gearbox.v" \
"../../../gt_ex.srcs/sources_1/new/tb_demux_decoder.v" \
"../../../gt_ex.srcs/sources_1/new/tb_mux_eth_32.v" \
"../../../gt_ex.srcs/sources_1/new/tb_eth_rx_front_end_top.v" \
"../../../gt_ex.srcs/sources_1/new/stream_input.v" \
"../../../imports/gt_prbs_any.v" \
"../../../gt_ex.srcs/sources_1/new/mac_ip_sniffer.v" \
"../../../gt_ex.srcs/sources_1/new/tb_fso_header_top.v" \
"../../../gt_ex.srcs/sources_1/new/tb_arq_tx_controller.v" \
"../../../gt_ex.srcs/sources_1/new/tb_fso_payload.v" \
"../../../gt_ex.srcs/sources_1/new/tb_idle_MGMT.v" \

vlog -work fifo_generator_v13_2_14  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../ipstatic/simulation/fifo_generator_vlog_beh.v" \

vcom -work fifo_generator_v13_2_14 -93  -incr \
"../../ipstatic/hdl/fifo_generator_v13_2_rfs.vhd" \

vlog -work fifo_generator_v13_2_14  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../ipstatic/hdl/fifo_generator_v13_2_rfs.v" \

vlog -work xil_defaultlib  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../../sda_codec_0.gen/sources_1/ip/serdes_assembler/sim/serdes_assembler.v" \

vcom -work proc_sys_reset_v5_0_17 -93  -incr \
"../../ipstatic/hdl/proc_sys_reset_v5_0_vh_rfs.vhd" \

vcom -work xil_defaultlib -93  -incr \
"../../../gt_ex.gen/sources_1/ip/reset_0/sim/reset_0.vhd" \

vlog -work gtwizard_ultrascale_v1_7_22  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_bit_sync.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gte4_drp_arb.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe4_delay_powergood.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtye4_delay_powergood.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe3_cpll_cal.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe3_cal_freqcnt.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe4_cpll_cal.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe4_cpll_cal_rx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe4_cpll_cal_tx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe4_cal_freqcnt.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtye4_cpll_cal.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtye4_cpll_cal_rx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtye4_cpll_cal_tx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtye4_cal_freqcnt.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_buffbypass_rx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_buffbypass_tx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_reset.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_userclk_rx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_userclk_tx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_userdata_rx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_userdata_tx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_reset_sync.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_reset_inv_sync.v" \

vlog -work xil_defaultlib  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../../gt_ex.gen/sources_1/ip/gt/sim/gtwizard_ultrascale_v1_7_gthe3_channel.v" \
"../../../gt_ex.gen/sources_1/ip/gt/sim/gt_gthe3_channel_wrapper.v" \
"../../../gt_ex.gen/sources_1/ip/gt/sim/gtwizard_ultrascale_v1_7_gthe3_common.v" \
"../../../gt_ex.gen/sources_1/ip/gt/sim/gt_gthe3_common_wrapper.v" \
"../../../gt_ex.gen/sources_1/ip/gt/sim/gt_gtwizard_gthe3.v" \
"../../../gt_ex.gen/sources_1/ip/gt/sim/gt_gtwizard_top.v" \
"../../../gt_ex.gen/sources_1/ip/gt/sim/gt.v" \
"../../../gt_ex.gen/sources_1/ip/gt_vio_0/sim/gt_vio_0.v" \

vlog -work fifo_generator_v13_2_14  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../ipstatic/simulation/fifo_generator_vlog_beh.v" \

vcom -work fifo_generator_v13_2_14 -93  -incr \
"../../ipstatic/hdl/fifo_generator_v13_2_rfs.vhd" \

vlog -work fifo_generator_v13_2_14  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../ipstatic/hdl/fifo_generator_v13_2_rfs.v" \

vlog -work xil_defaultlib  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../../sda_codec_0.gen/sources_1/ip/serdes_framer/sim/serdes_framer.v" \
"../../../gt_ex.srcs/sources_1/new/decoder/assembler.v" \
"../../../gt_ex.srcs/sources_1/new/decoder/assembler_top.v" \
"../../../gt_ex.srcs/sources_1/new/encoder/crc_16.v" \
"../../../gt_ex.srcs/sources_1/new/encoder/crc_32.v" \
"../../../gt_ex.srcs/sources_1/new/decoder/decoder_top.v" \
"../../../gt_ex.srcs/sources_1/new/encoder/encoder_top.v" \
"../../../gt_ex.srcs/sources_1/new/encoder/framer.v" \
"../../../gt_ex.srcs/sources_1/new/encoder/framer_top.v" \
"../../../imports/gt_example_bit_sync.v" \
"../../../imports/gt_example_gtwiz_userclk_rx.v" \
"../../../imports/gt_example_gtwiz_userclk_tx.v" \
"../../../imports/gt_example_init.v" \
"../../../imports/gt_example_reset_sync.v" \
"../../../imports/gt_example_top.v" \
"../../../imports/gt_example_wrapper.v" \
"../../../gt_ex.srcs/sources_1/new/packet_rec.v" \
"../../../gt_ex.srcs/sources_1/new/packet_send.v" \
"../../../gt_ex.srcs/sources_1/new/preamble_sda_dec.v" \
"../../../gt_ex.srcs/sources_1/new/top.v" \
"../../../gt_ex.srcs/sources_1/new/word_align.v" \
"../../../gt_ex.srcs/sources_1/new/xgmii_packet_gen.v" \
"../../../gt_ex.srcs/sources_1/new/tb_x_gth_logic.v" \
"../../../gt_ex.srcs/sources_1/new/tb_Scrambler_LPC.v" \
"../../../gt_ex.srcs/sources_1/new/tb_cdc_logic_gth.v" \
"../../../gt_ex.srcs/sources_1/new/tb_error_inject.v" \
"../../../gt_ex.srcs/sources_1/new/tb_gth64b66b_loopback.v" \
"../../../gt_ex.srcs/sources_1/new/tb_cdc3_rx_gth_logic.v" \
"../../../gt_ex.srcs/sources_1/new/tb_lpc_dec_descrambler.v" \
"../../../gt_ex.srcs/sources_1/new/tb_FEC_Demux.v" \
"../../../gt_ex.srcs/sources_1/new/tb_rs_decoder_rx.v" \
"../../../gt_ex.srcs/sources_1/new/tb_cdc4_logic_gth.v" \
"../../../gt_ex.srcs/sources_1/new/tb_fso_ethernet_deframer.v" \
"../../../gt_ex.srcs/sources_1/new/tb_reassembly_and_backend.v" \
"../../../gt_ex.srcs/sources_1/new/tb_fso_deframer_payload.v" \
"../../../gt_ex.srcs/sources_1/new/tb_FEC_RS.v" \
"../../../gt_ex.srcs/sources_1/new/tb_eth_tx_back_end_top.v" \
"../../../gt_ex.srcs/sources_1/new/tb_fso_ethernet_deframer2.v" \

vlog -work gtwizard_ultrascale_v1_7_22  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_bit_sync.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gte4_drp_arb.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe4_delay_powergood.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtye4_delay_powergood.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe3_cpll_cal.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe3_cal_freqcnt.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe4_cpll_cal.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe4_cpll_cal_rx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe4_cpll_cal_tx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe4_cal_freqcnt.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtye4_cpll_cal.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtye4_cpll_cal_rx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtye4_cpll_cal_tx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtye4_cal_freqcnt.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_buffbypass_rx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_buffbypass_tx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_reset.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_userclk_rx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_userclk_tx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_userdata_rx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_userdata_tx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_reset_sync.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_reset_inv_sync.v" \

vlog -work xil_defaultlib  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_tx_0/ip_0/sim/gtwizard_ultrascale_v1_7_gthe3_channel.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_tx_0/ip_0/sim/eth_10g_pcs_pma_tx_0_gt_gthe3_channel_wrapper.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_tx_0/ip_0/sim/eth_10g_pcs_pma_tx_0_gt_gtwizard_gthe3.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_tx_0/ip_0/sim/eth_10g_pcs_pma_tx_0_gt_gtwizard_top.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_tx_0/ip_0/sim/eth_10g_pcs_pma_tx_0_gt.v" \

vlog -work ten_gig_eth_pcs_pma_v6_0_32  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../ipstatic/hdl/ten_gig_eth_pcs_pma_v6_0_rfs.v" \

vlog -work xil_defaultlib  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_tx_0/synth/eth_10g_pcs_pma_tx_0_ff_synchronizer_rst.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_tx_0/synth/eth_10g_pcs_pma_tx_0_ff_synchronizer.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_tx_0/synth/eth_10g_pcs_pma_tx_0_local_clock_and_reset.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_tx_0/synth/eth_10g_pcs_pma_tx_0_sim_speedup_controller.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_tx_0/synth/eth_10g_pcs_pma_tx_0_cable_pull_logic.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_tx_0/synth/eth_10g_pcs_pma_tx_0_block_32.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_tx_0/synth/eth_10g_pcs_pma_tx_0_support.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_tx_0/synth/eth_10g_pcs_pma_tx_0_shared_clock_and_reset.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_tx_0/synth/gtwizard_ultrascale_v1_7_gthe3_common.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_tx_0/synth/eth_10g_pcs_pma_tx_0_gt_common_wrapper.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_tx_0/synth/eth_10g_pcs_pma_tx_0_gt_common.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_tx_0/synth/eth_10g_pcs_pma_tx_0.v" \

vlog -work fifo_generator_v13_2_14  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../ipstatic/simulation/fifo_generator_vlog_beh.v" \

vcom -work fifo_generator_v13_2_14 -93  -incr \
"../../ipstatic/hdl/fifo_generator_v13_2_rfs.vhd" \

vlog -work fifo_generator_v13_2_14  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../ipstatic/hdl/fifo_generator_v13_2_rfs.v" \

vlog -work xil_defaultlib  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../../sda_codec_0.gen/sources_1/ip/cross_logic_gth_load/sim/cross_logic_gth_load.v" \

vlog -work fifo_generator_v13_2_14  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../ipstatic/simulation/fifo_generator_vlog_beh.v" \

vcom -work fifo_generator_v13_2_14 -93  -incr \
"../../ipstatic/hdl/fifo_generator_v13_2_rfs.vhd" \

vlog -work fifo_generator_v13_2_14  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../ipstatic/hdl/fifo_generator_v13_2_rfs.v" \

vlog -work xil_defaultlib  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../../sda_codec_0.gen/sources_1/ip/cross_logic_gth_head/sim/cross_logic_gth_head.v" \

vlog -work blk_mem_gen_v8_4_12  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../ipstatic/simulation/blk_mem_gen_v8_4.v" \

vlog -work xil_defaultlib  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../../gt_ex.gen/sources_1/ip/bram_rs/sim/bram_rs.v" \

vlog -work fifo_generator_v13_2_14  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../ipstatic/simulation/fifo_generator_vlog_beh.v" \

vcom -work fifo_generator_v13_2_14 -93  -incr \
"../../ipstatic/hdl/fifo_generator_v13_2_rfs.vhd" \

vlog -work fifo_generator_v13_2_14  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../ipstatic/hdl/fifo_generator_v13_2_rfs.v" \

vlog -work xil_defaultlib  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../../sda_codec_0.gen/sources_1/ip/cross_gth_logic/sim/cross_gth_logic.v" \

vlog -work fifo_generator_v13_2_14  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../ipstatic/simulation/fifo_generator_vlog_beh.v" \

vcom -work fifo_generator_v13_2_14 -93  -incr \
"../../ipstatic/hdl/fifo_generator_v13_2_rfs.vhd" \

vlog -work fifo_generator_v13_2_14  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../ipstatic/hdl/fifo_generator_v13_2_rfs.v" \

vlog -work xil_defaultlib  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../../sda_codec_0.gen/sources_1/ip/cross_logic_gth/sim/cross_logic_gth.v" \

vlog -work fifo_generator_v13_2_14  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../ipstatic/simulation/fifo_generator_vlog_beh.v" \

vcom -work fifo_generator_v13_2_14 -93  -incr \
"../../ipstatic/hdl/fifo_generator_v13_2_rfs.vhd" \

vlog -work fifo_generator_v13_2_14  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../ipstatic/hdl/fifo_generator_v13_2_rfs.v" \

vlog -work xil_defaultlib  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../../sda_codec_0.gen/sources_1/ip/cross_gth_logic_load/sim/cross_gth_logic_load.v" \

vlog -work fifo_generator_v13_2_14  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../ipstatic/simulation/fifo_generator_vlog_beh.v" \

vcom -work fifo_generator_v13_2_14 -93  -incr \
"../../ipstatic/hdl/fifo_generator_v13_2_rfs.vhd" \

vlog -work fifo_generator_v13_2_14  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../ipstatic/hdl/fifo_generator_v13_2_rfs.v" \

vlog -work xil_defaultlib  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../../sda_codec_0.gen/sources_1/ip/cross_gth_logic_head/sim/cross_gth_logic_head.v" \

vlog -work gtwizard_ultrascale_v1_7_22  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_bit_sync.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gte4_drp_arb.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe4_delay_powergood.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtye4_delay_powergood.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe3_cpll_cal.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe3_cal_freqcnt.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe4_cpll_cal.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe4_cpll_cal_rx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe4_cpll_cal_tx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gthe4_cal_freqcnt.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtye4_cpll_cal.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtye4_cpll_cal_rx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtye4_cpll_cal_tx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtye4_cal_freqcnt.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_buffbypass_rx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_buffbypass_tx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_reset.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_userclk_rx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_userclk_tx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_userdata_rx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_gtwiz_userdata_tx.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_reset_sync.v" \
"../../ipstatic/hdl/gtwizard_ultrascale_v1_7_reset_inv_sync.v" \

vlog -work xil_defaultlib  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_rx_0/ip_0/sim/gtwizard_ultrascale_v1_7_gthe3_channel.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_rx_0/ip_0/sim/eth_10g_pcs_pma_rx_0_gt_gthe3_channel_wrapper.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_rx_0/ip_0/sim/eth_10g_pcs_pma_rx_0_gt_gtwizard_gthe3.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_rx_0/ip_0/sim/eth_10g_pcs_pma_rx_0_gt_gtwizard_top.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_rx_0/ip_0/sim/eth_10g_pcs_pma_rx_0_gt.v" \

vlog -work ten_gig_eth_pcs_pma_v6_0_32  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../ipstatic/hdl/ten_gig_eth_pcs_pma_v6_0_rfs.v" \

vlog -work xil_defaultlib  -incr -v2k5 "+incdir+../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" "+incdir+../../ipstatic" -l xpm -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib -l ten_gig_eth_pcs_pma_v6_0_32 -l fifo_generator_v13_2_14 -l proc_sys_reset_v5_0_17 -l blk_mem_gen_v8_4_12 \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_rx_0/synth/eth_10g_pcs_pma_rx_0_ff_synchronizer_rst.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_rx_0/synth/eth_10g_pcs_pma_rx_0_ff_synchronizer.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_rx_0/synth/eth_10g_pcs_pma_rx_0_local_clock_and_reset.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_rx_0/synth/eth_10g_pcs_pma_rx_0_sim_speedup_controller.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_rx_0/synth/eth_10g_pcs_pma_rx_0_cable_pull_logic.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_rx_0/synth/eth_10g_pcs_pma_rx_0_block_32.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_rx_0/synth/eth_10g_pcs_pma_rx_0_support.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_rx_0/synth/eth_10g_pcs_pma_rx_0_shared_clock_and_reset.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_rx_0/synth/gtwizard_ultrascale_v1_7_gthe3_common.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_rx_0/synth/eth_10g_pcs_pma_rx_0_gt_common_wrapper.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_rx_0/synth/eth_10g_pcs_pma_rx_0_gt_common.v" \
"../../../gt_ex.gen/sources_1/ip/eth_10g_pcs_pma_rx_0/synth/eth_10g_pcs_pma_rx_0.v" \
"../../../gt_ex.gen/sources_1/ip/clk_wiz_0/clk_wiz_0_clk_wiz.v" \
"../../../gt_ex.gen/sources_1/ip/clk_wiz_0/clk_wiz_0.v" \
"../../../gt_ex.srcs/sources_1/new/FEC_Demux.v" \
"../../../gt_ex.srcs/sources_1/new/FEC_MUX.v" \
"../../../gt_ex.srcs/sources_1/new/arq_ddr4_wrapper.v" \
"../../../gt_ex.srcs/sources_1/new/arq_rx_controller.v" \
"../../../gt_ex.srcs/sources_1/new/arq_rx_reorder_ddr4_wrapper.v" \
"../../../gt_ex.srcs/sources_1/new/arq_tx_controller.v" \
"../../../gt_ex.srcs/sources_1/new/autorun.v" \
"../../../gt_ex.srcs/sources_1/new/rs_codec/chien_search.v" \
"../../../gt_ex.srcs/sources_1/new/decoder/core_rx.v" \
"../../../gt_ex.srcs/sources_1/new/encoder/core_tx.v" \
"../../../gt_ex.srcs/sources_1/new/deframer.v" \
"../../../gt_ex.srcs/sources_1/new/deframer_header.v" \
"../../../gt_ex.srcs/sources_1/new/deframer_payload.v" \
"../../../gt_ex.srcs/sources_1/new/demux_preamble_128.v" \
"../../../gt_ex.srcs/sources_1/new/descrambler.v" \
"../../../gt_ex.srcs/sources_1/new/error_inject.v" \
"../../../gt_ex.srcs/sources_1/new/eth_axis_packet_gen.v" \
"../../../gt_ex.srcs/sources_1/new/eth_mac_packing_tx.v" \
"../../../gt_ex.srcs/sources_1/new/eth_packet_cdc.v" \
"../../../gt_ex.srcs/sources_1/new/eth_preamble_gen.v" \
"../../../gt_ex.srcs/sources_1/new/eth_preamble_remover.v" \
"../../../gt_ex.srcs/sources_1/new/eth_rx_front_end_top.v" \
"../../../gt_ex.srcs/sources_1/new/eth_rx_segment_cdc.v" \
"../../../gt_ex.srcs/sources_1/new/eth_tx_back_end_top.v" \
"../../../gt_ex.srcs/sources_1/new/ethernet_frame_reassembly.v" \
"../../../gt_ex.srcs/sources_1/new/ethernet_fso_framer.v" \
"../../../gt_ex.srcs/sources_1/new/rs_codec/euclid_proc.v" \
"../../../gt_ex.srcs/sources_1/new/rs_codec/forney_math.v" \
"../../../gt_ex.srcs/sources_1/new/frame_demultiplexer.v" \
"../../../gt_ex.srcs/sources_1/new/fso_axis_fifo.v" \
"../../../gt_ex.srcs/sources_1/new/fso_crc_16.v" \
"../../../gt_ex.srcs/sources_1/new/fso_crc_16_checker.v" \
"../../../gt_ex.srcs/sources_1/new/fso_crc_32.v" \
"../../../gt_ex.srcs/sources_1/new/fso_crc_32_checker.v" \
"../../../gt_ex.srcs/sources_1/new/fso_ethernet_deframer.v" \
"../../../gt_ex.srcs/sources_1/new/fso_gth_core_wrapper.v" \
"../../../gt_ex.srcs/sources_1/new/fso_header_top.v" \
"../../../gt_ex.srcs/sources_1/new/fso_idle_generator.v" \
"../../../gt_ex.srcs/sources_1/new/fso_payload.v" \
"../../../gt_ex.srcs/sources_1/new/fso_payload_mux.v" \
"../../../gt_ex.srcs/sources_1/new/fso_payload_top.v" \
"../../../gt_ex.srcs/sources_1/new/gth64b66b_rx.v" \
"../../../gt_ex.srcs/sources_1/new/gth64b66b_tx.v" \
"../../../gt_ex.srcs/sources_1/new/header_generator.v" \
"../../../gt_ex.srcs/sources_1/new/header_parser.v" \
"../../../gt_ex.srcs/sources_1/new/idle_discard.v" \
"../../../gt_ex.srcs/sources_1/new/rs_codec/inverter.v" \
"../../../gt_ex.srcs/sources_1/new/encoder/lpc.v" \
"../../../gt_ex.srcs/sources_1/new/decoder/lpc_dec.v" \
"../../../gt_ex.srcs/sources_1/new/decoder/lpc_dec_top.v" \
"../../../gt_ex.srcs/sources_1/new/encoder/lpc_top.v" \
"../../../gt_ex.srcs/sources_1/new/mgmt_extraction.v" \
"../../../gt_ex.srcs/sources_1/new/mgmt_telemetry_generator.v" \
"../../../gt_ex.srcs/sources_1/new/rs_codec/multiplier.v" \
"../../../gt_ex.srcs/sources_1/new/mux_eth_32.v" \
"../../../gt_ex.srcs/sources_1/new/mux_gearbox_128.v" \
"../../../gt_ex.srcs/sources_1/new/packaging_and_segmentation.v" \
"../../../gt_ex.srcs/sources_1/new/preamble_gen.v" \
"../../../gt_ex.srcs/sources_1/new/preamble_sda_decoder.v" \
"../../../gt_ex.srcs/sources_1/new/rs_codec/rs_decoder.v" \
"../../../gt_ex.srcs/sources_1/new/decoder/rs_decoder_64.v" \
"../../../gt_ex.srcs/sources_1/new/rs_codec/rs_encoder.v" \
"../../../gt_ex.srcs/sources_1/new/encoder/rs_encoder_64.v" \
"../../../gt_ex.srcs/sources_1/new/decoder/rx_gth_logic.v" \
"../../../gt_ex.srcs/sources_1/new/decoder/rx_logic_gth.v" \
"../../../gt_ex.srcs/sources_1/new/encoder/scrambler.v" \
"../../../gt_ex.srcs/sources_1/new/sda_decoder.v" \
"../../../gt_ex.srcs/sources_1/new/sda_encoder.v" \
"../../../gt_ex.srcs/sources_1/new/rs_codec/syndrome_unit.v" \
"../../../gt_ex.srcs/sources_1/new/encoder/x_gth_logic.v" \
"../../../gt_ex.srcs/sources_1/new/encoder/x_logic_gth.v" \
"../../../gt_ex.srcs/sources_1/new/xgmii_rx_parser.v" \
"../../../gt_ex.srcs/sources_1/new/xgmii_tx_encoder.v" \
"../../../gt_ex.srcs/sources_1/new/xgmii_tx_formatter.v" \
"../../../gt_ex.srcs/sources_1/new/SDAOISL10Gto10G_top.v" \
"../../../gt_ex.srcs/sources_1/imports/imports/gth_fso_64b66b_example_wrapper.v" \
"../../../gt_ex.srcs/sources_1/imports/imports/gth_fso_64b66b_gthe3_common_wrapper.v" \
"../../../imports/gt_example_top_sim.v" \

vlog -work xil_defaultlib \
"glbl.v"

