
set target_xpr "/home/williams/MYFPGA/FPGA Final/SDAOISL/sfp_int/sfp_int_0/gt_ex_code/gt_ex.xpr"
set ref_k29_xpr "/home/williams/Downloads/K29_FINAL_CLOSURE/project_isolated/gt_ex.xpr"
set h_opt_pre "/home/williams/MYFPGA/FPGA Final/SDAOISL/sfp_int/sfp_int_0/gt_ex_code/k29_vivado_hooks/01_k29_opt_pre.tcl"
set h_place_pre "/home/williams/MYFPGA/FPGA Final/SDAOISL/sfp_int/sfp_int_0/gt_ex_code/k29_vivado_hooks/02_k29_place_pre.tcl"
set h_phys_pre "/home/williams/MYFPGA/FPGA Final/SDAOISL/sfp_int/sfp_int_0/gt_ex_code/k29_vivado_hooks/03_k29_physopt_pre.tcl"
set h_phys_post "/home/williams/MYFPGA/FPGA Final/SDAOISL/sfp_int/sfp_int_0/gt_ex_code/k29_vivado_hooks/04_k29_physopt_post.tcl"
set h_route_post "/home/williams/MYFPGA/FPGA Final/SDAOISL/sfp_int/sfp_int_0/gt_ex_code/k29_vivado_hooks/05_k29_route_post.tcl"
set h_pr_post "/home/williams/MYFPGA/FPGA Final/SDAOISL/sfp_int/sfp_int_0/gt_ex_code/k29_vivado_hooks/06_k29_postroute_physopt_post.tcl"
set extra_rtl_list [list ]
set extra_xdc_list [list ]

# 1. Read exact synth_1 settings from K29 Golden project
set ref_synth_strategy ""
set ref_synth_flatten ""
set ref_synth_fsm ""
set ref_synth_dir ""
if {[file exists $ref_k29_xpr] && [file normalize $ref_k29_xpr] ne [file normalize $target_xpr]} {
    open_project -read_only $ref_k29_xpr
    set rs [get_runs synth_1]
    catch { set ref_synth_strategy [get_property STRATEGY $rs] }
    catch { set ref_synth_flatten  [get_property STEPS.SYNTH_DESIGN.ARGS.FLATTEN_HIERARCHY $rs] }
    catch { set ref_synth_fsm      [get_property STEPS.SYNTH_DESIGN.ARGS.FSM_EXTRACTION $rs] }
    catch { set ref_synth_dir      [get_property STEPS.SYNTH_DESIGN.ARGS.DIRECTIVE $rs] }
    close_project
}

# 2. Open gt_ex_code project and apply everything cleanly (safe with spaces in "FPGA Final"!)
open_project $target_xpr

if {[llength $extra_rtl_list] > 0} {
    add_files -fileset [get_filesets sources_1] -norecurse $extra_rtl_list
}
if {[llength $extra_xdc_list] > 0} {
    add_files -fileset [get_filesets constrs_1] -norecurse $extra_xdc_list
}
catch { update_compile_order -fileset sources_1 }

if {[llength [get_filesets -quiet utils_1]] == 0} {
    create_fileset -constrset utils_1
}
set ufs [get_filesets utils_1]
set hook_list [list $h_opt_pre $h_place_pre $h_phys_pre $h_phys_post $h_route_post $h_pr_post]
add_files -fileset $ufs -norecurse $hook_list

set sr [get_runs synth_1]
if {$ref_synth_strategy ne ""} { catch { set_property STRATEGY $ref_synth_strategy $sr } }
if {$ref_synth_flatten  ne ""} { catch { set_property STEPS.SYNTH_DESIGN.ARGS.FLATTEN_HIERARCHY $ref_synth_flatten $sr } }
if {$ref_synth_fsm      ne ""} { catch { set_property STEPS.SYNTH_DESIGN.ARGS.FSM_EXTRACTION $ref_synth_fsm $sr } }
if {$ref_synth_dir      ne ""} { catch { set_property STEPS.SYNTH_DESIGN.ARGS.DIRECTIVE $ref_synth_dir $sr } }

set ir [get_runs impl_1]
set_property STEPS.OPT_DESIGN.IS_ENABLED                     1                     $ir
set_property STEPS.OPT_DESIGN.ARGS.DIRECTIVE                 "Explore"             $ir
set_property STEPS.PLACE_DESIGN.ARGS.DIRECTIVE               "ExtraNetDelay_high"  $ir
set_property STEPS.PHYS_OPT_DESIGN.IS_ENABLED                1                     $ir
set_property STEPS.PHYS_OPT_DESIGN.ARGS.DIRECTIVE            "AggressiveExplore"   $ir
set_property STEPS.ROUTE_DESIGN.ARGS.DIRECTIVE               "AggressiveExplore"   $ir
set_property STEPS.POST_ROUTE_PHYS_OPT_DESIGN.IS_ENABLED     1                     $ir
set_property STEPS.POST_ROUTE_PHYS_OPT_DESIGN.ARGS.DIRECTIVE "AggressiveExplore"   $ir

