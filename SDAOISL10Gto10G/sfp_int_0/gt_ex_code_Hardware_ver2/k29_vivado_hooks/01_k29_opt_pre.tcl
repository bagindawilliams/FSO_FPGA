# Author: Baginda Mi'raj Williamsyah (WiComAI Lab, Kookmin University)
# [K29 GUI Hook 1/7] OPT_DESIGN.TCL.PRE
catch { set_param general.maxThreads 8 }
set _k29_hdir [file dirname [file normalize [info script]]]
if {[file exists "$_k29_hdir/_sub_k23_opt_pre.tcl"]} {
    catch { source "$_k29_hdir/_sub_k23_opt_pre.tcl" }
}
