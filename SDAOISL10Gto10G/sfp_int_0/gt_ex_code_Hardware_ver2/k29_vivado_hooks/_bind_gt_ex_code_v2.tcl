
set target_xpr "/home/williams/MYFPGA/FPGA Final/SDAOISL/sfp_int/sfp_int_0/gt_ex_code/gt_ex.xpr"
set ref_k29_xpr "/home/williams/Downloads/K29_FINAL_CLOSURE/project_isolated/gt_ex.xpr"
set h_opt_pre "/home/williams/MYFPGA/FPGA Final/SDAOISL/sfp_int/sfp_int_0/gt_ex_code/k29_vivado_hooks/01_k29_opt_pre.tcl"
set h_place_pre "/home/williams/MYFPGA/FPGA Final/SDAOISL/sfp_int/sfp_int_0/gt_ex_code/k29_vivado_hooks/02_k29_place_pre.tcl"
set h_phys_pre "/home/williams/MYFPGA/FPGA Final/SDAOISL/sfp_int/sfp_int_0/gt_ex_code/k29_vivado_hooks/03_k29_physopt_pre.tcl"
set h_phys_post "/home/williams/MYFPGA/FPGA Final/SDAOISL/sfp_int/sfp_int_0/gt_ex_code/k29_vivado_hooks/04_k29_physopt_post.tcl"
set h_route_post "/home/williams/MYFPGA/FPGA Final/SDAOISL/sfp_int/sfp_int_0/gt_ex_code/k29_vivado_hooks/05_k29_route_post.tcl"
set h_pr_post "/home/williams/MYFPGA/FPGA Final/SDAOISL/sfp_int/sfp_int_0/gt_ex_code/k29_vivado_hooks/06_k29_postroute_physopt_post.tcl"
set h_bit_post "/home/williams/MYFPGA/FPGA Final/SDAOISL/sfp_int/sfp_int_0/gt_ex_code/k29_vivado_hooks/07_k29_write_ltx_post.tcl"
set extra_rtl_list [list ]
set extra_xdc_list [list ]
set auto_run_full 1

set_param general.maxThreads 8

# 1. Read exact synth strategy/args from K29 reference project (whatever its active synth run is named!)
set ref_synth_flow "Vivado Synthesis 2025"
set ref_impl_flow  "Vivado Implementation 2025"
set ref_synth_strategy "Vivado Synthesis Defaults"
set ref_synth_flatten ""
set ref_synth_fsm ""
set ref_synth_dir ""
if {[file exists $ref_k29_xpr] && [file normalize $ref_k29_xpr] ne [file normalize $target_xpr]} {
    open_project -read_only $ref_k29_xpr
    set rs [current_run -synthesis]
    if {[llength $rs] == 0} { set rs [lindex [get_runs -filter {IS_SYNTHESIS == 1}] 0] }
    if {[llength $rs] > 0} {
        catch { set ref_synth_flow     [get_property FLOW $rs] }
        catch { set ref_synth_strategy [get_property STRATEGY $rs] }
        catch { set ref_synth_flatten  [get_property STEPS.SYNTH_DESIGN.ARGS.FLATTEN_HIERARCHY $rs] }
        catch { set ref_synth_fsm      [get_property STEPS.SYNTH_DESIGN.ARGS.FSM_EXTRACTION $rs] }
        catch { set ref_synth_dir      [get_property STEPS.SYNTH_DESIGN.ARGS.DIRECTIVE $rs] }
    }
    set ri [current_run -implementation]
    if {[llength $ri] > 0} {
        catch { set ref_impl_flow [get_property FLOW $ri] }
    }
    close_project
}

# 2. Open primary project `gt_ex_code`
open_project $target_xpr
set part_name [get_property PART [current_project]]

