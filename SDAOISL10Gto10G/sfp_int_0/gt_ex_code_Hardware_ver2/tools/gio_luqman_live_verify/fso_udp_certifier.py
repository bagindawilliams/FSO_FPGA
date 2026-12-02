#!/usr/bin/env python3
# =============================================================================
# Organization : WiComAI Lab, Kookmin University & ETRI
# Project      : 10G-to-10G LEO Optical Inter-Satellite Link (SDA OISL v2.1.2)
# Author       : Baginda Mi'raj Williamsyah (WiComAI Lab, Kookmin University)
# File Name    : fso_udp_certifier.py
# Description  : Deterministic End-to-End UDP Delivery & NIC Hardware Counter
#                Certifier for the Dual-FPGA Optical Testbed:
#                  PC1 (192.168.10.1, enp1s0f0) <-> FPGA1 <-> FPGA2 <-> PC2 (192.168.10.2)
#                Verifies odd/even payload lengths, Mod-4 alignment, MTU 1500 vs
#                Jumbo payloads, burst vs paced throughput, sequence continuity,
#                per-packet IEEE CRC-32 integrity, and Linux NIC hardware CRC/drop
#                counters (`/sys/class/net/<iface>/statistics/`).
# =============================================================================

import argparse
import json
import socket
import struct
import time
import zlib
from pathlib import Path
from typing import Dict, List


MAGIC = b"FSO10G29"  # 8-byte magic header
HDR_FMT = "!8sIIQII"  # magic(8), run_id(4), seq(4), tx_ns(8), payload_len(4), crc32(4) = 32 bytes
HDR_LEN = struct.calcsize(HDR_FMT)


def read_nic_stats(iface: str = "") -> Dict[str, int]:
    if not iface:
        return {}
    stat_dir = Path(f"/sys/class/net/{iface}/statistics")
    if not stat_dir.is_dir():
        return {}
    keys = (
        "rx_packets", "tx_packets", "rx_bytes", "tx_bytes",
        "rx_crc_errors", "rx_frame_errors", "rx_length_errors",
        "rx_errors", "rx_dropped", "rx_missed_errors",
    )
    out: Dict[str, int] = {}
    for k in keys:
        p = stat_dir / k
        if p.is_file():
            try:
                out[k] = int(p.read_text().strip())
            except ValueError:
                pass
    return out


def diff_stats(before: Dict[str, int], after: Dict[str, int]) -> Dict[str, int]:
    return {k: after.get(k, 0) - before.get(k, 0) for k in after}


