// Minimal example port: one valid pulse per byte.
`ifndef XFER_IF_SV
`define XFER_IF_SV
`timescale 1ns/1ps

interface xfer_if (input logic clk, input logic rst_n);
  logic       valid;
  logic [7:0] data;

  clocking mon_cb @(posedge clk);
    default input #1step;
    input valid, data, rst_n;
  endclocking
endinterface

`endif // XFER_IF_SV
