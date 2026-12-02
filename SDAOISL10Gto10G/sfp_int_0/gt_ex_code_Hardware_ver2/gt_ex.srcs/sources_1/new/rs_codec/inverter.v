`timescale 1ns / 1ps
/*
===========================================================================
Company      : WiComAI Lab, Kookmin University
Engineers    : Williamsyah Baginda Miraj & Giovanni Dwi
Module Name  : inverter
Description  : Galois Field GF(2^8) Multiplicative Inverse Lookup Unit.
               Computes (data_in)^(-1) = alpha^((255 - log_alpha(data_in)) mod 255)
               using a direct combinational truth table for max = 255.
               The table matches the production GF(2^8) polynomial 0x187.
               The established zero convention maps 0 to 0, and 1 maps to 1.
               Other max values retain the original log/antilog implementation
               and its existing parameter-domain limitations.

Revision History:
  - Rev 1.0 (Initial) : Baseline GF(2^8) inverter over 0x11D tables.
  - Rev 2.0 (2026-10-27 03:54 KST) : [ETRI Audit Item 2 - SDA OISL Page 37, Sec. 2.6.3.6.3]
    Updated lookup tables to GF(2^8) primitive polynomial F(x) = x^8 + x^7 + x^2 + x + 1 (0x187).
  - Rev 2.3 (2026-10-29 12:39 KST) : [Audit Fix F03 - Modulo-255 Inverse for Unity (a = 8'h01)]
    Preserved original module structure and parameter max = 255. Fixed exponent wrap
    when b == 8'd0 (data_in == 8'd1) so c = 8'd0 (alpha^0 = 8'h01 instead of indexing 
    decimal_value[255] = 8'h00) and mapped data_in == 8'd0 to 8'd0.
  - Rev 3.0 (2026-11-14 KST) : [Stage 3 Candidate - Direct Inverse Lookup]
    Collapsed the production max = 255 log/subtract/antilog chain into a direct
    256-entry combinational inverse table. Preserved ports, cycle behavior,
    the zero convention, the unity result, and the legacy max != 255 branch.
    Unknown input values remain unknown in simulation. Post-route timing and
    resource utilization must be measured before this candidate is accepted.
===========================================================================
*/

module inverter # (parameter max = 255) (
    input   [7:0]   data_in,
    output  [7:0]   data_out
);

    // Rev 3.0: The complete truth table avoids a cascaded arithmetic lookup path.
    generate if (max == 255) begin : gen_inverse_187
        reg [7:0] inverse_value;
        always @* begin
            case (data_in)
                8'h00: inverse_value = 8'h00;
                8'h01: inverse_value = 8'h01;
                8'h02: inverse_value = 8'hc3;
                8'h03: inverse_value = 8'h82;
                8'h04: inverse_value = 8'ha2;
                8'h05: inverse_value = 8'h7e;
                8'h06: inverse_value = 8'h41;
                8'h07: inverse_value = 8'h5a;
                8'h08: inverse_value = 8'h51;
                8'h09: inverse_value = 8'h36;
                8'h0a: inverse_value = 8'h3f;
                8'h0b: inverse_value = 8'hac;
                8'h0c: inverse_value = 8'he3;
                8'h0d: inverse_value = 8'h68;
                8'h0e: inverse_value = 8'h2d;
                8'h0f: inverse_value = 8'h2a;
                8'h10: inverse_value = 8'heb;
                8'h11: inverse_value = 8'h9b;
                8'h12: inverse_value = 8'h1b;
                8'h13: inverse_value = 8'h35;
                8'h14: inverse_value = 8'hdc;
                8'h15: inverse_value = 8'h1e;
                8'h16: inverse_value = 8'h56;
                8'h17: inverse_value = 8'ha5;
                8'h18: inverse_value = 8'hb2;
                8'h19: inverse_value = 8'h74;
                8'h1a: inverse_value = 8'h34;
                8'h1b: inverse_value = 8'h12;
                8'h1c: inverse_value = 8'hd5;
                8'h1d: inverse_value = 8'h64;
                8'h1e: inverse_value = 8'h15;
                8'h1f: inverse_value = 8'hdd;
                8'h20: inverse_value = 8'hb6;
                8'h21: inverse_value = 8'h4b;
                8'h22: inverse_value = 8'h8e;
                8'h23: inverse_value = 8'hfb;
                8'h24: inverse_value = 8'hce;
                8'h25: inverse_value = 8'he9;
                8'h26: inverse_value = 8'hd9;
                8'h27: inverse_value = 8'ha1;
                8'h28: inverse_value = 8'h6e;
                8'h29: inverse_value = 8'hdb;
                8'h2a: inverse_value = 8'h0f;
                8'h2b: inverse_value = 8'h2c;
                8'h2c: inverse_value = 8'h2b;
                8'h2d: inverse_value = 8'h0e;
                8'h2e: inverse_value = 8'h91;
                8'h2f: inverse_value = 8'hf1;
                8'h30: inverse_value = 8'h59;
                8'h31: inverse_value = 8'hd7;
                8'h32: inverse_value = 8'h3a;
                8'h33: inverse_value = 8'hf4;
                8'h34: inverse_value = 8'h1a;
                8'h35: inverse_value = 8'h13;
                8'h36: inverse_value = 8'h09;
                8'h37: inverse_value = 8'h50;
                8'h38: inverse_value = 8'ha9;
                8'h39: inverse_value = 8'h63;
                8'h3a: inverse_value = 8'h32;
                8'h3b: inverse_value = 8'hf5;
                8'h3c: inverse_value = 8'hc9;
                8'h3d: inverse_value = 8'hcc;
                8'h3e: inverse_value = 8'had;
                8'h3f: inverse_value = 8'h0a;
                8'h40: inverse_value = 8'h5b;
                8'h41: inverse_value = 8'h06;
                8'h42: inverse_value = 8'he6;
                8'h43: inverse_value = 8'hf7;
                8'h44: inverse_value = 8'h47;
                8'h45: inverse_value = 8'hbf;
                8'h46: inverse_value = 8'hbe;
                8'h47: inverse_value = 8'h44;
                8'h48: inverse_value = 8'h67;
                8'h49: inverse_value = 8'h7b;
                8'h4a: inverse_value = 8'hb7;
                8'h4b: inverse_value = 8'h21;
                8'h4c: inverse_value = 8'haf;
                8'h4d: inverse_value = 8'h53;
                8'h4e: inverse_value = 8'h93;
                8'h4f: inverse_value = 8'hff;
                8'h50: inverse_value = 8'h37;
                8'h51: inverse_value = 8'h08;
                8'h52: inverse_value = 8'hae;
                8'h53: inverse_value = 8'h4d;
                8'h54: inverse_value = 8'hc4;
                8'h55: inverse_value = 8'hd1;
                8'h56: inverse_value = 8'h16;
                8'h57: inverse_value = 8'ha4;
                8'h58: inverse_value = 8'hd6;
                8'h59: inverse_value = 8'h30;
                8'h5a: inverse_value = 8'h07;
                8'h5b: inverse_value = 8'h40;
                8'h5c: inverse_value = 8'h8b;
                8'h5d: inverse_value = 8'h9d;
                8'h5e: inverse_value = 8'hbb;
                8'h5f: inverse_value = 8'h8c;
                8'h60: inverse_value = 8'hef;
                8'h61: inverse_value = 8'h81;
                8'h62: inverse_value = 8'ha8;
                8'h63: inverse_value = 8'h39;
                8'h64: inverse_value = 8'h1d;
                8'h65: inverse_value = 8'hd4;
                8'h66: inverse_value = 8'h7a;
                8'h67: inverse_value = 8'h48;
                8'h68: inverse_value = 8'h0d;
                8'h69: inverse_value = 8'he2;
                8'h6a: inverse_value = 8'hca;
                8'h6b: inverse_value = 8'hb0;
                8'h6c: inverse_value = 8'hc7;
                8'h6d: inverse_value = 8'hde;
                8'h6e: inverse_value = 8'h28;
                8'h6f: inverse_value = 8'hda;
                8'h70: inverse_value = 8'h97;
                8'h71: inverse_value = 8'hd2;
                8'h72: inverse_value = 8'hf2;
                8'h73: inverse_value = 8'h84;
                8'h74: inverse_value = 8'h19;
                8'h75: inverse_value = 8'hb3;
                8'h76: inverse_value = 8'hb9;
                8'h77: inverse_value = 8'h87;
                8'h78: inverse_value = 8'ha7;
                8'h79: inverse_value = 8'he4;
                8'h7a: inverse_value = 8'h66;
                8'h7b: inverse_value = 8'h49;
                8'h7c: inverse_value = 8'h95;
                8'h7d: inverse_value = 8'h99;
                8'h7e: inverse_value = 8'h05;
                8'h7f: inverse_value = 8'ha3;
                8'h80: inverse_value = 8'hee;
                8'h81: inverse_value = 8'h61;
                8'h82: inverse_value = 8'h03;
                8'h83: inverse_value = 8'hc2;
                8'h84: inverse_value = 8'h73;
                8'h85: inverse_value = 8'hf3;
                8'h86: inverse_value = 8'hb8;
                8'h87: inverse_value = 8'h77;
                8'h88: inverse_value = 8'he0;
                8'h89: inverse_value = 8'hf8;
                8'h8a: inverse_value = 8'h9c;
                8'h8b: inverse_value = 8'h5c;
                8'h8c: inverse_value = 8'h5f;
                8'h8d: inverse_value = 8'hba;
                8'h8e: inverse_value = 8'h22;
                8'h8f: inverse_value = 8'hfa;
                8'h90: inverse_value = 8'hf0;
                8'h91: inverse_value = 8'h2e;
                8'h92: inverse_value = 8'hfe;
                8'h93: inverse_value = 8'h4e;
                8'h94: inverse_value = 8'h98;
                8'h95: inverse_value = 8'h7c;
                8'h96: inverse_value = 8'hd3;
                8'h97: inverse_value = 8'h70;
                8'h98: inverse_value = 8'h94;
                8'h99: inverse_value = 8'h7d;
                8'h9a: inverse_value = 8'hea;
                8'h9b: inverse_value = 8'h11;
                8'h9c: inverse_value = 8'h8a;
                8'h9d: inverse_value = 8'h5d;
                8'h9e: inverse_value = 8'hbc;
                8'h9f: inverse_value = 8'hec;
                8'ha0: inverse_value = 8'hd8;
                8'ha1: inverse_value = 8'h27;
                8'ha2: inverse_value = 8'h04;
                8'ha3: inverse_value = 8'h7f;
                8'ha4: inverse_value = 8'h57;
                8'ha5: inverse_value = 8'h17;
                8'ha6: inverse_value = 8'he5;
                8'ha7: inverse_value = 8'h78;
                8'ha8: inverse_value = 8'h62;
                8'ha9: inverse_value = 8'h38;
                8'haa: inverse_value = 8'hab;
                8'hab: inverse_value = 8'haa;
                8'hac: inverse_value = 8'h0b;
                8'had: inverse_value = 8'h3e;
                8'hae: inverse_value = 8'h52;
                8'haf: inverse_value = 8'h4c;
                8'hb0: inverse_value = 8'h6b;
                8'hb1: inverse_value = 8'hcb;
                8'hb2: inverse_value = 8'h18;
                8'hb3: inverse_value = 8'h75;
                8'hb4: inverse_value = 8'hc0;
                8'hb5: inverse_value = 8'hfd;
                8'hb6: inverse_value = 8'h20;
                8'hb7: inverse_value = 8'h4a;
                8'hb8: inverse_value = 8'h86;
                8'hb9: inverse_value = 8'h76;
                8'hba: inverse_value = 8'h8d;
                8'hbb: inverse_value = 8'h5e;
                8'hbc: inverse_value = 8'h9e;
                8'hbd: inverse_value = 8'hed;
                8'hbe: inverse_value = 8'h46;
                8'hbf: inverse_value = 8'h45;
                8'hc0: inverse_value = 8'hb4;
                8'hc1: inverse_value = 8'hfc;
                8'hc2: inverse_value = 8'h83;
                8'hc3: inverse_value = 8'h02;
                8'hc4: inverse_value = 8'h54;
                8'hc5: inverse_value = 8'hd0;
                8'hc6: inverse_value = 8'hdf;
                8'hc7: inverse_value = 8'h6c;
                8'hc8: inverse_value = 8'hcd;
                8'hc9: inverse_value = 8'h3c;
                8'hca: inverse_value = 8'h6a;
                8'hcb: inverse_value = 8'hb1;
                8'hcc: inverse_value = 8'h3d;
                8'hcd: inverse_value = 8'hc8;
                8'hce: inverse_value = 8'h24;
                8'hcf: inverse_value = 8'he8;
                8'hd0: inverse_value = 8'hc5;
                8'hd1: inverse_value = 8'h55;
                8'hd2: inverse_value = 8'h71;
                8'hd3: inverse_value = 8'h96;
                8'hd4: inverse_value = 8'h65;
                8'hd5: inverse_value = 8'h1c;
                8'hd6: inverse_value = 8'h58;
                8'hd7: inverse_value = 8'h31;
                8'hd8: inverse_value = 8'ha0;
                8'hd9: inverse_value = 8'h26;
                8'hda: inverse_value = 8'h6f;
                8'hdb: inverse_value = 8'h29;
                8'hdc: inverse_value = 8'h14;
                8'hdd: inverse_value = 8'h1f;
                8'hde: inverse_value = 8'h6d;
                8'hdf: inverse_value = 8'hc6;
                8'he0: inverse_value = 8'h88;
                8'he1: inverse_value = 8'hf9;
                8'he2: inverse_value = 8'h69;
                8'he3: inverse_value = 8'h0c;
                8'he4: inverse_value = 8'h79;
                8'he5: inverse_value = 8'ha6;
                8'he6: inverse_value = 8'h42;
                8'he7: inverse_value = 8'hf6;
                8'he8: inverse_value = 8'hcf;
                8'he9: inverse_value = 8'h25;
                8'hea: inverse_value = 8'h9a;
                8'heb: inverse_value = 8'h10;
                8'hec: inverse_value = 8'h9f;
                8'hed: inverse_value = 8'hbd;
                8'hee: inverse_value = 8'h80;
                8'hef: inverse_value = 8'h60;
                8'hf0: inverse_value = 8'h90;
                8'hf1: inverse_value = 8'h2f;
                8'hf2: inverse_value = 8'h72;
                8'hf3: inverse_value = 8'h85;
                8'hf4: inverse_value = 8'h33;
                8'hf5: inverse_value = 8'h3b;
                8'hf6: inverse_value = 8'he7;
                8'hf7: inverse_value = 8'h43;
                8'hf8: inverse_value = 8'h89;
                8'hf9: inverse_value = 8'he1;
                8'hfa: inverse_value = 8'h8f;
                8'hfb: inverse_value = 8'h23;
                8'hfc: inverse_value = 8'hc1;
                8'hfd: inverse_value = 8'hb5;
                8'hfe: inverse_value = 8'h92;
                8'hff: inverse_value = 8'h4f;
                // Rev 3.0: Do not mask an uninitialized or unknown simulation input.
                default: inverse_value = 8'hxx;
            endcase
        end
        assign data_out = inverse_value;
    end else begin : gen_legacy_parameter
        // Rev 3.0: Preserve legacy parameter behavior; no new field is defined.
        reg [7:0] decimal_value [0:max];
        reg [7:0] alpha_value   [0:max];

        initial begin
            // Load GF(2^8) 0x187 log and antilog tables
            $readmemh("decimal_value.mem", decimal_value);
            $readmemh("alpha_value.mem",   alpha_value);
        end

        wire [7:0] b;
        wire [7:0] c;

        assign b = alpha_value[data_in];
        assign c = (b == 8'd0) ? 8'd0 : (8'd255 - b);

        assign data_out = (data_in == 8'd0) ? 8'd0 : decimal_value[c];

    end endgenerate
endmodule
