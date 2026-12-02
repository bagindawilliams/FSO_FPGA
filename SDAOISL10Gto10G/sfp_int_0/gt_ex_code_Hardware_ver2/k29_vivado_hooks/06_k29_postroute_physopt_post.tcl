# [K29 GUI Hook 6/7] POST_ROUTE_PHYS_OPT_DESIGN.TCL.POST (With 4-Round Auto-Finisher!)
catch { set_param general.maxThreads 8 }

catch { phys_opt_design -critical_pin_opt -critical_cell_opt -placement_opt -routing_opt -rewire }
catch { route_design -tns_cleanup }

# Clear pre-place path groups & micro-pblock first
set _k29_both_322_sinks [get_cells -quiet -hierarchical -filter {
    IS_SEQUENTIAL == 1 && (
        NAME =~ "*u_arq_rx_reorder*" ||
        NAME =~ "*u_arq_tx_controller*" ||
        NAME =~ "*u_ethernet_frame_reassembly*stored_pkt_cnt_reg*" ||
        NAME =~ "*u_gth64b66b_rx*good_sync_cnt_reg*"
    )
}]
if {[llength $_k29_both_322_sinks] > 0} {
    catch { group_path -default -to $_k29_both_322_sinks }
}
catch { delete_pblocks [get_pblocks -quiet pblock_k29_gth_sync] }

# Automatic 4-Round Surgical Unroute + Force-Replication Finisher if WNS < 0.000 ns
for {set _k29_it 1} {$_k29_it <= 4} {incr _k29_it} {
    set _k29_cur_wns [get_property SLACK [lindex [get_timing_paths -max_paths 1 -setup] 0]]
    puts [format "INFO: (K29 Auto-Finisher Round #%d) Current WNS = %.3f ns" $_k29_it $_k29_cur_wns]
    if {$_k29_cur_wns >= 0.000} {
        puts "INFO: (K29 Auto-Finisher) FULL TIMING CLOSURE ACHIEVED (WNS >= 0.000 ns)!"
        break
    }

    set _k29_vpaths [get_timing_paths -quiet -max_paths 600 -slack_lesser_than 0.015 -setup]
    set _k29_vsinks [get_cells -quiet -of_objects $_k29_vpaths -filter {IS_SEQUENTIAL == 1}]
    set _k29_vnets [get_nets -quiet -of_objects $_k29_vpaths -filter {
        TYPE != "GLOBAL_CLOCK" && TYPE != "LOCAL_CLOCK" && TYPE != "POWER" && TYPE != "GROUND"
    }]
    if {[llength $_k29_vsinks] > 0} {
        catch { group_path -name K29_TAIL_FINISH -to $_k29_vsinks -weight 8 -critical_range 0.15 }
    }
    if {[llength $_k29_vnets] > 0} {
        puts [format "INFO: (K29 Auto-Finisher Round #%d) Surgically unrouting %d nets..." $_k29_it [llength $_k29_vnets]]
        catch { route_design -unroute -nets $_k29_vnets }
        set _k29_rep [list]
        foreach _n $_k29_vnets {
            if {[llength [get_pins -quiet -leaf -of_objects $_n]] >= 6} {
                lappend _k29_rep $_n
            }
        }
        if {[llength $_k29_rep] > 0} {
            catch { phys_opt_design -force_replication_on_nets [get_nets $_k29_rep] }
        }
    }
    catch { route_design -directive Explore }
    catch { route_design -tns_cleanup }
    catch { phys_opt_design -directive AggressiveExplore }
    catch { phys_opt_design -critical_pin_opt -critical_cell_opt -placement_opt -routing_opt -rewire }
    catch { route_design -tns_cleanup }
    if {[llength $_k29_vsinks] > 0} {
        catch { group_path -default -to $_k29_vsinks }
    }
}