# Grab existing synthesis/implementation flow strings directly from current_run in gt_ex_code so Vivado version matches 100%!
set cur_s [current_run -synthesis]
if {[llength $cur_s] > 0} { catch { set ref_synth_flow [get_property FLOW $cur_s] } }
set cur_i [current_run -implementation]
if {[llength $cur_i] > 0} { catch { set ref_impl_flow [get_property FLOW $cur_i] } }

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
set hook_list [list $h_opt_pre $h_place_pre $h_phys_pre $h_phys_post $h_route_post $h_pr_post $h_bit_post]
add_files -fileset $ufs -norecurse $hook_list

# 3. Create (or reset/reconfigure) dedicated `k29_synth` & `k29_impl` runs AND make them ACTIVE (`current_run`)!
#    (Look at screenshot: previously `k16_synth_...` and `k16_impl_...` were active!)
if {[llength [get_runs -quiet k29_synth]] == 0} {
    create_run k29_synth -flow $ref_synth_flow -strategy $ref_synth_strategy
}
set sr [get_runs k29_synth]
catch { set_property PART $part_name $sr }
catch { set_property CONSTRSET constrs_1 $sr }
if {$ref_synth_strategy ne ""} { catch { set_property STRATEGY $ref_synth_strategy $sr } }
if {$ref_synth_flatten  ne ""} { catch { set_property STEPS.SYNTH_DESIGN.ARGS.FLATTEN_HIERARCHY $ref_synth_flatten $sr } }
if {$ref_synth_fsm      ne ""} { catch { set_property STEPS.SYNTH_DESIGN.ARGS.FSM_EXTRACTION $ref_synth_fsm $sr } }
if {$ref_synth_dir      ne ""} { catch { set_property STEPS.SYNTH_DESIGN.ARGS.DIRECTIVE $ref_synth_dir $sr } }

if {[llength [get_runs -quiet k29_impl]] == 0} {
    create_run k29_impl -parent_run k29_synth -flow $ref_impl_flow
}
set ir [get_runs k29_impl]
catch { set_property PART $part_name $ir }
catch { set_property CONSTRSET constrs_1 $ir }

proc apply_k29_impl_props {run_obj ufs h_opt_pre h_place_pre h_phys_pre h_phys_post h_route_post h_pr_post h_bit_post} {
    # Disable incremental implementation if previously inherited
    catch { set_property AUTO_INCREMENTAL_CHECKPOINT 0 $run_obj }
    catch { set_property INCREMENTAL_CHECKPOINT "" $run_obj }

    set_property STEPS.OPT_DESIGN.IS_ENABLED                     1                     $run_obj
    set_property STEPS.OPT_DESIGN.ARGS.DIRECTIVE                 "Explore"             $run_obj
    set_property STEPS.PLACE_DESIGN.ARGS.DIRECTIVE               "ExtraNetDelay_high"  $run_obj
    set_property STEPS.PHYS_OPT_DESIGN.IS_ENABLED                1                     $run_obj
    set_property STEPS.PHYS_OPT_DESIGN.ARGS.DIRECTIVE            "AggressiveExplore"   $run_obj
    set_property STEPS.ROUTE_DESIGN.ARGS.DIRECTIVE               "AggressiveExplore"   $run_obj
    set_property STEPS.POST_ROUTE_PHYS_OPT_DESIGN.IS_ENABLED     1                     $run_obj
    set_property STEPS.POST_ROUTE_PHYS_OPT_DESIGN.ARGS.DIRECTIVE "AggressiveExplore"   $run_obj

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
        catch { set_property $prop "" $run_obj }
    }

    set_property STEPS.OPT_DESIGN.TCL.PRE                  [lindex [get_files [file tail $h_opt_pre]    -of_objects $ufs] 0] $run_obj
    set_property STEPS.PLACE_DESIGN.TCL.PRE                [lindex [get_files [file tail $h_place_pre]  -of_objects $ufs] 0] $run_obj
    set_property STEPS.PHYS_OPT_DESIGN.TCL.PRE             [lindex [get_files [file tail $h_phys_pre]   -of_objects $ufs] 0] $run_obj
    set_property STEPS.PHYS_OPT_DESIGN.TCL.POST            [lindex [get_files [file tail $h_phys_post]  -of_objects $ufs] 0] $run_obj
    set_property STEPS.ROUTE_DESIGN.TCL.POST               [lindex [get_files [file tail $h_route_post] -of_objects $ufs] 0] $run_obj
    set_property STEPS.POST_ROUTE_PHYS_OPT_DESIGN.TCL.POST [lindex [get_files [file tail $h_pr_post]    -of_objects $ufs] 0] $run_obj
    set_property STEPS.WRITE_BITSTREAM.TCL.POST            [lindex [get_files [file tail $h_bit_post]   -of_objects $ufs] 0] $run_obj
}