def build_packet(run_id: int, seq: int, total_udp_payload: int) -> bytes:
    total_udp_payload = max(total_udp_payload, HDR_LEN)
    body_len = total_udp_payload - HDR_LEN
    # Deterministic pseudo-random body seeded by seq
    pattern = bytes(((seq + i * 37) & 0xFF) for i in range(min(body_len, 256)))
    body = (pattern * ((body_len // len(pattern)) + 1))[:body_len] if body_len > 0 else b""
    crc = zlib.crc32(body) & 0xFFFFFFFF
    hdr = struct.pack(HDR_FMT, MAGIC, run_id, seq, time.time_ns(), body_len, crc)
    return hdr + body


def run_receiver(bind_ip: str, port: int, expected: int, timeout_s: float, iface: str, json_out: str) -> int:
    pre_nic = read_nic_stats(iface)
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 32 * 1024 * 1024)
    sock.bind((bind_ip, port))
    sock.settimeout(timeout_s)

    print(f"[RX READY] Listening on {bind_ip}:{port} (expecting {expected} packets, idle timeout={timeout_s}s)...")
    rx_ok = 0
    crc_bad = 0
    ooo_cnt = 0
    seen_seqs: set[int] = set()
    last_seq = -1
    rx_bytes = 0
    t_first = None
    t_last = None

    while rx_ok + crc_bad < expected:
        try:
            data, addr = sock.recvfrom(65535)
        except socket.timeout:
            if t_first is not None:
                print("[RX INFO] Idle timeout reached after traffic burst.")
                break
            print("[RX TIMEOUT] No packets arrived within timeout window.")
            break
        now_ns = time.time_ns()
        if len(data) < HDR_LEN or data[:8] != MAGIC:
            continue
        if t_first is None:
            t_first = now_ns
            sock.settimeout(min(timeout_s, 2.5))
        t_last = now_ns
        _, run_id, seq, tx_ns, body_len, rx_crc = struct.unpack(HDR_FMT, data[:HDR_LEN])
        body = data[HDR_LEN:]
        calc_crc = zlib.crc32(body) & 0xFFFFFFFF
        if len(body) != body_len or calc_crc != rx_crc:
            crc_bad += 1
            continue
        rx_ok += 1
        rx_bytes += len(data)
        if seq != last_seq + 1 and last_seq >= 0:
            ooo_cnt += 1
        last_seq = seq
        seen_seqs.add(seq)

    sock.close()
    post_nic = read_nic_stats(iface)
    nic_delta = diff_stats(pre_nic, post_nic)

    dur_s = max(((t_last - t_first) / 1e9) if (t_first and t_last and t_last > t_first) else 0.0, 1e-9)
    goodput_mbps = (rx_bytes * 8.0) / (dur_s * 1e6) if rx_ok > 1 else 0.0
    missing = sorted(set(range(expected)) - seen_seqs)
    verdict = "PASS" if (rx_ok == expected and crc_bad == 0) else "FAIL"

    report = {
        "verdict": verdict,
        "expected_packets": expected,
        "received_valid_packets": rx_ok,
        "corrupted_payload_crc_packets": crc_bad,
        "missing_packet_count": len(missing),
        "first_10_missing_seqs": missing[:10],
        "out_of_order_transitions": ooo_cnt,
        "total_udp_payload_bytes": rx_bytes,
        "goodput_mbps": round(goodput_mbps, 3),
        "nic_hardware_counter_delta": nic_delta,
    }
    print(json.dumps(report, indent=2))
    if json_out:
        Path(json_out).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    return 0 if verdict == "PASS" else 1


def run_sender(dst_ip: str, port: int, count: int, sizes: List[int], rate_mbps: float, iface: str) -> int:
    pre_nic = read_nic_stats(iface)
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_SNDBUF, 32 * 1024 * 1024)
    run_id = int(time.time()) & 0xFFFFFFFF

    print(f"[TX START] Sending {count} UDP packets to {dst_ip}:{port} | sizes={sizes} | target_rate={rate_mbps} Mbps")
    t0 = time.perf_counter()
    sent_bytes = 0
    for seq in range(count):
        sz = sizes[seq % len(sizes)]
        pkt = build_packet(run_id, seq, sz)
        sock.sendto(pkt, (dst_ip, port))
        sent_bytes += len(pkt)
        if rate_mbps > 0:
            # Account for 14B MAC + 20B IPv4 + 8B UDP + 4B FCS = 46B L2 overhead
            wire_bits = (sent_bytes + (seq + 1) * 46) * 8.0
            target_elapsed = wire_bits / (rate_mbps * 1e6)
            while (time.perf_counter() - t0) < target_elapsed:
                pass
    elapsed = max(time.perf_counter() - t0, 1e-9)
    sock.close()
    post_nic = read_nic_stats(iface)
    print(json.dumps({
        "tx_completed_packets": count,
        "tx_udp_payload_bytes": sent_bytes,
        "elapsed_sec": round(elapsed, 4),
        "achieved_payload_mbps": round((sent_bytes * 8.0) / (elapsed * 1e6), 3),
        "nic_hardware_counter_delta": diff_stats(pre_nic, post_nic),
    }, indent=2))
    return 0


def run_selftest() -> int:
    import threading
    port = 19929
    sizes = [32, 33, 34, 35, 64, 511, 512, 1470, 1471, 1472]  # Odd, even, Mod-4={0,1,2,3}, & MTU-1500 ceiling!
    count = 200
    rc_holder = [1]

    def _rx():
        rc_holder[0] = run_receiver("127.0.0.1", port, count, 5.0, "", "")

    th = threading.Thread(target=_rx, daemon=True)
    th.start()
    time.sleep(0.15)
    run_sender("127.0.0.1", port, count, sizes, 500.0, "")
    th.join(timeout=6.0)
    return rc_holder[0]


def main() -> None:
    ap = argparse.ArgumentParser(description="FSO 10G Dual-FPGA End-to-End UDP Delivery & NIC Counter Certifier")
    ap.add_argument("--mode", choices=["rx", "tx", "selftest"], default="selftest")
    ap.add_argument("--ip", default="192.168.10.2", help="Bind IP (rx) or Destination IP (tx)")
    ap.add_argument("--port", type=int, default=9999)
    ap.add_argument("--count", type=int, default=1000)
    ap.add_argument("--sizes", default="64,65,66,67,512,1472", help="Comma-separated UDP payload byte sizes")
    ap.add_argument("--rate-mbps", type=float, default=1000.0, help="Paced wire rate in Mbps (0 = unpaced max burst)")
    ap.add_argument("--timeout", type=float, default=10.0)
    ap.add_argument("--iface", default="enp1s0f0", help="Linux NIC interface for hardware error counter check")
    ap.add_argument("--json-out", default="")
    args = ap.parse_args()

    if args.mode == "selftest":
        raise SystemExit(run_selftest())
    sizes = [int(x.strip()) for x in args.sizes.split(",") if x.strip()]
    if args.mode == "rx":
        raise SystemExit(run_receiver(args.ip, args.port, args.count, args.timeout, args.iface, args.json_out))
    raise SystemExit(run_sender(args.ip, args.port, args.count, sizes, args.rate_mbps, args.iface))


if __name__ == "__main__":
    main()
