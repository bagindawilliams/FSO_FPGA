# ETRI handover user guide

- **Author:** Baginda Mi'raj Williamsyah (WiComAI Lab, Kookmin University)
- **Organization:** WiComAI Lab, Kookmin University & ETRI
- **Target:** Dual ALINX AXKU062, AMD Kintex UltraScale xcku060-ffva1156-2-i

## Verify the programming files

1. Consult the Stage 04 report and confirm zero failing routed setup, hold and pulse-width endpoints.
2. Verify the bitstream and probes file together using the SHA-256 manifest. This pair includes the time-limited Ethernet PCS/PMA core flagged by Vivado. Confirm that the planned lab session fits the evaluation terms. Production deployment requires a build with the full IP entitlement. In Vivado 2025.2 Hardware Manager, select the matching files for each board and record its serial number, the image hash and test direction. [Programming artifact digests](stage04_physical/programming_artifacts.sha256) · [Vivado license findings](stage04_physical/ip_core_license_status.txt)
3. Connect each NIC to its local FPGA's Ethernet port, then connect the optical transmit and receive paths in both directions. Record the module type, wavelength and measured receive power before the VOA sweep. [Stage 04 report](STAGE_04_HANDOVER_FIX_AND_VIVADO_SIGNOFF_REPORT.md) · [VOA calibration](VOA_AND_OPTICAL_BER_TESTBED_SPEC.md)

For behavioral simulation, select **tb_etri_stage04_handover_signoff** as the **sim_1** top in Vivado and run to completion. The expected verdict is **STAGE04_NATIVE_PASS frames=6 malformed_egress=0 clean_credits=6**.

## Gio and Luqman acceptance run

| Endpoint | IPv4 address | MAC address | Receive port |
| --- | --- | --- | ---: |
| Gio | 192.168.10.1/24 | 1c:fd:08:7b:a7:84 | 49000 |
| Luqman | 192.168.10.2/24 | 1c:fd:08:7b:a6:b0 | 49001 |

1. Set MTU 1500 on both lab NICs. Confirm the NIC interface names and configure reciprocal neighbor entries using the addresses in the table. Confirm PCS and optical preamble lock at both boards.
2. Run the localhost utility self-test. Take a NIC error-counter baseline on both hosts and issue a VIO CLEAR on each FPGA. Start both receivers before starting either sender.
3. Run the commands in separate terminals on the corresponding hosts. Set IFACE to the local NIC interface. UDP payload lengths 32–35 exercise all four XGMII termination lanes. Lengths 468 and 1472 exercise larger frames at MTU 1500.

~~~bash
tool=./tools/gio_luqman_live_verify/fso_udp_certifier.py
python3 "$tool" --mode selftest

# Gio receiver
python3 "$tool" --mode rx --ip 192.168.10.1 --port 49000 --count 1024 \
  --timeout 20 --iface "$IFACE" --json-out gio_rx.json

# Luqman receiver
python3 "$tool" --mode rx --ip 192.168.10.2 --port 49001 --count 1024 \
  --timeout 20 --iface "$IFACE" --json-out luqman_rx.json

# Gio sender
python3 "$tool" --mode tx --ip 192.168.10.2 --port 49001 --count 1024 \
  --sizes 32,33,34,35,468,1472 --rate-mbps 1000 --iface "$IFACE"

# Luqman sender
python3 "$tool" --mode tx --ip 192.168.10.1 --port 49000 --count 1024 \
  --sizes 32,33,34,35,468,1472 --rate-mbps 1000 --iface "$IFACE"
~~~

4. Require 1,024 valid sequence IDs at each receiver, zero missing or corrupt payloads, and zero increases in NIC CRC, frame and length errors. Save both JSON reports and VIO snapshots with the session identifiers.
5. Repeat in each direction with PacketExpert. Capture offered and received counts, VLAN and PRBS verdicts, frame-size distribution and offered rate. For overload runs, reconcile losses against whole-frame ingress drops and check every emitted frame for integrity.
6. Sweep one optical direction at a time using the calibrated VOA. Keep the return feedback path clean. At each settled receive-power plateau, record receive power, elapsed ticks, CRC and ARQ counters, and both host ledgers. Record initial acquisition and relock after optical loss separately.

