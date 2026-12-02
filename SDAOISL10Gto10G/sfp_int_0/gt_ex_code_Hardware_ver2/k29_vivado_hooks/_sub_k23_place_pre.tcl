namespace eval ::r3lab {}
proc ::r3lab::write {path data} { file mkdir [file dirname $path]; set f [open $path w]; try {puts $f $data} finally {close $f} }
source "/home/williams/Downloads/K23_HYBRID_CLOSURE/kit/runner/ingress_loc.tcl"
::r3lab::loc_a
