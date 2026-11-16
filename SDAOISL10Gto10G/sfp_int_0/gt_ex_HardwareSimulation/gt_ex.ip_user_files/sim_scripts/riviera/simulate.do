transcript off
onbreak {quit -force}
onerror {quit -force}
transcript on

asim +access +r +m+tb_SDAOISL10Gto10G_top  -L xil_defaultlib -L xpm -L gtwizard_ultrascale_v1_7_22 -L ten_gig_eth_pcs_pma_v6_0_32 -L fifo_generator_v13_2_14 -L proc_sys_reset_v5_0_17 -L blk_mem_gen_v8_4_12 -L unisims_ver -L unimacro_ver -L secureip -O5 xil_defaultlib.tb_SDAOISL10Gto10G_top xil_defaultlib.glbl

do {tb_SDAOISL10Gto10G_top.udo}

run 1000ns

endsim

quit -force