foreach prop {
    STEPS.INIT_DESIGN.TCL.PRE STEPS.INIT_DESIGN.TCL.POST
    STEPS.OPT_DESIGN.TCL.PRE STEPS.OPT_DESIGN.TCL.POST
    STEPS.POWER_OPT_DESIGN.TCL.PRE STEPS.POWER_OPT_DESIGN.TCL.POST
    STEPS.PLACE_DESIGN.TCL.PRE STEPS.PLACE_DESIGN.TCL.POST
    STEPS.POST_PLACE_POWER_OPT_DESIGN.TCL.PRE STEPS.POST_PLACE_POWER_OPT_DESIGN.TCL.POST
    STEPS.PHYS_OPT_DESIGN.TCL.PRE STEPS.PHYS_OPT_DESIGN.TCL.POST
    STEPS.ROUTE_DESIGN.TCL.PRE STEPS.ROUTE_DESIGN.TCL.POST
    STEPS.POST_ROUTE_PHYS_OPT_DESIGN.TCL.PRE STEPS.POST_ROUTE_PHYS_OPT_DESIGN.TCL.POST
    STEPS.WRITE_BITSTREAM.TCL.PRE STEPS.WRITE_BITSTREAM.TCL.POST
} {
    catch { set_property $prop "" $ir }
}

# Use [lindex [get_files ...] 0] so paths with spaces ("FPGA Final") unwrap cleanly!
set_property STEPS.OPT_DESIGN.TCL.PRE                  [lindex [get_files [file tail $h_opt_pre]    -of_objects $ufs] 0] $ir
set_property STEPS.PLACE_DESIGN.TCL.PRE                [lindex [get_files [file tail $h_place_pre]  -of_objects $ufs] 0] $ir
set_property STEPS.PHYS_OPT_DESIGN.TCL.PRE             [lindex [get_files [file tail $h_phys_pre]   -of_objects $ufs] 0] $ir
set_property STEPS.PHYS_OPT_DESIGN.TCL.POST            [lindex [get_files [file tail $h_phys_post]  -of_objects $ufs] 0] $ir
set_property STEPS.ROUTE_DESIGN.TCL.POST               [lindex [get_files [file tail $h_route_post] -of_objects $ufs] 0] $ir
set_property STEPS.POST_ROUTE_PHYS_OPT_DESIGN.TCL.POST [lindex [get_files [file tail $h_pr_post]    -of_objects $ufs] 0] $ir

puts "=== K29 INSTALLED TO PRIMARY PROJECT (gt_ex_code) ==="
puts "  TARGET_XPR                  = $target_xpr"
puts "  SYNTH_STRATEGY              = [get_property STRATEGY $sr]"
puts "  OPT_DIRECTIVE               = [get_property STEPS.OPT_DESIGN.ARGS.DIRECTIVE $ir]"
puts "  OPT_TCL_PRE                 = [get_property STEPS.OPT_DESIGN.TCL.PRE $ir]"
puts "  PLACE_DIRECTIVE             = [get_property STEPS.PLACE_DESIGN.ARGS.DIRECTIVE $ir]"
puts "  PLACE_TCL_PRE               = [get_property STEPS.PLACE_DESIGN.TCL.PRE $ir]"
puts "  PHYS_OPT_ENABLED            = [get_property STEPS.PHYS_OPT_DESIGN.IS_ENABLED $ir]"
puts "  PHYS_OPT_DIRECTIVE          = [get_property STEPS.PHYS_OPT_DESIGN.ARGS.DIRECTIVE $ir]"
puts "  PHYS_OPT_TCL_PRE            = [get_property STEPS.PHYS_OPT_DESIGN.TCL.PRE $ir]"
puts "  PHYS_OPT_TCL_POST           = [get_property STEPS.PHYS_OPT_DESIGN.TCL.POST $ir]"
puts "  ROUTE_DIRECTIVE             = [get_property STEPS.ROUTE_DESIGN.ARGS.DIRECTIVE $ir]"
puts "  ROUTE_TCL_POST              = [get_property STEPS.ROUTE_DESIGN.TCL.POST $ir]"
puts "  POST_ROUTE_PHYS_OPT_ENABLED = [get_property STEPS.POST_ROUTE_PHYS_OPT_DESIGN.IS_ENABLED $ir]"
puts "  POST_ROUTE_DIRECTIVE        = [get_property STEPS.POST_ROUTE_PHYS_OPT_DESIGN.ARGS.DIRECTIVE $ir]"
puts "  POST_ROUTE_TCL_POST         = [get_property STEPS.POST_ROUTE_PHYS_OPT_DESIGN.TCL.POST $ir]"
puts "====================================================="

close_project
exit
