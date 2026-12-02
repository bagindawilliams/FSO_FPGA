#!/usr/bin/env bash
set -euo pipefail
BDIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROD="/home/williams/MYFPGA/FPGA Final/SDAOISL/sfp_int/sfp_int_0/gt_ex_code"
echo "[ROLLBACK] Restoring pre-Stage-04 sources and gt_ex.xpr..."
tar -xzf "$BDIR/pre_stage04_sources_and_xpr_backup.tar.gz" -C "$PROD"
rm -f "$PROD/gt_ex.srcs/sim_1/new/tb_etri_stage04_handover_signoff.v"
rm -f "$PROD/gt_ex.srcs/sources_1/new/stage04_vio_telemetry.v"
echo "[ROLLBACK] Restored cleanly to pre-Stage-04 state."
