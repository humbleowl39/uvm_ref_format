// -----------------------------------------------------------------------------
// ai_log_pkg : AI-readable evidence for LLM-driven RCA on UVM logs
//
// Two parts (paper: (1) = Section III, (2) = Section VII proposal; see paper_draft/):
//
// (1) Record contract: one line per event, four fields
//     [AILOG] #<seq> f1=<key> f2=<Ln>:<unit>:<check_id> f3=<EVENT>{link=<key>,k=v} f4=<state>
//       F1 transaction key per observation port ("a.in#3"); link= ties two keys
//       F2 level of the enclosing unit env, unit id, check site id
//       F3 fixed event vocabulary (ai_event_e) + payload
//       F4 checkpoint{expected,actual,delta} | snapshot{k=v,...}
//
// (2) Presentation layers on top of the contract
//     [AIHDR]    once at start : record schema, unit map (level, RTL scope), check count
//                                (the check catalog itself goes to the sidecar)
//     failure    extension     : " | from=.. via=.. last_ok=.. chain=.. wave=.. cfg=.."
//     [AIDIGEST] once at end   : failures grouped by transaction chain, origin candidate,
//                                last agreement, pending state
//     sidecar    ailog.jsonl   : EVERY record (passes, transactions, statistics) and the
//                                check catalog, for tool queries; the main log keeps
//                                failures, pending/config snapshots, header, digest
//
// Plusargs (same compiled image):
//   +AI_LOG_FMT=contract (default) | legacy | no_f1..no_f4
//   +AI_LOG_PASS=log    also print passing CHECKPOINTs in the main log ("full" mode = paper's C)
//   +AI_LOG_TXN=log     also print TRANSACTION records in the main log (UVM_HIGH)
//   +AI_LOG_JSONL=<file>|none   sidecar path (default ailog.jsonl)
//   +AI_LOG_MAX_SHOW=<n>        failures shown in the main log per check (default 3, 0 = all);
//                               the rest go to the sidecar and are still COUNTED as
//                               UVM_ERROR (id AILOG_SUPPRESSED, display off)
//
// Configuration chain (R2): cfg_write() gives every configuration change a key
// "<domain>#<n>". Units stamp the version current when a transaction ENTERS and
// when it LEAVES; a failure shows "cfg=<ver>{values}" and, if the version changed
// while the transaction was inside the unit, "cfg_in_flight=<old>-><new>".
// -----------------------------------------------------------------------------
`ifndef AI_LOG_PKG_SV
`define AI_LOG_PKG_SV
`timescale 1ns/1ps

package ai_log_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"

  typedef enum int {
    // detection  -> UVM_ERROR
    SCB_MISMATCH,
    TIMEOUT,
    PROTOCOL_VIOLATION,
    INVARIANT_BREAK,
    // observation -> UVM_INFO
    CHECKPOINT,           // a comparison that passed
    INVARIANT_SNAPSHOT,   // TB state (pending items, counters)
    TRANSACTION           // an item seen on a port
  } ai_event_e;

  typedef enum int { AI_FMT_CONTRACT, AI_FMT_LEGACY } ai_fmt_e;

  class ai_log;

    typedef struct {
      int unsigned level;
      string       id;        // path without "uvm_test_top."
      string       rtl;       // RTL instance the unit observes
      string       ports;     // "in,out_c,out_d"
      string       children;
    } unit_t;

    typedef struct {
      string comp_path;
      string check_id;
      string cmp;
      string model;
      string src;
    } check_t;

    typedef struct {
      longint unsigned seq;
      string           t;
      int unsigned     level;
      string           loc;
      string           key;
      string           root;
      string           last_ok;   // last agreement on the chain at failure time
      string           cfg;       // configuration version(s) of the failing transaction
    } fail_t;

    // ---- configuration
    local static bit          m_init;
    local static ai_fmt_e     m_fmt = AI_FMT_CONTRACT;
    local static bit          m_drop[4];
    local static bit          m_pass_log;
    local static bit          m_txn_log;
    local static int          m_fd;
    local static int unsigned m_max_show = 3;
    local static bit          m_hdr_done, m_dig_done;
    local static string       m_root_unit;

    // ---- static context (header)
    local static unit_t       m_units[string];   // unit path -> info
    local static string       m_unit_order[$];   // registration order (bottom-up)
    local static check_t      m_checks[$];
    local static string       m_run_info[$];

    // ---- dynamic state (records, digest)
    local static longint unsigned m_seq;
    local static int unsigned     m_key_cnt[string];
    local static string           m_parent[string];    // key  -> upstream key (union-find)
    local static string           m_last_ok[string];   // root -> "<loc>@<t>#<seq>"
    local static realtime         m_last_ok_t[string];
    local static realtime         m_first_t[string];
    local static fail_t           m_fails[$];
    local static string           m_pending[$];
    local static int unsigned     m_fail_cnt[string];  // loc -> failures
    local static string           m_fail_order[$];     // locs in first-failure order
    local static int unsigned     m_cfg_cnt[string];   // domain -> next version number
    local static string           m_cfg_cur[string];   // domain -> current cfg key
    local static string           m_cfg_val[string];   // cfg key -> "k=v,k=v"

    // ================================================================ config
    static function void init();
      string s;
      if (m_init) return;
      m_init = 1;
      if ($value$plusargs("AI_LOG_FMT=%s", s)) begin
        case (s)
          "contract": m_fmt = AI_FMT_CONTRACT;
          "legacy"  : m_fmt = AI_FMT_LEGACY;
          "no_f1"   : m_drop[0] = 1'b1;
          "no_f2"   : m_drop[1] = 1'b1;
          "no_f3"   : m_drop[2] = 1'b1;
          "no_f4"   : m_drop[3] = 1'b1;
          default   : uvm_report_warning("AILOG_CFG", $sformatf("Unknown +AI_LOG_FMT=%s", s));
        endcase
      end
      if ($value$plusargs("AI_LOG_PASS=%s", s)) m_pass_log = (s == "log");
      if ($value$plusargs("AI_LOG_TXN=%s",  s)) m_txn_log  = (s == "log");
      begin
        int n;
        if ($value$plusargs("AI_LOG_MAX_SHOW=%d", n)) m_max_show = n;
      end
      // Suppressed failures: counted as UVM_ERROR, not displayed.
      uvm_root::get().set_report_severity_id_action(UVM_ERROR, "AILOG_SUPPRESSED", UVM_COUNT);
      s = "ailog.jsonl";
      void'($value$plusargs("AI_LOG_JSONL=%s", s));
      if (m_fmt != AI_FMT_LEGACY && s != "none") m_fd = $fopen(s, "w");
    endfunction

    static function bit is_failure(ai_event_e ev);
      return (ev inside {SCB_MISMATCH, TIMEOUT, PROTOCOL_VIOLATION, INVARIANT_BREAK});
    endfunction

    // =============================================================== helpers
    static function string clean(string s);
      string r;
      r = s;
      for (int i = 0; i < r.len(); i++)
        if (r[i] == " " || r[i] == ",") r[i] = "_";
      return r;
    endfunction

    static function string basename(string path);
      for (int i = path.len() - 1; i >= 0; i--)
        if (path[i] == "/") return path.substr(i + 1, path.len() - 1);
      return path;
    endfunction

    static function string json_str(string s);
      string r;
      r = "\"";
      for (int i = 0; i < s.len(); i++) begin
        if (s[i] == "\"" || s[i] == "\\") r = {r, "\\"};
        r = {r, string'(s[i])};
      end
      return {r, "\""};
    endfunction

    static function string now();
      return $sformatf("%0t", $realtime);
    endfunction

    // F1: fresh key "<prefix>#<n>" (stimulus side)
    static function string next_key(string prefix);
      int unsigned n;
      if (!m_key_cnt.exists(prefix)) m_key_cnt[prefix] = 0;
      n = m_key_cnt[prefix];
      m_key_cnt[prefix] = n + 1;
      return $sformatf("%s#%0d", prefix, n);
    endfunction

    // ---- transaction chains: keys joined by link= form one chain; the root is
    // the most-upstream key. Order of records within a time step does not matter.
    static function string root_of(string k);
      string r;
      r = k;
      while (m_parent.exists(r) && m_parent[r] != r) r = m_parent[r];
      return r;
    endfunction

    // 'down' (consumer side) joins the chain of 'up' (producer side).
    local static function void link_keys(string up, string down);
      string ru, rd;
      if (!m_parent.exists(up)) m_parent[up] = up;
      if (!m_parent.exists(down)) m_parent[down] = down;
      ru = root_of(up);
      rd = root_of(down);
      if (ru == rd) return;
      m_parent[rd] = ru;
      if (m_first_t.exists(rd) && (!m_first_t.exists(ru) || m_first_t[rd] < m_first_t[ru]))
        m_first_t[ru] = m_first_t[rd];
      if (m_last_ok_t.exists(rd) && (!m_last_ok_t.exists(ru) || m_last_ok_t[rd] > m_last_ok_t[ru])) begin
        m_last_ok_t[ru] = m_last_ok_t[rd];
        m_last_ok[ru]   = m_last_ok[rd];
      end
    endfunction

    // F4: state snapshot body
    static function string snapshot(string kv);
      return {"snapshot{", kv, "}"};
    endfunction

    // ======================================================= static context
    // Called by ai_unit_base at end_of_elaboration (bottom-up).
    static function void register_unit(string path, int unsigned lvl, string rtl, string ports,
                                       string children);
      unit_t u;
      u.level    = lvl;
      u.id       = (path.len() > 13 && path.substr(0, 12) == "uvm_test_top.") ?
                   path.substr(13, path.len() - 1) : path;
      u.rtl      = rtl;
      u.ports    = ports;
      u.children = children;
      m_units[path] = u;
      m_unit_order.push_back(path);
    endfunction

    // Called by every component that owns a failing check (scoreboard, link checker).
    static function void declare_check(string comp_path, string check_id, string cmp,
                                       string model, string src);
      check_t c;
      foreach (m_checks[i])
        if (m_checks[i].check_id == check_id && unit_of(m_checks[i].comp_path) == unit_of(comp_path))
          uvm_report_warning("AILOG_CAT", $sformatf("check_id %s declared twice in one unit", check_id));
      c.comp_path = comp_path;
      c.check_id  = check_id;
      c.cmp       = cmp;
      c.model     = model;
      c.src       = basename(src);
      m_checks.push_back(c);
    endfunction

    static function void add_run_info(string kv);
      m_run_info.push_back(kv);
    endfunction

    // Path of the nearest enclosing registered unit ("" if none).
    static function string unit_of(string path);
      string p;
      p = path;
      forever begin
        int i;
        if (m_units.exists(p)) return p;
        for (i = p.len() - 1; i > 0; i--) if (p[i] == ".") break;
        if (i <= 0) return "";
        p = p.substr(0, i - 1);
      end
    endfunction

    // F2 value: "<Ln>:<unit id>:<check_id>"
    static function string loc_of(string path, string check_id);
      string u;
      u = unit_of(path);
      if (u == "") return {"L-:", path, ":", clean(check_id)};
      return $sformatf("L%0d:%s:%s", m_units[u].level, m_units[u].id, clean(check_id));
    endfunction

    // ============================================================ the emitter
    // The ONE logging function. 'link' relates this record's key to another key;
    // 'ext' is failure-local context (from/via), extended here with chain info.
    static function void emit(string     path,
                              string     check_id,
                              ai_event_e ev,
                              string     key,
                              string     link       = "",
                              string     payload    = "",
                              string     f4         = "",
                              string     legacy_msg = "",
                              string     ext        = "",
                              string     file       = "",
                              int        line       = 0,
                              string     cfg        = "",
                              bit        side_only  = 1'b0);   // 1: sidecar only, never the main log
      string           loc, root, t, f3pl, ext_full, msg, upath;
      longint unsigned seq;
      bit              fail, show;
      init();

      if (m_fmt == AI_FMT_LEGACY) begin
        if (is_failure(ev)) uvm_report_error(path, legacy_msg, UVM_NONE, file, line);
        return;
      end

      m_seq++;
      seq   = m_seq;
      t     = now();
      fail  = is_failure(ev);
      upath = unit_of(path);
      loc   = loc_of(path, check_id);
      if (key == "") key = "-";

      // ---- transaction chain bookkeeping (root = most upstream key, union-find)
      root = key;
      if (key != "-") begin
        if (!m_parent.exists(key)) m_parent[key] = key;
        if (link != "") link_keys(key, link);
        root = root_of(key);
        if (!m_first_t.exists(root)) m_first_t[root] = $realtime;
      end

      f3pl = (link == "") ? payload : ((payload == "") ? {"link=", link} : {"link=", link, ",", payload});

      // ---- failure-local extension
      ext_full = ext;
      if (fail && key != "-") begin
        realtime t0;
        string   rtl;
        ext_full = {ext_full, " last_ok=", m_last_ok.exists(root) ? m_last_ok[root] : "none",
                    " chain=", root};
        t0  = m_last_ok_t.exists(root) ? m_last_ok_t[root] : m_first_t[root];
        rtl = (upath == "") ? "" : m_units[upath].rtl;
        if (rtl != "") ext_full = {ext_full, $sformatf(" wave=[%0t,%s]:%s", t0, t, rtl)};
      end
      if (cfg != "") ext_full = {ext_full, " cfg=", cfg};

      if (ev == CHECKPOINT && key != "-") begin
        m_last_ok[root]   = $sformatf("%s@%s#%0d", loc, t, seq);
        m_last_ok_t[root] = $realtime;
      end
      if (fail) begin
        fail_t f;
        if (!m_fail_cnt.exists(loc)) begin
          m_fail_cnt[loc] = 0;
          m_fail_order.push_back(loc);
        end
        m_fail_cnt[loc]++;
        f.seq   = seq;
        f.t     = t;
        f.level = (upath == "") ? 0 : m_units[upath].level;
        f.loc   = loc;
        f.key   = key;
        f.root    = root;
        f.last_ok = m_last_ok.exists(root) ? m_last_ok[root] : "none";
        f.cfg     = cfg;
        m_fails.push_back(f);
      end

      // ---- sidecar: every record
      if (m_fd != 0)
        $fwrite(m_fd, "{\"seq\":%0d,\"t\":%s,\"ev\":%s,\"f1\":%s,\"link\":%s,\"f2\":%s,\"payload\":%s,\"f4\":%s,\"chain\":%s,\"ext\":%s,\"src\":%s}\n",
                seq, json_str(t), json_str(ev.name()), json_str(key), json_str(link), json_str(loc),
                json_str(payload), json_str(f4), json_str(root), json_str(ext_full),
                json_str($sformatf("%s:%0d", basename(file), line)));

      // ---- main log: failures + snapshots by default
      show = fail || ev == INVARIANT_SNAPSHOT ||
             (ev == CHECKPOINT && m_pass_log) || (ev == TRANSACTION && m_txn_log);
      if (!show || side_only) return;

      msg = $sformatf("[AILOG] #%0d", seq);
      if (!m_drop[0]) msg = {msg, " f1=", clean(key)};
      if (!m_drop[1]) msg = {msg, " f2=", loc};
      if (!m_drop[2]) msg = {msg, " f3=", ev.name(), "{", f3pl, "}"};
      if (!m_drop[3]) msg = {msg, " f4=", (f4 == "") ? "none" : f4};
      if (fail && ext_full != "") msg = {msg, " |", ext_full};

      if (fail && m_max_show != 0 && m_fail_cnt[loc] > m_max_show)
        uvm_report_error("AILOG_SUPPRESSED", msg, UVM_NONE, file, line);   // counted, not shown
      else if (fail)               uvm_report_error(check_id, msg, UVM_NONE, file, line);
      else if (ev == TRANSACTION)  uvm_report_info(check_id, msg, UVM_HIGH, file, line);
      else if (ev == CHECKPOINT)   uvm_report_info(check_id, msg, UVM_MEDIUM, file, line);
      else                         uvm_report_info(check_id, msg, UVM_LOW, file, line);
    endfunction

    // Check that always leaves a record: pass -> CHECKPOINT, fail -> SCB_MISMATCH.
    static function bit chk(string path,
                            string check_id,
                            string key,
                            string link,
                            string payload,
                            bit    ok,
                            string exp_s,
                            string act_s,
                            string delta_s,
                            string from_s = "",
                            string via_s  = "",
                            string cfg_s  = "",
                            string file   = "",
                            int    line   = 0);
      string f4, ext;
      f4  = $sformatf("checkpoint{expected=%s,actual=%s,delta=%s}", exp_s, act_s,
                      ok ? "none" : ((delta_s == "") ? "differs" : delta_s));
      ext = "";
      if (from_s != "") ext = {ext, " from=", from_s};
      if (via_s  != "") ext = {ext, " via=", via_s};
      emit(path, check_id, ok ? CHECKPOINT : SCB_MISMATCH, key, link, payload, f4,
           ok ? "" : $sformatf("Check failed: expected %s actual %s", exp_s, act_s),
           ext, file, line, cfg_s);
      return ok;
    endfunction

    // Metric record (statistics etc.): sidecar only, never the main log.
    static function void stat(string path, string check_id, string kv,
                              string file = "", int line = 0);
      emit(path, check_id, INVARIANT_SNAPSHOT, "-", "", "", snapshot(kv), "", "", file, line, "", 1'b1);
    endfunction

    // Pending-state record (end of test / timeout). Recorded for the digest when n > 0.
    static function void pending(string path, string check_id, string key, int unsigned n,
                                 string kv, string file = "", int line = 0);
      if (n == 0) return;
      emit(path, check_id, INVARIANT_SNAPSHOT, key, "", "", snapshot(kv), "", "", file, line);
      m_pending.push_back($sformatf("%s n=%0d oldest=%s %s", loc_of(path, check_id), n, key, kv));
    endfunction

    // ==================================================== configuration chain
    // Call on every configuration change (register write seen by a RAL predictor,
    // cfg object update, ...). Returns the new version key, e.g. "cfg#3".
    static function string cfg_write(string path, string domain, string kv,
                                     string file = "", int line = 0);
      string k;
      if (!m_cfg_cnt.exists(domain)) m_cfg_cnt[domain] = 0;
      k = $sformatf("%s#%0d", domain, m_cfg_cnt[domain]);
      m_cfg_cnt[domain] = m_cfg_cnt[domain] + 1;
      m_cfg_cur[domain] = k;
      m_cfg_val[k]      = kv;
      // A configuration change is TB state: shown in the main log.
      emit(path, {"CFG_", domain.toupper()}, INVARIANT_SNAPSHOT, k, "", "", snapshot(kv),
           "", "", file, line);
      return k;
    endfunction

    // Version current now ("none" if the domain was never written).
    static function string cfg_now(string domain);
      return m_cfg_cur.exists(domain) ? m_cfg_cur[domain] : "none";
    endfunction

    // "cfg#3{parity_odd=1}" or, if it changed inside the unit,
    // "cfg#2{..} cfg_in_flight=cfg#2->cfg#3"
    static function string cfg_desc(string ver_in, string ver_out);
      string d;
      if (ver_in == "none" && ver_out == "none") return "";
      if (ver_in == "none") ver_in = "unset";   // entered before the first configuration
      d = {ver_in, m_cfg_val.exists(ver_in) ? {"{", m_cfg_val[ver_in], "}"} : ""};
      if (ver_in != ver_out) d = {d, " cfg_in_flight=", ver_in, "->", ver_out};
      return d;
    endfunction

    // ================================================================ header
    static function void print_header(string root_unit);
      init();
      if (m_fmt == AI_FMT_LEGACY) return;
      if (m_hdr_done) begin
        uvm_report_warning("AILOG_ROOT", $sformatf(
          "More than one root unit (%s, %s): wrap them in one parent unit env", m_root_unit, root_unit));
        return;
      end
      m_hdr_done  = 1;
      m_root_unit = root_unit;
      hdr($sformatf("schema ailog/2 f1=key f2=level:unit:check f3=event{link,t_in,lat,..} f4=state ext=from,via,last_ok,chain,wave,cfg max_show=%0d",
                    m_max_show));
      foreach (m_run_info[i]) hdr({"run ", m_run_info[i]});
      // Unit map, root level first (L3, L2, L1), registration order within a level.
      begin
        int unsigned max_lv;
        max_lv = 0;
        foreach (m_unit_order[i])
          if (m_units[m_unit_order[i]].level > max_lv) max_lv = m_units[m_unit_order[i]].level;
        for (int lv = max_lv; lv >= 1; lv--)
          foreach (m_unit_order[i]) begin
            unit_t u;
            u = m_units[m_unit_order[i]];
            if (u.level == lv)
              hdr($sformatf("unit L%0d %s rtl=%s ports=%s children=%s", u.level, u.id,
                            (u.rtl == "") ? "-" : u.rtl, (u.ports == "") ? "-" : u.ports, u.children));
          end
      end
      // Check catalog: sidecar only (size grows with the number of checks).
      // The agent queries the one it needs: ailog_query.py ailog.jsonl --check-info <check_id>
      hdr($sformatf("checks=%0d catalog=sidecar (ailog_query.py ailog.jsonl --check-info <check_id>)",
                    m_checks.size()));
      if (m_fd != 0)
        foreach (m_checks[i])
          $fwrite(m_fd, "{\"type\":\"check\",\"f2\":%s,\"comp\":%s,\"cmp\":%s,\"model\":%s,\"src\":%s}\n",
                  json_str(loc_of(m_checks[i].comp_path, m_checks[i].check_id)),
                  json_str(last_seg(m_checks[i].comp_path)), json_str(m_checks[i].cmp),
                  json_str((m_checks[i].model == "") ? "-" : m_checks[i].model),
                  json_str(m_checks[i].src));
    endfunction

    local static function void hdr(string s);
      uvm_report_info("AIHDR", s, UVM_NONE);      // printed as "... [AIHDR] <s>"
    endfunction

    local static function string last_seg(string path);
      for (int i = path.len() - 1; i >= 0; i--)
        if (path[i] == ".") return path.substr(i + 1, path.len() - 1);
      return path;
    endfunction

    // ================================================================ digest
    // Failures grouped by transaction chain. Origin candidate = lowest level,
    // then earliest record. A candidate, not a verdict.
    static function void print_digest();
      fail_t grp[string][$];
      string roots[$];
      init();
      if (m_fmt == AI_FMT_LEGACY || m_dig_done) return;
      m_dig_done = 1;

      // Re-resolve roots: chains may have merged after a failure was recorded.
      foreach (m_fails[i]) begin
        string r;
        r = root_of(m_fails[i].key);
        m_fails[i].root = r;
        if (!grp.exists(r)) roots.push_back(r);
        grp[r].push_back(m_fails[i]);
      end

      dig($sformatf("failures=%0d chains=%0d first=%s", m_fails.size(), roots.size(),
                    (m_fails.size() != 0) ? $sformatf("#%0d", m_fails[0].seq) : "none"));
      foreach (roots[r]) begin
        fail_t org;
        fail_t q[$];
        string path;
        if (r == 10) begin
          dig($sformatf("... %0d more chains (see ailog.jsonl)", roots.size() - 10));
          break;
        end
        q    = grp[roots[r]];
        org  = q[0];
        path = "";
        foreach (q[i]) begin
          fail_t f;
          f = q[i];
          if (f.level != 0 && (org.level == 0 || f.level < org.level)) org = f;
          if (i < 4) path = {path, (i == 0) ? "" : ">", $sformatf("%s@%s", f.loc, f.t)};
        end
        if (q.size() > 4) path = {path, $sformatf(">+%0d_more", q.size() - 4)};
        // last_ok = agreement point before the chain's FIRST failure (later passes do not count)
        dig($sformatf("chain=%s origin=%s@%s#%0d last_ok=%s path=%s%s", roots[r], org.loc, org.t,
                      org.seq, q[0].last_ok, path, (org.cfg == "") ? "" : {" cfg=", org.cfg}));
      end
      // Failure counts per check: what the main log did not show.
      foreach (m_fail_order[i])
        if (m_max_show != 0 && m_fail_cnt[m_fail_order[i]] > m_max_show)
          dig($sformatf("count %s fails=%0d shown=%0d (rest in ailog.jsonl)", m_fail_order[i],
                        m_fail_cnt[m_fail_order[i]], m_max_show));
      foreach (m_pending[i]) dig({"pending ", m_pending[i]});
      if (m_fd != 0) $fflush(m_fd);
    endfunction

    local static function void dig(string s);
      uvm_report_info("AIDIGEST", s, UVM_NONE);   // printed as "... [AIDIGEST] <s>"
    endfunction

  endclass

endpackage

`endif // AI_LOG_PKG_SV
