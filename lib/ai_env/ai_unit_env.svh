`ifndef AI_UNIT_ENV_SVH
`define AI_UNIT_ENV_SVH

// -----------------------------------------------------------------------------
// ai_unit_base : the building block of the bottom-up hierarchy.
//
// A "unit env" verifies one RTL unit (a submodule, or a group of submodules).
// A parent unit env CONTAINS its child unit envs, adds a link checker for each
// internal connection and one scoreboard per data path through its own ports.
// The parent itself can be contained by a grandparent, and so on.
//
//   level     derived from containment, not from names:
//             leaf = L1, parent = 1 + max(child levels). Registered with ai_log,
//             so every record's F2 starts with the level of its unit.
//   embedded  true when the parent is a unit env. An embedded unit drives
//             nothing on internal ports; its parent decides (via cfg) which
//             child agents stay active (only the ones on the parent's own inputs).
//   root      the one unit that is not embedded. It prints the [AIHDR] header
//             (start_of_simulation), the pending state of the whole tree
//             (check) and the [AIDIGEST] summary (report).
//             RULE: one root per test. Several envs -> wrap them in one parent.
// -----------------------------------------------------------------------------
class ai_unit_base extends uvm_env;
  `uvm_component_utils(ai_unit_base)

  protected ai_unit_base m_children[$];
  protected int unsigned m_level;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  // Composite units call this for each child unit in build_phase.
  protected function void add_child(ai_unit_base child);
    m_children.push_back(child);
  endfunction

  function bit is_embedded();
    ai_unit_base p;
    return $cast(p, get_parent());
  endfunction

  function int unsigned level();
    return m_level;
  endfunction

  // RTL instance this unit observes (header unit map). Override from cfg.
  virtual function string rtl_scope();
    return "";
  endfunction

  // Port names of this unit, e.g. "in,out_c,out_d" (header unit map).
  virtual function string port_list();
    return "";
  endfunction

  // end_of_elaboration is bottom-up: children have their level already.
  function void end_of_elaboration_phase(uvm_phase phase);
    string kids;
    super.end_of_elaboration_phase(phase);
    m_level = 1;
    kids    = "";
    foreach (m_children[i]) begin
      if (m_children[i].level() + 1 > m_level) m_level = m_children[i].level() + 1;
      kids = {kids, (i == 0) ? "" : "+", m_children[i].get_name()};
    end
    ai_log::register_unit(get_full_name(), m_level, rtl_scope(), port_list(),
                          (kids == "") ? "none" : kids);
  endfunction

  function void start_of_simulation_phase(uvm_phase phase);
    super.start_of_simulation_phase(phase);
    if (!is_embedded()) ai_log::print_header(get_full_name());
  endfunction

  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (!is_embedded()) snapshot_all();
  endfunction

  function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    if (!is_embedded()) ai_log::print_digest();
  endfunction

  // Unit-local pending state (scoreboards / link checkers).
  virtual function void snapshot();
  endfunction

  // Pending state of this unit and everything below it: the level where items
  // stop draining is where transactions stopped.
  function void snapshot_all();
    snapshot();
    foreach (m_children[i]) m_children[i].snapshot_all();
  endfunction
endclass

// -----------------------------------------------------------------------------
// ai_unit_env #(T) : uniform, NAMED port view of a unit, leaf or composite.
// A parent composes a child only through these, never through its insides.
//
//   ap(port)          observation of one port ("in", "out", "out_c", ...)
//   model(out_port)   reference model of the data path that ends at out_port
//   sqr(port)         stimulus entry when this unit is the root
//   key_prefix(port)  F1 prefix of that port, so driver and monitor keys agree
//
// Topologies:
//   pipeline  parent model = chain of child models (ai_chain_model)
//   fan-out   one producer port feeds several consumers: one link checker per
//             consumer, one parent scoreboard per output path
//   routing   a model returns null when an item does not go to that path
//   fan-in    several inputs feed one output: connect every input ap to the
//             same scoreboard and set in_order = 0 (match any pending item)
// -----------------------------------------------------------------------------
class ai_unit_env #(type T = ai_item) extends ai_unit_base;
  `uvm_component_param_utils(ai_unit_env #(T))

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function uvm_analysis_port #(T) ap(string port);
    `uvm_fatal("AI_UNIT", $sformatf("ap(%s) not implemented", port))
    return null;
  endfunction

  // No default: a unit may have several output paths, so the port is always named.
  virtual function ai_model #(T) model(string out_port);
    `uvm_fatal("AI_UNIT", $sformatf("model(%s) not implemented", out_port))
    return null;
  endfunction

  virtual function uvm_sequencer #(T) sqr(string port = "in");
    `uvm_fatal("AI_UNIT", $sformatf("sqr(%s) not implemented", port))
    return null;
  endfunction

  virtual function string key_prefix(string port = "in");
    `uvm_fatal("AI_UNIT", $sformatf("key_prefix(%s) not implemented", port))
    return "";
  endfunction
endclass

`endif // AI_UNIT_ENV_SVH
