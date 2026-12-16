`ifndef SYS_UNIT_ENV_SVH
`define SYS_UNIT_ENV_SVH

// =============================================================================
// L3 composite unit "sys" = ab -> { c, d }   (composite containing a composite,
//                                              with a FAN-OUT)
//
//                                  ┌─► [ c (L1) ] ──► sys.out_c
//   sys.in ──► [ ab (L2) ] ─(mid)─┤
//                                  └─► [ d (L1) ] ──► sys.out_d
//
//   link_abc  SYS_C_LINK  ab.out -> c.in      one link checker per consumer
//   link_abd  SYS_D_LINK  ab.out -> d.in
//   scb_c     SYS_C_IO    sys.in -> chain(ab, c) -> sys.out_c   one scoreboard
//   scb_d     SYS_D_IO    sys.in -> chain(ab, d) -> sys.out_d   per output path
//
// sys does not know that ab is itself composite: it uses only ab's named port
// view (ap / model / sqr / key_prefix).
// =============================================================================

class sys_unit_cfg extends uvm_object;
  `uvm_object_utils(sys_unit_cfg)

  virtual xfer_if         vin;       // sys.in  (= ab.in = a.in)
  virtual xfer_if         v_ab_mid;  // a.out -> b.in   (inside ab)
  virtual xfer_if         vmid;      // ab.out -> c.in and d.in (fan-out, internal to sys)
  virtual xfer_if         vout_c;    // sys.out_c (= c.out)
  virtual xfer_if         vout_d;    // sys.out_d (= d.out)
  uvm_active_passive_enum is_active = UVM_PASSIVE;
  string                  rtl_scope;   // RTL instance of sys, e.g. "tb.dut"

  ab_unit_cfg   ab_cfg;
  leaf_unit_cfg c_cfg;
  leaf_unit_cfg d_cfg;

  function new(string name = "sys_unit_cfg");
    super.new(name);
    ab_cfg = ab_unit_cfg::type_id::create("ab_cfg");
    c_cfg  = leaf_unit_cfg::type_id::create("c_cfg");
    d_cfg  = leaf_unit_cfg::type_id::create("d_cfg");
    c_cfg.init("c", c_model::type_id::create("c_model"));
    d_cfg.init("d", d_model::type_id::create("d_model"));
  endfunction

  function void propagate();
    ab_cfg.vin       = vin;
    ab_cfg.vmid      = v_ab_mid;
    ab_cfg.vout      = vmid;
    c_cfg.vin        = vmid;     // fan-out: both consumers observe the same connection
    c_cfg.vout       = vout_c;
    d_cfg.vin        = vmid;
    d_cfg.vout       = vout_d;
    ab_cfg.is_active = is_active;
    c_cfg.is_active  = UVM_PASSIVE;
    d_cfg.is_active  = UVM_PASSIVE;
    ab_cfg.rtl_scope = {rtl_scope, ".u_ab"};
    c_cfg.rtl_scope  = {rtl_scope, ".u_c"};
    d_cfg.rtl_scope  = {rtl_scope, ".u_d"};
  endfunction
endclass

class sys_unit_env extends ai_unit_env #(xfer_item);
  `uvm_component_utils(sys_unit_env)

  sys_unit_cfg                 cfg;
  ab_unit_env                  ab_env;
  leaf_unit_env                c_env;
  leaf_unit_env                d_env;
  ai_link_checker #(xfer_item) link_abc;
  ai_link_checker #(xfer_item) link_abd;
  ai_scoreboard #(xfer_item)   scb_c;
  ai_scoreboard #(xfer_item)   scb_d;
  ai_chain_model #(xfer_item)  chain_c;
  ai_chain_model #(xfer_item)  chain_d;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(sys_unit_cfg)::get(this, "", "unit_cfg", cfg))
      `uvm_fatal("NOCFG", "sys_unit_cfg 'unit_cfg' not set")
    cfg.propagate();

    // 1. children
    uvm_config_db#(ab_unit_cfg)::set(this, "ab_env", "unit_cfg", cfg.ab_cfg);
    uvm_config_db#(leaf_unit_cfg)::set(this, "c_env", "unit_cfg", cfg.c_cfg);
    uvm_config_db#(leaf_unit_cfg)::set(this, "d_env", "unit_cfg", cfg.d_cfg);
    ab_env = ab_unit_env::type_id::create("ab_env", this);
    c_env  = leaf_unit_env::type_id::create("c_env", this);
    d_env  = leaf_unit_env::type_id::create("d_env", this);
    add_child(ab_env);
    add_child(c_env);
    add_child(d_env);

    // 2. one link checker per consumer of the fan-out connection
    link_abc          = ai_link_checker #(xfer_item)::type_id::create("link_abc", this);
    link_abc.check_id = "SYS_C_LINK";
    link_abd          = ai_link_checker #(xfer_item)::type_id::create("link_abd", this);
    link_abd.check_id = "SYS_D_LINK";

    // 3. one scoreboard per output path
    chain_c        = ai_chain_model #(xfer_item)::type_id::create("chain_c");
    chain_d        = ai_chain_model #(xfer_item)::type_id::create("chain_d");
    scb_c          = ai_scoreboard #(xfer_item)::type_id::create("scb_c", this);
    scb_c.model    = chain_c;
    scb_c.check_id = "SYS_C_IO";
    scb_d          = ai_scoreboard #(xfer_item)::type_id::create("scb_d", this);
    scb_d.model    = chain_d;
    scb_d.check_id = "SYS_D_IO";
  endfunction

  function void connect_phase(uvm_phase phase);
    chain_c.stages.push_back(ab_env.model("out"));
    chain_c.stages.push_back(c_env.model("out"));
    chain_d.stages.push_back(ab_env.model("out"));
    chain_d.stages.push_back(d_env.model("out"));

    ab_env.ap("out").connect(link_abc.prod_imp);
    c_env.ap("in").connect(link_abc.cons_imp);
    ab_env.ap("out").connect(link_abd.prod_imp);
    d_env.ap("in").connect(link_abd.cons_imp);

    ab_env.ap("in").connect(scb_c.in_imp);
    c_env.ap("out").connect(scb_c.out_imp);
    ab_env.ap("in").connect(scb_d.in_imp);
    d_env.ap("out").connect(scb_d.out_imp);
  endfunction

  // ---- uniform, named port view
  virtual function uvm_analysis_port #(xfer_item) ap(string port);
    case (port)
      "in"   : return ab_env.ap("in");
      "out_c": return c_env.ap("out");
      "out_d": return d_env.ap("out");
      default: `uvm_fatal("AI_UNIT", {get_full_name(), ": no port ", port})
    endcase
    return null;
  endfunction

  virtual function ai_model #(xfer_item) model(string out_port);
    case (out_port)
      "out_c": return chain_c;
      "out_d": return chain_d;
      default: `uvm_fatal("AI_UNIT", {get_full_name(), ": no output path ", out_port})
    endcase
    return null;
  endfunction

  virtual function uvm_sequencer #(xfer_item) sqr(string port = "in"); return ab_env.sqr("in");      endfunction
  virtual function string key_prefix(string port = "in");              return ab_env.key_prefix("in"); endfunction
  virtual function string port_list();                                 return "in,out_c,out_d";       endfunction
  virtual function string rtl_scope();                                 return cfg.rtl_scope;          endfunction

  virtual function void snapshot();
    scb_c.snapshot();
    scb_d.snapshot();
    link_abc.snapshot();
    link_abd.snapshot();
  endfunction
endclass

`endif // SYS_UNIT_ENV_SVH
