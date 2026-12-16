// -----------------------------------------------------------------------------
// ai_log_macros.svh : call-site macros (inside uvm_component / uvm_sequence).
// EV is a bare ai_event_e literal (SCB_MISMATCH, CHECKPOINT, ...).
// -----------------------------------------------------------------------------
`ifndef AI_LOG_MACROS_SVH
`define AI_LOG_MACROS_SVH

// Any record (info or error, decided by EV). LINK = related key or "".
`define AI_EMIT(CHECK_ID, EV, KEY, LINK, PAYLOAD, F4, LEGACY_MSG) \
  ai_log_pkg::ai_log::emit(get_full_name(), CHECK_ID, ai_log_pkg::EV, KEY, LINK, PAYLOAD, F4, \
                           LEGACY_MSG, "", `__FILE__, `__LINE__)

// Comparison with a record either way (CHECKPOINT / SCB_MISMATCH).
//   PAYLOAD = extra F3 data (e.g. span "t_in=..,lat=.."), FROM = input the expected
//   value was computed from, VIA = model, CFG = ai_log::cfg_desc(..) or "".
`define AI_CHK(CHECK_ID, KEY, LINK, PAYLOAD, OK, EXP_S, ACT_S, DELTA_S, FROM, VIA, CFG) \
  void'(ai_log_pkg::ai_log::chk(get_full_name(), CHECK_ID, KEY, LINK, PAYLOAD, OK, EXP_S, ACT_S, \
                                DELTA_S, FROM, VIA, CFG, `__FILE__, `__LINE__))

// Pending-state record (only when N > 0); feeds the digest.
`define AI_PENDING(CHECK_ID, KEY, N, KV) \
  ai_log_pkg::ai_log::pending(get_full_name(), CHECK_ID, KEY, N, KV, `__FILE__, `__LINE__)

`endif // AI_LOG_MACROS_SVH
