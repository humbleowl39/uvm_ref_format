// -----------------------------------------------------------------------------
// example_env_pkg : nested unit envs  sys(L3) = { ab(L2) = { a, b }, c }
// -----------------------------------------------------------------------------
`ifndef EXAMPLE_ENV_PKG_SV
`define EXAMPLE_ENV_PKG_SV
`timescale 1ns/1ps

package example_env_pkg;
  import uvm_pkg::*;
  import ai_log_pkg::*;
  import ai_env_pkg::*;
  import xfer_pkg::*;
  `include "uvm_macros.svh"
  `include "ai_log_macros.svh"

  `include "leaf_unit_env.svh"   // L1
  `include "ab_unit_env.svh"     // L2 = a + b
  `include "sys_unit_env.svh"    // L3 = ab + c
  `include "example_tests.svh"
endpackage

`endif // EXAMPLE_ENV_PKG_SV
