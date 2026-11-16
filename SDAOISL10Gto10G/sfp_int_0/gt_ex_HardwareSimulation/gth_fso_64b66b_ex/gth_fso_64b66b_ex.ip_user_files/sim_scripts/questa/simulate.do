onbreak {quit -f}
onerror {quit -f}

vsim  -lib xil_defaultlib gth_fso_64b66b_example_top_sim_opt

set NumericStdNoWarnings 1
set StdArithNoWarnings 1

do {wave.do}

view wave
view structure
view signals

do {gth_fso_64b66b_example_top_sim.udo}

run 1000ns

quit -force