The hardware admission ceiling is **2,040 L2 bytes including FCS**. At MTU 1500, a 65,507-byte IPv4 UDP payload enters as 45 separately admitted Ethernet fragments.

## 100 MHz VIO measurements

- **probe_out6[19]** enables the page reader. At zero, **probe_in9[11:0]** displays the legacy ACK/NAK snapshot. At one, put the metric ID in **probe_out6[7:2]** and select the slice with **probe_out6[1:0]**.

| Slice | Value |
| --- | --- |
| 0 | Counter bits [11:0] |
| 1 | Counter bits [23:12] |
| 2 | Four zero bits followed by counter bits [31:24] |
| 3 | Status |

Supply a unique request ID in **probe_out7[19:4]** and command **2** (SNAPSHOT) or **3** (CLEAR) in **probe_out7[3:1]**. Toggle **probe_out7[0]** once with the associated command and ID. Poll status and read page 63 for the echoed 16-bit request ID. Wait for one 100 MHz clock after changing page selection. Read the slices and confirm the ID again.

| Status bits | Meaning |
| --- | --- |
| 0 | Boundary request in progress |
| 1 | Published snapshot valid |
| 2 | Selected metric saturated |
| 3 | Source boundary timeout |
| 6:4 | Participating domains in Ethernet/TX/RX bit order |
| 9:7 | FIFO overflow in Ethernet/TX/RX bit order |
| 11:10 | Reserved |

| Metric ID | Counter |
| ---: | --- |
| 0 | 100 MHz measurement-window ticks |
| 1 | RX headers checked |
| 2 | RX header CRC failures |
| 3 | RX DATA payload CRC checks with verified header |
| 4 | RX DATA payload CRC failures with verified header |
| 5 | Local NAKs emitted by RX |
| 6 | Peer NAKs received in verified headers |
| 7 | Fresh TX DATA launches |
| 8 | TX replay launches |
| 9 | Clean Ethernet egress TERM events |
| 10 | Transitions from optical up to LOS or lock loss |
| 63 | Published request ID |

CLEAR starts an epoch after the ordered RX, TX and Ethernet source boundaries. SNAPSHOT freezes the result while live accumulation continues. Source clocks reach the boundary on separate edges. If a clock stops, the request publishes an invalid partial-domain status after approximately 655 µs and remains busy until that source responds. Overflow remains set until master reset. Reject invalid or saturated measurements. The 32-bit time counter saturates after about 42.95 seconds.

Compute recognized-frame FER from matching failure and check counts. Use NIC FCS counters and the UDP ledger to establish socket delivery. The measurement pages do not include an RS correction counter or a known-bit comparator. Physical BER requires an aligned known-pattern test. [VOA testbed specification](VOA_AND_OPTICAL_BER_TESTBED_SPEC.md)

## Reproduce the staging results

~~~bash
export IVERILOG_LOG_DIR="$PWD/codex_stress_suite/logs/stage04_icarus"
export STAGE04_STRICT=1
TIMEOUT_SEC=540 ./scripts/run_fast_iverilog.sh --portable-rx
bash codex_stress_suite/new_torture_benches/run_stage01.sh all
bash codex_stress_suite/new_torture_benches/run_stage01.sh fragments
TRANSPORT_FRAMES=1000 bash codex_stress_suite/new_torture_benches/run_stage02.sh all
bash codex_stress_suite/new_torture_benches/run_stage02.sh unaligned
bash codex_stress_suite/new_torture_benches/run_stage03.sh all
for test in phy mod4 capacity fragments arq dual cdc gnss copper; do
  bash codex_stress_suite/new_torture_benches/run_stage04_xsim.sh "$test"
done
STAGE04_PLACE_DIRECTIVE=Explore ./scripts/run_vivado_timing_check.sh
build_path=$(cat codex_stress_suite/logs/stage04_vivado_signoff_build_path.txt)
SIM_PROJECT="$build_path/gt_ex.xpr" ./scripts/run_vivado_xsim.sh \
  --project-top tb_etri_stage04_handover_signoff
python3 ./scripts/stage04_collect_results.py "$build_path/reports"
~~~

Use XILINX_VIVADO for simulation and VIVADO_BIN for synthesis and implementation when the Vivado 2025.2 toolchain is outside PATH. The timing script copies source inputs into a fresh project and records its directory and input digests. The fragment test creates its veth pair inside a private Linux user and network namespace.
