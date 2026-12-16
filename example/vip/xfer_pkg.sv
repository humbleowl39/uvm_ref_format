`ifndef XFER_PKG_SV
`define XFER_PKG_SV
`timescale 1ns/1ps

package xfer_pkg;
  import uvm_pkg::*;
  import ai_log_pkg::*;
  import ai_env_pkg::*;
  `include "uvm_macros.svh"
  `include "ai_log_macros.svh"

  `include "xfer_agent.svh"
endpackage

`endif // XFER_PKG_SV
