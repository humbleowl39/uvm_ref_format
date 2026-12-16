// -----------------------------------------------------------------------------
// ai_env_pkg : project-independent base classes for bottom-up unit envs
//   ai_item          F1 key + F3/F4 printers
//   ai_model         unit reference model; ai_chain_model = parent model from children
//   ai_scoreboard    checks one unit's own ports
//   ai_link_checker  checks a connection between two child units, links keys
//   ai_unit_base     containment, level, unit map, recursive snapshot
//   ai_unit_env #(T) uniform port view used by a parent to compose a child
// -----------------------------------------------------------------------------
`ifndef AI_ENV_PKG_SV
`define AI_ENV_PKG_SV
`timescale 1ns/1ps

package ai_env_pkg;
  import uvm_pkg::*;
  import ai_log_pkg::*;
  `include "uvm_macros.svh"
  `include "ai_log_macros.svh"

  `uvm_analysis_imp_decl(_ai_in)
  `uvm_analysis_imp_decl(_ai_out)

  `include "ai_item.svh"
  `include "ai_model.svh"
  `include "ai_scoreboard.svh"
  `include "ai_link_checker.svh"
  `include "ai_unit_env.svh"
endpackage

`endif // AI_ENV_PKG_SV
