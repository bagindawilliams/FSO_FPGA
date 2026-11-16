transcript off
onbreak {quit -force}
onerror {quit -force}
transcript on

vlib work
vlib riviera/gtwizard_ultrascale_v1_7_22
vlib riviera/xil_defaultlib

vmap gtwizard_ultrascale_v1_7_22 riviera/gtwizard_ultrascale_v1_7_22
vmap xil_defaultlib riviera/xil_defaultlib

vlog -work gtwizard_ultrascale_v1_7_22  -incr -v2k5 "+incdir+../../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib \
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

vlog -work xil_defaultlib  -incr -v2k5 "+incdir+../../../../../../../../../../../../2025.2/2025.2/data/rsb/busdef" "+incdir+../../../imports" -l gtwizard_ultrascale_v1_7_22 -l xil_defaultlib \
"../../../gth_fso_64b66b_ex.gen/sources_1/ip/gth_fso_64b66b/sim/gtwizard_ultrascale_v1_7_gthe3_channel.v" \
"../../../gth_fso_64b66b_ex.gen/sources_1/ip/gth_fso_64b66b/sim/gth_fso_64b66b_gthe3_channel_wrapper.v" \
"../../../gth_fso_64b66b_ex.gen/sources_1/ip/gth_fso_64b66b/sim/gth_fso_64b66b_gtwizard_gthe3.v" \
"../../../gth_fso_64b66b_ex.gen/sources_1/ip/gth_fso_64b66b/sim/gth_fso_64b66b_gtwizard_top.v" \
"../../../gth_fso_64b66b_ex.gen/sources_1/ip/gth_fso_64b66b/sim/gth_fso_64b66b.v" \
"../../../gth_fso_64b66b_ex.gen/sources_1/ip/gth_fso_64b66b_vio_0/sim/gth_fso_64b66b_vio_0.v" \
"../../../imports/gth_fso_64b66b_example_bit_sync.v" \
"../../../imports/gth_fso_64b66b_example_checking_64b66b.v" \
"../../../imports/gth_fso_64b66b_example_gtwiz_userclk_rx.v" \
"../../../imports/gth_fso_64b66b_example_gtwiz_userclk_tx.v" \
"../../../imports/gth_fso_64b66b_example_init.v" \
"../../../imports/gth_fso_64b66b_example_reset_sync.v" \
"../../../imports/gth_fso_64b66b_example_stimulus_64b66b.v" \
"../../../imports/gth_fso_64b66b_example_top.v" \
"../../../imports/gth_fso_64b66b_example_wrapper.v" \
"../../../imports/gth_fso_64b66b_gthe3_common_wrapper.v" \
"../../../imports/gth_fso_64b66b_prbs_any.v" \
"../../../imports/gtwizard_ultrascale_v1_7_gthe3_common.v" \
"../../../imports/gth_fso_64b66b_example_top_sim.v" \

vlog -work xil_defaultlib \
"glbl.v"

