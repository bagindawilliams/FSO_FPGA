# Author: Baginda Mi'raj Williamsyah (WiComAI Lab, Kookmin University)
# Revision History:
#   Stage 04: Make the K29 ingress BRAM placement helper portable.
proc ::r3lab::check_leaf {cell dir} {
    set trace {}
    set expected {}
    set complete 1
    foreach name {CLKARDCLK CLKBWRCLK} {
        set pin [get_pins -quiet -of_objects $cell -filter "REF_PIN_NAME == $name"]
        if {[llength $pin] != 1} {lappend trace "$name PIN_COUNT=[llength $pin]"; set complete 0; continue}
        set sites [get_site_pins -quiet -of_objects $pin]
        if {![llength $sites]} {set complete 0}
        foreach site $sites {
            set leaves {}
            set nets [get_nets -quiet -of_objects $site]
            if {![llength $nets]} {set nets [get_nets -quiet -of_objects $pin]}
            foreach net $nets {
                foreach pip [get_pips -of_objects $net -to $site] {
                    # Capture the tile and the physical leaf output. Compare all site pins.
                    if {[regexp {^([^/]+)/.*->>(CLK_BUFCE_LEAF_[^ ]+_CLK_OUT[0-9]+)$} $pip -> tile output]} {
                        lappend leaves $tile/$output
                    }
                }
            }
            set leaves [lsort -unique $leaves]
            lappend trace "$name $site leaves=$leaves"
            if {[llength $leaves] != 1} {set complete 0} else {lappend expected [lindex $leaves 0]}
        }
    }
    write [file join $dir clock_leaf.txt] [join $trace \n]
    if {!$complete} {return UNKNOWN}
    if {[llength [lsort -unique $expected]] == 1} {return SAME}
    return SPLIT
}

proc ::r3lab::ingress_cell {} {
    set name front_end_inst/ingress_admission.guard/data_queue/gnuram_async_fifo.xpm_fifo_base_inst/gen_sdpram.xpm_memory_base_inst/gen_wr_a.gen_word_narrow.mem_reg_bram_1
    set cell [get_cells -quiet $name]
    if {[llength $cell] != 1 || [get_property REF_NAME $cell] ne "RAMB36E2"} {
        error "Cannot identify the ingress BRAM for RAMB36_X4Y28: $name"
    }
    return $cell
}
proc ::r3lab::loc_a {} {
    set cell [ingress_cell]
    set site RAMB36_X4Y28
    if {[llength [get_sites -quiet $site]] != 1} {error "Target site is unavailable: $site"}
    if {[get_property IS_LOC_FIXED $cell] && [get_property LOC $cell] ne $site} {error "Conflicting fixed site: $cell"}
    set rule [get_drc_checks PDCN-2743]
    if {[llength $rule]!=1 || ![get_property IS_ENABLED $rule] || [get_property SEVERITY $rule] ne "Error"} {error "Unexpected configuration for DRC PDCN-2743"}
    set_property LOC $site $cell
}
proc ::r3lab::check_pdcn {dir} {
    report_drc -checks [get_drc_checks PDCN-2743] -file [file join $dir PDCN.rpt]
    return [llength [get_drc_violations -quiet -filter {NAME =~ "PDCN-2743#*"}]]
}
proc ::r3lab::verify_loc_a {dir} {
    set cell [ingress_cell]
    set pdcn [check_pdcn $dir]
    set leaf [check_leaf $cell $dir]
    write [file join $dir ingress_clock.txt] [join [list "LOC=[get_property LOC $cell]" "CLOCK_DOMAINS=[get_property CLOCK_DOMAINS $cell]" "LEAF=$leaf" "PDCN=$pdcn"] "\n"]
}
