`ifndef LEAF_UNIT_ENV_SVH
`define LEAF_UNIT_ENV_SVH

// =============================================================================
// L1 leaf unit: one RTL submodule with ports "in" and "out".
// Reused unchanged for submodules a, b, c and d. Only cfg (model, names) differs.
// A submodule with more ports gets one agent per port, one ap() name per port,
// and one scoreboard per data path (see ai_unit_env.svh, "Topologies").
// =============================================================================

// ---- example models of the three submodules
class a_model extends ai_model #(xfer_item);         // a: data + 1
  `uvm_object_utils(a_model)
  function new(string name = "a_model"); super.new(name); endfunction
  virtual function xfer_item predict(xfer_item in);
    xfer_item o;
    o = super.predict(in);
    o.data = in.data + 8'd1;
    return o;
  endfunction
  virtual function string desc(); return "add1"; endfunction
endclass

class b_model extends ai_model #(xfer_item);         // b: data ^ 0x55
  `uvm_object_utils(b_model)
  function new(string name = "b_model"); super.new(name); endfunction
  virtual function xfer_item predict(xfer_item in);
    xfer_item o;
    o = super.predict(in);
    o.data = in.data ^ 8'h55;
    return o;
  endfunction
  virtual function string desc(); return "xor55"; endfunction
endclass

class d_model extends ai_model #(xfer_item);         // d: bitwise invert
  `uvm_object_utils(d_model)
  function new(string name = "d_model"); super.new(name); endfunction
  virtual function xfer_item predict(xfer_item in);
    xfer_item o;
    o = super.predict(in);
    o.data = ~in.data;
    return o;
  endfunction
  virtual function string desc(); return "inv"; endfunction
endclass

class c_model extends ai_model #(xfer_item);         // c: rotate left 1
  `uvm_object_utils(c_model)
  function new(string name = "c_model"); super.new(name); endfunction
  virtual function xfer_item predict(xfer_item in);
    xfer_item o;
    o = super.predict(in);
    o.data = {in.data[6:0], in.data[7]};
    return o;
  endfunction
  virtual function string desc(); return "rol1"; endfunction
endclass

// ---- leaf cfg
class leaf_unit_cfg extends uvm_object;
  `uvm_object_utils(leaf_unit_cfg)

  virtual xfer_if         vin;
  virtual xfer_if         vout;
  uvm_active_passive_enum is_active = UVM_PASSIVE;   // drive vin?
  ai_model #(xfer_item)   model;
  string                  unit;                      // "a" -> keys a.in#n / a.out#n, check A_IO
  string                  rtl_scope;                 // RTL instance, e.g. "tb.dut.u_ab.u_a"
  string                  cfg_domain = "cfg";        // configuration domain the unit depends on
  realtime                max_lat    = 0;            // latency bound, 0 = none

  function new(string name = "leaf_unit_cfg");
    super.new(name);
  endfunction

  function void init(string unit_name, ai_model #(xfer_item) m);
    unit  = unit_name;
    model = m;
  endfunction
endclass

// ---- leaf env
class leaf_unit_env extends ai_unit_env #(xfer_item);
  `uvm_component_utils(leaf_unit_env)

  leaf_unit_cfg              cfg;
  xfer_agent                 in_agt;
  xfer_agent                 out_agt;
  ai_scoreboard #(xfer_item) scb;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    xfer_agent_cfg ic, oc;
    super.build_phase(phase);
    if (!uvm_config_db#(leaf_unit_cfg)::get(this, "", "unit_cfg", cfg))
      `uvm_fatal("NOCFG", "leaf_unit_cfg 'unit_cfg' not set")

    ic            = xfer_agent_cfg::type_id::create("ic");
    ic.vif        = cfg.vin;
    ic.is_active  = cfg.is_active;
    ic.key_prefix = {cfg.unit, ".in"};
    oc            = xfer_agent_cfg::type_id::create("oc");
    oc.vif        = cfg.vout;
    oc.is_active  = UVM_PASSIVE;                     // outputs are only observed
    oc.key_prefix = {cfg.unit, ".out"};
    uvm_config_db#(xfer_agent_cfg)::set(this, "in_agt",  "cfg", ic);
    uvm_config_db#(xfer_agent_cfg)::set(this, "out_agt", "cfg", oc);

    in_agt       = xfer_agent::type_id::create("in_agt", this);
    out_agt      = xfer_agent::type_id::create("out_agt", this);
    scb          = ai_scoreboard #(xfer_item)::type_id::create("scb", this);
    scb.model    = cfg.model;
    scb.check_id   = {cfg.unit.toupper(), "_IO"};
    scb.cfg_domain = cfg.cfg_domain;
    scb.max_lat    = cfg.max_lat;
  endfunction

  function void connect_phase(uvm_phase phase);
    in_agt.mon.ap.connect(scb.in_imp);
    out_agt.mon.ap.connect(scb.out_imp);
  endfunction

  // ---- uniform, named port view
  virtual function uvm_analysis_port #(xfer_item) ap(string port);
    case (port)
      "in"   : return in_agt.mon.ap;
      "out"  : return out_agt.mon.ap;
      default: `uvm_fatal("AI_UNIT", {get_full_name(), ": no port ", port})
    endcase
    return null;
  endfunction
  virtual function ai_model #(xfer_item)      model(string out_port);         return cfg.model;  endfunction
  virtual function uvm_sequencer #(xfer_item) sqr(string port = "in");        return in_agt.sqr; endfunction
  virtual function string key_prefix(string port = "in"); return {cfg.unit, ".", port};          endfunction
  virtual function string port_list();                    return "in,out";                       endfunction
  virtual function string rtl_scope();                    return cfg.rtl_scope;                  endfunction

  virtual function void snapshot();
    scb.snapshot();
  endfunction
endclass

`endif // LEAF_UNIT_ENV_SVH
