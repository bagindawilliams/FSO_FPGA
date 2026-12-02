# [K29 GUI Hook 3/7] PHYS_OPT_DESIGN.TCL.PRE
catch { set_param general.maxThreads 8 }
set _k29_nd_adv_nets [get_nets -quiet -hierarchical -filter {NAME =~ "*eff_nd_seq_adv*"}]
if {[llength $_k29_nd_adv_nets] > 0} {
    catch { phys_opt_design -force_replication_on_nets $_k29_nd_adv_nets }
}
