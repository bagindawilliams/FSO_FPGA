# Author: Baginda Mi'raj Williamsyah (WiComAI Lab, Kookmin University)
# [K29 GUI Hook 2/7] PLACE_DESIGN.TCL.PRE (Isolated `source` so `return` NEVER skips ClockRoots!)
catch { set_param general.maxThreads 8 }
set _k29_hdir [file dirname [file normalize [info script]]]
namespace eval ::r3lab {}
source [file join $_k29_hdir _sub_ingress_loc.tcl]
::r3lab::loc_a
puts "INFO: (K29 Hook2) Fixed the ingress packet FIFO at RAMB36_X4Y28"

# --- Always Enforce K23/K29 Golden USER_CLOCK_ROOTs ---
set _k29_rx_net [get_nets -quiet u_fso_gth_core/rx0_clk]
if {[llength $_k29_rx_net] == 0} {
    set _k29_rx_net [get_nets -quiet -of_objects [get_pins -quiet u_fso_gth_core/u_bufg_gt_rx/O]]
}
if {[llength $_k29_rx_net] > 0} {
    catch { set_property USER_CLOCK_ROOT X2Y2 $_k29_rx_net }
    puts "INFO: (K29 Hook2) Enforced USER_CLOCK_ROOT=X2Y2 on rx0_clk"
}

set _k29_tx_net [get_nets -quiet -of_objects [get_pins -quiet u_fso_gth_core/u_bufg_gt_tx/O]]
if {[llength $_k29_tx_net] > 0} {
    catch { set_property USER_CLOCK_ROOT X3Y1 $_k29_tx_net }
    puts "INFO: (K29 Hook2) Enforced USER_CLOCK_ROOT=X3Y1 on tx0_clk"
}

set _k29_c200_net [get_nets -quiet -of_objects [get_pins -quiet u_clk_wiz_0/inst/clkout2_buf/O]]
if {[llength $_k29_c200_net] > 0} {
    catch { set_property USER_CLOCK_ROOT X2Y2 $_k29_c200_net }
    puts "INFO: (K29 Hook2) Enforced USER_CLOCK_ROOT=X2Y2 on clk_out2_200m"
}

# --- GTH RX Sync Micro-Pblock + 322 MHz Critical Path Weighting ---
set _k29_gth_sync_cells [get_cells -quiet -hierarchical -filter {
    IS_PRIMITIVE == 1 && (
        NAME =~ "*u_gth64b66b_rx*good_sync_cnt*" ||
        NAME =~ "*u_gth64b66b_rx*gt_rxgearboxslip*"
    )
}]
if {[llength $_k29_gth_sync_cells] > 0} {
    catch {
        if {[llength [get_pblocks -quiet pblock_k29_gth_sync]] == 0} { create_pblock pblock_k29_gth_sync }
        resize_pblock pblock_k29_gth_sync -add {SLICE_X132Y150:SLICE_X136Y156}
        set_property IS_SOFT 1 [get_pblocks pblock_k29_gth_sync]
        add_cells_to_pblock pblock_k29_gth_sync $_k29_gth_sync_cells
    }
}

set _k29_both_322_sinks [get_cells -quiet -hierarchical -filter {
    IS_SEQUENTIAL == 1 && (
        NAME =~ "*u_arq_rx_reorder*" ||
        NAME =~ "*u_arq_tx_controller*" ||
        NAME =~ "*u_ethernet_frame_reassembly*stored_pkt_cnt_reg*" ||
        NAME =~ "*u_gth64b66b_rx*good_sync_cnt_reg*"
    )
}]
if {[llength $_k29_both_322_sinks] > 0} {
    catch { group_path -name K29_322M_CRIT -to $_k29_both_322_sinks -weight 4 -critical_range 0.25 }
}