apply_k29_impl_props $ir $ufs $h_opt_pre $h_place_pre $h_phys_pre $h_phys_post $h_route_post $h_pr_post $h_bit_post

# Set `k29_synth` and `k29_impl` as THE ACTIVE RUNS in Vivado GUI (`Project Summary` & `Design Runs`)!
current_run -synthesis $sr
current_run -implementation $ir

puts "=== K29 ACTIVE RUNS CONFIGURED IN gt_ex_code ==="
puts "  ACTIVE_SYNTH_RUN            = [current_run -synthesis]"
puts "  ACTIVE_IMPL_RUN             = [current_run -implementation]"
puts "  OPT_DIRECTIVE               = [get_property STEPS.OPT_DESIGN.ARGS.DIRECTIVE $ir]"
puts "  OPT_TCL_PRE                 = [get_property STEPS.OPT_DESIGN.TCL.PRE $ir]"
puts "  PLACE_DIRECTIVE             = [get_property STEPS.PLACE_DESIGN.ARGS.DIRECTIVE $ir]"
puts "  PLACE_TCL_PRE               = [get_property STEPS.PLACE_DESIGN.TCL.PRE $ir]"
puts "  PHYS_OPT_DIRECTIVE          = [get_property STEPS.PHYS_OPT_DESIGN.ARGS.DIRECTIVE $ir]"
puts "  PHYS_OPT_TCL_PRE            = [get_property STEPS.PHYS_OPT_DESIGN.TCL.PRE $ir]"
puts "  PHYS_OPT_TCL_POST           = [get_property STEPS.PHYS_OPT_DESIGN.TCL.POST $ir]"
puts "  ROUTE_DIRECTIVE             = [get_property STEPS.ROUTE_DESIGN.ARGS.DIRECTIVE $ir]"
puts "  ROUTE_TCL_POST              = [get_property STEPS.ROUTE_DESIGN.TCL.POST $ir]"
puts "  POST_ROUTE_DIRECTIVE        = [get_property STEPS.POST_ROUTE_PHYS_OPT_DESIGN.ARGS.DIRECTIVE $ir]"
puts "  POST_ROUTE_TCL_POST         = [get_property STEPS.POST_ROUTE_PHYS_OPT_DESIGN.TCL.POST $ir]"
puts "  WRITE_BITSTREAM_TCL_POST    = [get_property STEPS.WRITE_BITSTREAM.TCL.POST $ir]"
puts "================================================"

# Optional full execution right inside `gt_ex_code` so GUI opens with green `write_bitstream Complete!`!
if {$auto_run_full == 1} {
    puts "=== (AUTO-RUN START) Executing k29_synth -> k29_impl -> write_bitstream inside gt_ex_code ==="
    catch { reset_run k29_synth }
    launch_runs k29_impl -to_step write_bitstream -jobs 8
    wait_on_run k29_impl
    puts "=== (AUTO-RUN DONE) Status=[get_property STATUS [get_runs k29_impl]] | WNS=[get_property STATS.WNS [get_runs k29_impl]] | TNS=[get_property STATS.TNS [get_runs k29_impl]] ==="
}

close_project
exit
