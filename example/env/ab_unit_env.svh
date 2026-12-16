`ifndef AB_UNIT_ENV_SVH
`define AB_UNIT_ENV_SVH

// =============================================================================
// L2 composite unit "ab" = a -> b
//
//   ab.in ──► [ a ] ──(ab_mid)──► [ b ] ──► ab.out
//             a_env    link_ab     b_env
//   scb (AB_IO): ab.in -> chain(a.model, b.model) -> ab.out
//
// The parent adds only three things to its children:
//   1. wiring of its ports to child ports (cfg.propagate)
//   2. one link checker per internal connection
//   3. one scoreboard per data path through its own ports; the path model is the
//      chain of the child models along that path
// =============================================================================

class ab_unit_cfg extends uvm_object;
  `uvm_object_utils(ab_unit_cfg)

  virtual xfer_if         vin;     // ab.in  (= a.in)
  virtual xfer_if         vmid;    // a.out -> b.in (internal)
  virtual xfer_if         vout;    // ab.out (= b.out)
  uvm_active_passive_enum is_active = UVM_PASSIVE;
  string                  rtl_scope;   // RTL instance of ab, e.g. "tb.dut.u_ab"

  leaf_unit_cfg a_cfg;
  leaf_unit_cfg b_cfg;

  function new(string name = "ab_unit_cfg");
    super.new(name);
    a_cfg = leaf_unit_cfg::type_id::create("a_cfg");
    b_cfg = leaf_unit_cfg::type_id::create("b_cfg");
    a_cfg.init("a", a_model::type_id::create("a_model"));
    b_cfg.init("b", b_model::type_id::create("b_model"));
  endfunction

  // Parent ports -> child ports. Only the child sitting on the parent's input
  // may drive, and only if the parent drives.
  function void propagate();
    a_cfg.vin       = vin;
    a_cfg.vout      = vmid;
    b_cfg.vin       = vmid;
    b_cfg.vout      = vout;
    a_cfg.is_active = is_active;
    b_cfg.is_active = UVM_PASSIVE;
    a_cfg.rtl_scope = {rtl_scope, ".u_a"};   // TB unit -> RTL instance (header unit map)
    b_cfg.rtl_scope = {rtl_scope, ".u_b"};
  endfunction
endclass

class ab_unit_env extends ai_unit_env #(xfer_item);
  `uvm_component_utils(ab_unit_env)

  ab_unit_cfg                  cfg;
  leaf_unit_env                a_env;
  leaf_unit_env                b_env;
  ai_link_checker #(xfer_item) link_ab;
  ai_scoreboard #(xfer_item)   scb;
  ai_chain_model #(xfer_item)  chain;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(ab_unit_cfg)::get(this, "", "unit_cfg", cfg))
      `uvm_fatal("NOCFG", "ab_unit_cfg 'unit_cfg' not set")
    cfg.propagate();

    // children (bottom-up reuse: leaf envs unchanged)
    uvm_config_db#(leaf_unit_cfg)::set(this, "a_env", "unit_cfg", cfg.a_cfg);
    uvm_config_db#(leaf_unit_cfg)::set(this, "b_env", "unit_cfg", cfg.b_cfg);
    a_env = leaf_unit_env::type_id::create("a_env", this);
    b_env = leaf_unit_env::type_id::create("b_env", this);
    add_child(a_env);
    add_child(b_env);

    // internal connection a.out -> b.in
    link_ab          = ai_link_checker #(xfer_item)::type_id::create("link_ab", this);
    link_ab.check_id = "AB_LINK";

    // own ports
    chain        = ai_chain_model #(xfer_item)::type_id::create("chain");
    scb          = ai_scoreboard #(xfer_item)::type_id::create("scb", this);
    scb.model    = chain;
    scb.check_id = "AB_IO";
  endfunction

  function void connect_phase(uvm_phase phase);
    chain.stages.push_back(a_env.model("out"));
    chain.stages.push_back(b_env.model("out"));

    a_env.ap("out").connect(link_ab.prod_imp);
    b_env.ap("in").connect(link_ab.cons_imp);

    a_env.ap("in").connect(scb.in_imp);
    b_env.ap("out").connect(scb.out_imp);
  endfunction

  // ---- uniform, named port view (delegates to the child on that port)
  virtual function uvm_analysis_port #(xfer_item) ap(string port);
    case (port)
      "in"   : return a_env.ap("in");
      "out"  : return b_env.ap("out");
      default: `uvm_fatal("AI_UNIT", {get_full_name(), ": no port ", port})
    endcase
    return null;
  endfunction
  virtual function ai_model #(xfer_item)      model(string out_port);         return chain;            endfunction
  virtual function uvm_sequencer #(xfer_item) sqr(string port = "in");        return a_env.sqr("in");  endfunction
  virtual function string key_prefix(string port = "in"); return a_env.key_prefix("in");              endfunction
  virtual function string port_list();                    return "in,out";                            endfunction
  virtual function string rtl_scope();                    return cfg.rtl_scope;                       endfunction

  virtual function void snapshot();
    scb.snapshot();
    link_ab.snapshot();
  endfunction
endclass

`endif // AB_UNIT_ENV_SVH
