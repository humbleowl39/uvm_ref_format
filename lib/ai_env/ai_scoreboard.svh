`ifndef AI_SCOREBOARD_SVH
`define AI_SCOREBOARD_SVH

// Unit scoreboard: checks ONE data path through a unit's own ports
// (in port(s) -> model -> out port). Every unit, at every level, owns one per path.
//   in_order = 1  pipeline / fan-out: outputs come in input order
//   in_order = 0  fan-in: several input aps connect to in_imp; an output matches
//                 any pending expected item (mismatch reported against the oldest)
//   model returns null -> the input does not go to this path (routing)
// Each comparison leaves a record:
//   f1 = input key, link = output key
//   F3   t_in / lat        span of the transaction inside the unit (R4)
//   ext  from / via / cfg  provenance of the expected value, configuration
//                          version on entry and exit (R2)
class ai_scoreboard #(type T = ai_item) extends uvm_scoreboard;
  `uvm_component_param_utils(ai_scoreboard #(T))

  uvm_analysis_imp_ai_in  #(T, ai_scoreboard #(T)) in_imp;
  uvm_analysis_imp_ai_out #(T, ai_scoreboard #(T)) out_imp;

  ai_model #(T) model;                 // set by the owning unit env
  string        check_id   = "UNIT_IO";// set by the owning unit env
  string        cfg_domain = "cfg";    // configuration domain this unit depends on
  realtime      max_lat    = 0;        // latency bound; 0 = no bound (TIMEOUT if exceeded)
  bit           in_order   = 1'b1;     // 0 for fan-in paths

  protected T            m_in_q[$];    // input as observed (span start, provenance)
  protected T            m_exp_q[$];   // expected output
  protected string       m_cfg_q[$];   // cfg version when the input entered
  protected int unsigned m_n_in, m_n_out, m_n_lat;
  protected realtime     m_lat_min, m_lat_max, m_lat_sum;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    in_imp  = new("in_imp", this);
    out_imp = new("out_imp", this);
  endfunction

  // Check catalog entries (header). Models are complete after connect_phase.
  function void end_of_elaboration_phase(uvm_phase phase);
    ai_log::declare_check(get_full_name(), check_id, "out==model(in)", model.desc(), `__FILE__);
    ai_log::declare_check(get_full_name(), {check_id, "_SPURIOUS"}, "out_without_in", "-", `__FILE__);
    if (max_lat > 0)
      ai_log::declare_check(get_full_name(), {check_id, "_LAT"},
                            $sformatf("lat<=%0t", max_lat), "-", `__FILE__);
  endfunction

  function void write_ai_in(T t);
    T e;
    m_n_in++;
    e = model.predict(t);
    if (e == null) return;             // not routed to this path
    e.key = t.key;
    m_in_q.push_back(t);
    m_exp_q.push_back(e);
    m_cfg_q.push_back(ai_log::cfg_now(cfg_domain));
  endfunction

  function void write_ai_out(T t);
    T        i, e;
    string   cfg_in, span;
    realtime lat;
    int      k;
    m_n_out++;
    if (m_exp_q.size() == 0) begin
      `AI_EMIT({check_id, "_SPURIOUS"}, INVARIANT_BREAK, t.key, "", t.kv(),
               ai_log::snapshot($sformatf("pending=0,n_in=%0d,n_out=%0d", m_n_in, m_n_out)),
               "Unexpected output");
      return;
    end
    k = 0;                              // in order: the oldest pending item
    if (!in_order)
      foreach (m_exp_q[j]) if (m_exp_q[j].compare(t)) begin k = j; break; end
    i      = m_in_q[k];
    e      = m_exp_q[k];
    cfg_in = m_cfg_q[k];
    m_in_q.delete(k);
    m_exp_q.delete(k);
    m_cfg_q.delete(k);

    // ---- span (R4)
    lat  = t.t_obs - i.t_obs;
    span = $sformatf("t_in=%0t,lat=%0t", i.t_obs, lat);
    m_n_lat++;
    if (m_n_lat == 1 || lat < m_lat_min) m_lat_min = lat;
    if (lat > m_lat_max) m_lat_max = lat;
    m_lat_sum += lat;

    `AI_CHK(check_id, e.key, t.key, span, e.compare(t), e.val(), t.val(), e.delta(t),
            {i.key, "(", i.val(), ")"}, model.desc(),
            ai_log::cfg_desc(cfg_in, ai_log::cfg_now(cfg_domain)));

    if (max_lat > 0 && lat > max_lat)
      `AI_EMIT({check_id, "_LAT"}, TIMEOUT, e.key, t.key, span,
               ai_log::snapshot($sformatf("bound=%0t,lat=%0t", max_lat, lat)),
               $sformatf("Latency %0t exceeds %0t", lat, max_lat));
  endfunction

  // End of test / timeout: open spans (entered, not left) and latency statistics.
  function void snapshot();
    `AI_PENDING({check_id, "_STATE"}, (m_exp_q.size() != 0) ? m_exp_q[0].key : "-",
                m_exp_q.size(),
                $sformatf("pending=%0d,oldest_t_in=%0t,n_in=%0d,n_out=%0d", m_exp_q.size(),
                          (m_in_q.size() != 0) ? m_in_q[0].t_obs : 0.0, m_n_in, m_n_out));
    // Latency statistics are metrics, not failures: sidecar only (query with --slow).
    if (m_n_lat != 0)
      ai_log::stat(get_full_name(), {check_id, "_LAT_STATS"},
                   $sformatf("n=%0d,lat_min=%0t,lat_avg=%0t,lat_max=%0t",
                             m_n_lat, m_lat_min, m_lat_sum / real'(m_n_lat), m_lat_max),
                   `__FILE__, `__LINE__);
  endfunction
endclass

`endif // AI_SCOREBOARD_SVH
