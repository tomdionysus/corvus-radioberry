// SPDX-License-Identifier: GPL-2.0-or-later
//
// The transmit CIC interpolator (takeover stage 6b): the Hermes-Lite 2
// core's CicInterpM5.v (by James Ahlstrom N2ADR and Phil Harman VK6PH) as
// the images use it, interpolating by 200 from 384 ksps to 76.8 MHz, five
// stages, 20-bit input, 16-bit output, the same values on the same clocks,
// with each stage only as wide as its values can grow.
//
// CicInterpM5.v keeps 51 bits in every stage, the last integrator's
// growth. In this filter each stage's values are bounded (Hogenauer's
// register growth for an interpolating CIC): from a 20-bit input the five
// combs grow by one bit each (21 to 25 bits), and the integrators by 4,
// 11, 18, 24 and 31 bits (24, 31, 38, 44 and 51). In two's complement
// arithmetic a value that fits is the same whether it is kept in its own
// width or in 51 bits, so every stage here keeps only its own: the output
// is the original's, bit for bit (sim/tx_cic_eq_tb.sv).
//
// On every clock: when the counter reaches 199 the input is taken, the
// combs step and a sample request goes out; on the others a zero is
// stuffed into the integrators; the integrators step on every clock. The
// output is the last integrator's top 16 bits rounded by the next.
module tx_cic (
    input  logic               clock,     // 76.8 MHz
    output logic               req = 1'b0,// requests the next input sample
    input  logic signed [19:0] x_real,
    input  logic signed [19:0] x_imag,
    output logic signed [15:0] y_real,
    output logic signed [15:0] y_imag
);
    localparam int RRRR = 200;

    logic [8:0] counter = '0;

    // Combs (the input and each stage's previous value) and integrators,
    // each as wide as its values grow.
    logic signed [19:0] x0 = '0, dx0 = '0, q0 = '0, dq0 = '0;
    logic signed [20:0] x1 = '0, dx1 = '0, q1 = '0, dq1 = '0;
    logic signed [21:0] x2 = '0, dx2 = '0, q2 = '0, dq2 = '0;
    logic signed [22:0] x3 = '0, dx3 = '0, q3 = '0, dq3 = '0;
    logic signed [23:0] x4 = '0, dx4 = '0, q4 = '0, dq4 = '0;
    logic signed [24:0] x5 = '0, q5 = '0;
    logic signed [23:0] y1 = '0, s1 = '0;
    logic signed [30:0] y2 = '0, s2 = '0;
    logic signed [37:0] y3 = '0, s3 = '0;
    logic signed [43:0] y4 = '0, s4 = '0;
    logic signed [50:0] y5 = '0, s5 = '0;

    always_ff @(posedge clock) begin
        if (counter == 9'(RRRR - 1)) begin
            counter <= '0;
            req <= 1'b1;
            x0 <= x_real;
            q0 <= x_imag;
            x1 <= 21'(x0) - 21'(dx0);
            x2 <= 22'(x1) - 22'(dx1);
            x3 <= 23'(x2) - 23'(dx2);
            x4 <= 24'(x3) - 24'(dx3);
            x5 <= 25'(x4) - 25'(dx4);
            dx0 <= x0;
            dx1 <= x1;
            dx2 <= x2;
            dx3 <= x3;
            dx4 <= x4;
            q1 <= 21'(q0) - 21'(dq0);
            q2 <= 22'(q1) - 22'(dq1);
            q3 <= 23'(q2) - 23'(dq2);
            q4 <= 24'(q3) - 24'(dq3);
            q5 <= 25'(q4) - 25'(dq4);
            dq0 <= q0;
            dq1 <= q1;
            dq2 <= q2;
            dq3 <= q3;
            dq4 <= q4;
        end else begin
            counter <= counter + 9'd1;
            x5 <= '0;
            q5 <= '0;
            req <= 1'b0;
        end
        y1 <= y1 + 24'(x5);
        y2 <= y2 + 31'(y1);
        y3 <= y3 + 38'(y2);
        y4 <= y4 + 44'(y3);
        y5 <= y5 + 51'(y4);
        s1 <= s1 + 24'(q5);
        s2 <= s2 + 31'(s1);
        s3 <= s3 + 38'(s2);
        s4 <= s4 + 44'(s3);
        s5 <= s5 + 51'(s4);
    end

    assign y_real = y5[50:35] + {15'd0, y5[34]};
    assign y_imag = s5[50:35] + {15'd0, s5[34]};
endmodule
