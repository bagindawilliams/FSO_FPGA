`timescale 1ns / 1ps
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University / ETRI Daejeon
Engineers    : Irzal Zaini & Williamsyah Baginda Miraj
Module Name  : multiplier
Description  : Galois Field GF(2^8) Multiplier Module.
               Computes the product 'r = a * b' over GF(2^8). For max = 255,
               a combinational carryless product is reduced modulo
               F(x) = x^8 + x^7 + x^2 + x + 1 (0x187). No clock cycle is added.
               Other max values retain the original log/antilog implementation
               and its existing parameter-domain limitations.

Revision History:
  - Rev 1.0 (Initial) : GF(2^8) log/antilog multiplier using 0x11D tables.
  - Rev 2.0 (2026-10-27 03:54 KST) : [ETRI Audit Item 2 - SDA OISL Page 37, Sec. 2.6.3.6.3]
    Operates over the rebuilt GF(2^8) tables (alpha_value.mem & decimal_value.mem)
    generated with primitive polynomial F(x) = x^8 + x^7 + x^2 + x + 1 (0x187).
  - Rev 3.0 (2026-11-14 KST) : [Stage 3 Candidate - Combinational GF Arithmetic]
    Replaced cascaded log/antilog lookup arithmetic in the max = 255 branch with
    a carryless product and fixed XOR reduction over 0x187. Preserved module
    ports, combinational latency, zero-product behavior, and the legacy branch
    for max != 255. This change requires Vivado timing and utilization review;
    simulation equivalence does not establish physical timing closure.
===========================================================================
*/

module multiplier #(
    parameter max = 255
)(
    input  wire [7:0] a,
    input  wire [7:0] b,
    output wire [7:0] r
);

    // Rev 3.0: Select the production GF(256) implementation at elaboration.
    generate if (max == 255) begin : gen_poly_187
        // Form the degree-14 carryless product; XOR replaces integer addition.
        wire [14:0] product;
        assign product[0] = (a[0] & b[0]);
        assign product[1] = (a[0] & b[1]) ^ (a[1] & b[0]);
        assign product[2] = (a[0] & b[2]) ^ (a[1] & b[1]) ^ (a[2] & b[0]);
        assign product[3] = (a[0] & b[3]) ^ (a[1] & b[2]) ^ (a[2] & b[1]) ^ (a[3] & b[0]);
        assign product[4] = (a[0] & b[4]) ^ (a[1] & b[3]) ^ (a[2] & b[2]) ^ (a[3] & b[1]) ^ (a[4] & b[0]);
        assign product[5] = (a[0] & b[5]) ^ (a[1] & b[4]) ^ (a[2] & b[3]) ^ (a[3] & b[2]) ^ (a[4] & b[1]) ^ (a[5] & b[0]);
        assign product[6] = (a[0] & b[6]) ^ (a[1] & b[5]) ^ (a[2] & b[4]) ^ (a[3] & b[3]) ^ (a[4] & b[2]) ^ (a[5] & b[1]) ^ (a[6] & b[0]);
        assign product[7] = (a[0] & b[7]) ^ (a[1] & b[6]) ^ (a[2] & b[5]) ^ (a[3] & b[4]) ^ (a[4] & b[3]) ^ (a[5] & b[2]) ^ (a[6] & b[1]) ^ (a[7] & b[0]);
        assign product[8] = (a[1] & b[7]) ^ (a[2] & b[6]) ^ (a[3] & b[5]) ^ (a[4] & b[4]) ^ (a[5] & b[3]) ^ (a[6] & b[2]) ^ (a[7] & b[1]);
        assign product[9] = (a[2] & b[7]) ^ (a[3] & b[6]) ^ (a[4] & b[5]) ^ (a[5] & b[4]) ^ (a[6] & b[3]) ^ (a[7] & b[2]);
        assign product[10] = (a[3] & b[7]) ^ (a[4] & b[6]) ^ (a[5] & b[5]) ^ (a[6] & b[4]) ^ (a[7] & b[3]);
        assign product[11] = (a[4] & b[7]) ^ (a[5] & b[6]) ^ (a[6] & b[5]) ^ (a[7] & b[4]);
        assign product[12] = (a[5] & b[7]) ^ (a[6] & b[6]) ^ (a[7] & b[5]);
        assign product[13] = (a[6] & b[7]) ^ (a[7] & b[6]);
        assign product[14] = (a[7] & b[7]);
        // Reduce x^8 using x^8 = x^7 + x^2 + x + 1 over GF(2).
        // The fixed reduction network preserves the production table mapping.
        assign r[0] = product[0] ^ product[8] ^ product[9] ^ product[10] ^ product[11] ^ product[12] ^ product[13];
        assign r[1] = product[1] ^ product[8] ^ product[14];
        assign r[2] = product[2] ^ product[8] ^ product[10] ^ product[11] ^ product[12] ^ product[13];
        assign r[3] = product[3] ^ product[9] ^ product[11] ^ product[12] ^ product[13] ^ product[14];
        assign r[4] = product[4] ^ product[10] ^ product[12] ^ product[13] ^ product[14];
        assign r[5] = product[5] ^ product[11] ^ product[13] ^ product[14];
        assign r[6] = product[6] ^ product[12] ^ product[14];
        assign r[7] = product[7] ^ product[8] ^ product[9] ^ product[10] ^ product[11] ^ product[12];
    end else begin : gen_legacy_parameter
        // Rev 3.0: Preserve legacy parameter behavior; no new field is defined.
        wire [7:0] alpha_a;
        wire [7:0] alpha_b;
        wire [7:0] alpha_r;

        reg  [7:0] alpha_value   [0:max];
        reg  [7:0] decimal_value [0:max];

        initial begin
            $readmemh("alpha_value.mem", alpha_value);
            $readmemh("decimal_value.mem", decimal_value);
        end

        assign alpha_a = alpha_value[a];
        assign alpha_b = alpha_value[b];
        assign alpha_r = (alpha_a == max || alpha_b == max) ? max : (alpha_a + alpha_b) % max;
        assign r       = decimal_value[alpha_r];

    end endgenerate
endmodule
