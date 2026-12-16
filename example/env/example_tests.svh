`ifndef EXAMPLE_TESTS_SVH
`define EXAMPLE_TESTS_SVH

// =============================================================================
// Bottom-up bring-up order. The SAME env classes are used at every step:
//   step 1  leaf_a_test : a_env standalone (active on a.in)
//   step 2  ab_test     : ab_env standalone, a_env/b_env embedded (passive)
//   step 3  sys_test    : sys_env, ab_env / c_env / d_env embedded (fan-out ab -> c, d)
// One root unit per test (the outermost unit env); it prints header and digest.
// Virtual interfaces are expected in config_db under the names below (set by
// the user's tb_top, which is not part of this reference).
// =============================================================================

class example_base_test extends uvm_test;
  `uvm_component_utils(example_base_test)

  ai_unit_env #(xfer_item) top_unit;   // outermost unit of this test

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  protected function virtual xfer_if get_vif(string name);
    virtual xfer_if v;
    if (!uvm_config_db#(virtual xfer_if)::get(this, "", name, v))
      `uvm_fatal("NOVIF", {name, " not set"})
    return v;
  endfunction

  task run_phase(uvm_phase phase);
    xfer_seq seq;
    phase.raise_objection(this);
    seq = xfer_seq::type_id::create("seq");
    if (!seq.randomize())
      `uvm_fatal("RAND", "xfer_seq randomization failed")
    seq.key_prefix = top_unit.key_prefix("in");
    // Configuration chain (R2): every configuration change gets a version key.
    // In a real TB this call sits in the RAL predictor / register monitor.
    void'(ai_log::cfg_write(get_full_name(), "cfg", "b_key=0x55"));
    seq.start(top_unit.sqr("in"));
    #100ns;
    phase.drop_objection(this);
  endtask

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    ai_log::add_run_info($sformatf("test=%s", get_type_name()));
  endfunction
endclass

// step 1 ----------------------------------------------------------------------
class leaf_a_test extends example_base_test;
  `uvm_component_utils(leaf_a_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    leaf_unit_cfg cfg;
    super.build_phase(phase);
    cfg = leaf_unit_cfg::type_id::create("cfg");
    cfg.init("a", a_model::type_id::create("a_model"));
    cfg.vin       = get_vif("a_in_vif");
    cfg.vout      = get_vif("a_out_vif");
    cfg.is_active = UVM_ACTIVE;
    cfg.rtl_scope = "tb.dut_a";
    uvm_config_db#(leaf_unit_cfg)::set(this, "a_env", "unit_cfg", cfg);
    top_unit = leaf_unit_env::type_id::create("a_env", this);
  endfunction
endclass

// step 2 ----------------------------------------------------------------------
class ab_test extends example_base_test;
  `uvm_component_utils(ab_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    ab_unit_cfg cfg;
    super.build_phase(phase);
    cfg           = ab_unit_cfg::type_id::create("cfg");
    cfg.vin       = get_vif("ab_in_vif");
    cfg.vmid      = get_vif("ab_mid_vif");
    cfg.vout      = get_vif("ab_out_vif");
    cfg.is_active = UVM_ACTIVE;
    cfg.rtl_scope = "tb.dut_ab";
    uvm_config_db#(ab_unit_cfg)::set(this, "ab_env", "unit_cfg", cfg);
    top_unit = ab_unit_env::type_id::create("ab_env", this);
  endfunction
endclass

// step 3 ----------------------------------------------------------------------
class sys_test extends example_base_test;
  `uvm_component_utils(sys_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    sys_unit_cfg cfg;
    super.build_phase(phase);
    cfg           = sys_unit_cfg::type_id::create("cfg");
    cfg.vin       = get_vif("sys_in_vif");
    cfg.v_ab_mid  = get_vif("ab_mid_vif");
    cfg.vmid      = get_vif("sys_mid_vif");
    cfg.vout_c    = get_vif("sys_out_c_vif");
    cfg.vout_d    = get_vif("sys_out_d_vif");
    cfg.is_active = UVM_ACTIVE;
    cfg.rtl_scope = "tb.dut";
    uvm_config_db#(sys_unit_cfg)::set(this, "sys_env", "unit_cfg", cfg);
    top_unit = sys_unit_env::type_id::create("sys_env", this);
  endfunction
endclass

`endif // EXAMPLE_TESTS_SVH
