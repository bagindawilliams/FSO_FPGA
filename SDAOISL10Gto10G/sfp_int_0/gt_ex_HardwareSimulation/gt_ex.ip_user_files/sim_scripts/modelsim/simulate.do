onbreak {quit -f}
onerror {quit -f}

vsim -voptargs="+acc"  -L xil_defaultlib -L xpm -L gtwizard_ultrascale_v1_7_22 -L ten_gig_eth_pcs_pma_v6_0_32 -L fifo_generator_v13_2_14 -L proc_sys_reset_v5_0_17 -L blk_mem_gen_v8_4_12 -L unisims_ver -L unimacro_ver -L secureip -lib xil_defaultlib xil_defaultlib.tb_SDAOISL10Gto10G_top xil_defaultlib.glbl

set NumericStdNoWarnings 1
set StdArithNoWarnings 1

do {wave.do}

view wave
view structure
view signals

do {tb_SDAOISL10Gto10G_top.udo}

run 1000ns

quit -force
