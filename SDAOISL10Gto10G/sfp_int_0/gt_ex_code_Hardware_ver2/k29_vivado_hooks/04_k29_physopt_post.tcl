# [K29 GUI Hook 4/7] PHYS_OPT_DESIGN.TCL.POST
catch { phys_opt_design -directive AggressiveFanoutOpt }
catch { phys_opt_design -clock_opt }
