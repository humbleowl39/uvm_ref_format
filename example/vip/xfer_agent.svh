`ifndef XFER_AGENT_SVH
`define XFER_AGENT_SVH

// Minimal example VIP. The parts that matter for the reference:
//   - xfer_item extends ai_item (F1 key, kv(), val())
//   - the monitor assigns the F1 key "<key_prefix>#<n>" per observed item
//   - driver and monitor report only through `AI_EMIT (TRANSACTION -> sidecar)

class xfer_item extends ai_item;
  rand bit [7:0] data;

  `uvm_object_utils_begin(xfer_item)
    `uvm_field_int(data, UVM_ALL_ON)
  `uvm_object_utils_end

  function new(string name = "xfer_item");
    super.new(name);
  endfunction

  virtual function string kv();
    return $sformatf("data=0x%02h", data);
  endfunction

  virtual function string val();
    return $sformatf("0x%02h", data);
  endfunction

  // Bit-level difference: "0x01" = only bit 0 differs.
  virtual function string delta(ai_item other);
    xfer_item o;
    if (!$cast(o, other)) return "type";
    return $sformatf("0x%02h", data ^ o.data);
  endfunction
endclass

typedef uvm_sequencer #(xfer_item) xfer_sequencer;

class xfer_agent_cfg extends uvm_object;
  `uvm_object_utils(xfer_agent_cfg)

  virtual xfer_if         vif;
  uvm_active_passive_enum is_active  = UVM_PASSIVE;
  string                  key_prefix = "port";

  function new(string name = "xfer_agent_cfg");
    super.new(name);
  endfunction
endclass

class xfer_monitor extends uvm_monitor;
  `uvm_component_utils(xfer_monitor)

  xfer_agent_cfg                 cfg;
  uvm_analysis_port #(xfer_item) ap;

  protected int unsigned m_cnt;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  task run_phase(uvm_phase phase);
    forever begin
      @(cfg.vif.mon_cb);
      if (cfg.vif.mon_cb.rst_n !== 1'b1) begin
        m_cnt = 0;
        continue;
      end
      if (cfg.vif.mon_cb.valid === 1'b1) begin
        xfer_item it;
        it      = xfer_item::type_id::create("it");
        it.data  = cfg.vif.mon_cb.data;
        it.t_obs = $realtime;
        it.key  = $sformatf("%s#%0d", cfg.key_prefix, m_cnt);
        m_cnt++;
        `AI_EMIT("MON", TRANSACTION, it.key, "", it.kv(), "", "");
        ap.write(it);
      end
    end
  endtask
endclass

class xfer_driver extends uvm_driver #(xfer_item);
  `uvm_component_utils(xfer_driver)

  xfer_agent_cfg cfg;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task run_phase(uvm_phase phase);
    cfg.vif.valid <= 1'b0;
    cfg.vif.data  <= '0;
    do @(cfg.vif.mon_cb); while (cfg.vif.mon_cb.rst_n !== 1'b1);
    forever begin
      seq_item_port.get_next_item(req);
      @(cfg.vif.mon_cb);
      cfg.vif.valid <= 1'b1;
      cfg.vif.data  <= req.data;
      `AI_EMIT("DRV", TRANSACTION, req.key, "", req.kv(), "", "");
      seq_item_port.item_done();
      @(cfg.vif.mon_cb);
      cfg.vif.valid <= 1'b0;
    end
  endtask
endclass

class xfer_agent extends uvm_agent;
  `uvm_component_utils(xfer_agent)

  xfer_agent_cfg cfg;
  xfer_sequencer sqr;
  xfer_driver    drv;
  xfer_monitor   mon;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(xfer_agent_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "xfer_agent_cfg not set")
    mon     = xfer_monitor::type_id::create("mon", this);
    mon.cfg = cfg;
    if (cfg.is_active == UVM_ACTIVE) begin
      sqr     = xfer_sequencer::type_id::create("sqr", this);
      drv     = xfer_driver::type_id::create("drv", this);
      drv.cfg = cfg;
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    if (drv != null) drv.seq_item_port.connect(sqr.seq_item_export);
  endfunction
endclass

// Stimulus: keys are created here with the SAME prefix the input monitor uses.
class xfer_seq extends uvm_sequence #(xfer_item);
  `uvm_object_utils(xfer_seq)

  string            key_prefix = "port";
  rand int unsigned n_items;
  constraint c_n { n_items inside {[8:32]}; }

  function new(string name = "xfer_seq");
    super.new(name);
  endfunction

  task body();
    repeat (n_items) begin
      xfer_item it;
      it = xfer_item::type_id::create("it");
      start_item(it);
      if (!it.randomize())
        `uvm_fatal("RAND", "xfer_item randomization failed")
      it.key = ai_log::next_key(key_prefix);
      finish_item(it);
    end
  endtask
endclass

`endif // XFER_AGENT_SVH
