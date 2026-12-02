reset_msg_config -severity ERROR -default_severity
if {[llength [get_cells -quiet -hierarchical -filter {IS_BLACKBOX == 1}]]} { implement_debug_core }
set brams [get_cells -quiet -hierarchical -filter {IS_PRIMITIVE == 1 && (REF_NAME == RAMB18E2 || REF_NAME == RAMB36E2 || REF_NAME == FIFO18E2 || REF_NAME == FIFO36E2)}]
if {[llength $brams]} { set_power_opt -exclude_cells $brams }
