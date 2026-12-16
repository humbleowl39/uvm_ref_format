# uvm_ref_format — reference: bottom-up unit envs + AI-readable logs

Reference for *"Feed the AI, Don't Lead the AI"* (DVCon 2027). It shows **how to structure a UVM TB** so that an LLM
agent can do RCA from the log: (1) the TB hierarchy and (2) the log structure. It is not a TB for a real DUT; there is
no DUT and no tb_top. Copy the rules in Section 1. Section 2 lists what is optional.

## 1. Rules

### Hierarchy

| # | Rule | Where |
|---|---|---|
| H1 | **One unit env per RTL unit, bottom-up.** A leaf unit verifies one submodule. A parent unit *contains* its child units and is itself contained by its parent. | `ai_unit_base` |
| H2 | **Uniform, named port view.** Every unit, leaf or composite, exposes `ap(port)`, `model(out_port)`, `sqr(port)`, `key_prefix(port)`. A parent composes a child only through this view, never through its insides. | `ai_unit_env #(T)` |
| H3 | **A parent adds exactly three things:** (a) port wiring to its children, including the TB unit → RTL instance mapping (`cfg.propagate()`); (b) one `ai_link_checker` per internal connection, and one per consumer of a fan-out; (c) one `ai_scoreboard` per data path through its own ports. | `ab_unit_env`, `sys_unit_env` |
| H4 | **No new reference model above the leaves.** A parent path model is the chain of the child models along that path (`ai_chain_model`). For routing, a model returns `null`. For fan-in, use one scoreboard with `in_order = 0`. | `ai_model`, `ai_scoreboard` |
| H5 | **Drive only external inputs.** Only the child on the parent's input drives, and only if the parent drives. Internal ports are observed, never driven. | `*_cfg::propagate()` |
| H6 | **One root unit per test.** The outermost unit prints the header, pending state and digest. Several envs → wrap them in one parent unit. | `ai_unit_base` (warns on a second root) |
| H7 | **Level comes from containment, not names:** leaf = L1, parent = 1 + max(child). | `ai_unit_base` |

### Log

| # | Rule | Where |
|---|---|---|
| L1 | **One function for every record.** `` `AI_EMIT `` / `` `AI_CHK `` → `ai_log::emit`. No direct `uvm_info`/`uvm_error` in TB components (`uvm_fatal` for setup errors is allowed). | `ai_log_lint.py` |
| L2 | **Four fields on every record:** `[AILOG] #seq f1=<key> f2=<Ln>:<unit>:<check> f3=<EVENT>{link=..,..} f4=<state>` | `ai_log_pkg` |
| L3 | **Keys per port, joined by `link=`.** Keys joined by links form one transaction chain; it can be followed across all units. | monitors, scoreboards, link checkers |
| L4 | **Every check leaves a record.** Pass = `CHECKPOINT`, fail = failure event with `expected/actual/delta`. A failure also carries `from` (input of the expected value), `via` (model) and `last_ok` (last agreement on its chain). | `ai_log::chk` |
| L5 | **Main log = what an agent reads first:** header (unit map + RTL scope), failures, pending/config snapshots, digest. **Everything else → sidecar** (`ailog.jsonl`): passes, transactions, statistics, check catalog. | `emit`, `stat` |
| L6 | **Cap failures per check in the main log** (`+AI_LOG_MAX_SHOW=3`). The rest go to the sidecar, are still counted as UVM_ERROR (`AILOG_SUPPRESSED`), and are summarised in the digest (`count .. fails=N shown=3`). | `emit`, `print_digest` |

## 2. Optional (add when needed)

| Feature | Use when | Where |
|---|---|---|
| Configuration chain: `ai_log::cfg_write()` → `cfg#n`, failures show `cfg=` / `cfg_in_flight=` | Configuration can change during a test | `ai_log_pkg`, `ai_scoreboard.cfg_domain` |
| Spans: `t_in`, `lat` in F3, latency bound `max_lat` → `TIMEOUT`, open spans in pending | Latency, stall or hang bugs matter | `ai_scoreboard` |
| `+AI_LOG_FMT=legacy`, `no_f1..no_f4`, `+AI_LOG_PASS=log` | Experiments (paper conditions C-off, field ablation, full C) | `ai_log_pkg` |
| Agent instructions | Running an LLM RCA agent on the log | `docs/ai_rca_prompt.md` |

## 3. Example hierarchy

```
sys_env (L3)  ports in, out_c, out_d                         ┌─► [c] ─► sys.out_c
├─ ab_env (L2)  ports in, out           sys.in ─► [a]─►[b] ─┤
│  ├─ a_env (L1)   scb A_IO                                  └─► [d] ─► sys.out_d
│  ├─ b_env (L1)   scb B_IO
│  ├─ link_ab      AB_LINK     a.out -> b.in
│  └─ scb          AB_IO       ab.in -> chain(a,b) -> ab.out
├─ c_env (L1)      scb C_IO
├─ d_env (L1)      scb D_IO
├─ link_abc        SYS_C_LINK  ab.out -> c.in       fan-out: one link checker per consumer
├─ link_abd        SYS_D_LINK  ab.out -> d.in
├─ scb_c           SYS_C_IO    sys.in -> chain(ab,c) -> sys.out_c   one scoreboard per output path
└─ scb_d           SYS_D_IO    sys.in -> chain(ab,d) -> sys.out_d
```

The bring-up order uses the same classes at every step: `leaf_a_test` → `ab_test` → `sys_test`.

## 4. What the main log looks like

Illustrative (written by hand, not captured from a run): `sys_test`, a bug in submodule b.

```
[AIHDR] schema ailog/2 f1=key f2=level:unit:check ... max_show=3
[AIHDR] unit L3 sys_env rtl=tb.dut ports=in,out_c,out_d children=ab_env+c_env+d_env
[AIHDR] unit L2 sys_env.ab_env rtl=tb.dut.u_ab ports=in,out children=a_env+b_env
[AIHDR] unit L1 sys_env.ab_env.b_env rtl=tb.dut.u_ab.u_b ports=in,out children=none
[AIHDR] checks=17 catalog=sidecar (ailog_query.py ailog.jsonl --check-info <check_id>)
[AILOG] #9 f1=b.in#0 f2=L1:sys_env.ab_env.b_env:B_IO f3=SCB_MISMATCH{link=b.out#0,t_in=65000,lat=20000}
        f4=checkpoint{expected=0x68,actual=0x69,delta=0x01}
        | from=b.in#0(0x3d) via=xor55 last_ok=L1:sys_env.ab_env.a_env:A_IO@65000#6 chain=a.in#0
          wave=[65000,85000]:tb.dut.u_ab.u_b cfg=cfg#0{b_key=0x55}
...
[AIDIGEST] failures=96 chains=24 first=#9
[AIDIGEST] chain=a.in#0 origin=L1:sys_env.ab_env.b_env:B_IO@85000#9 last_ok=... path=L1:..B_IO>L2:..AB_IO>L3:..SYS_C_IO>L3:..SYS_D_IO
[AIDIGEST] count L1:sys_env.ab_env.b_env:B_IO fails=24 shown=3 (rest in ailog.jsonl)
```

Query tool (`lib/ai_log/ailog_query.py`): `--brief` (header + digest), `--trace KEY`, `--last-ok KEY`,
`--check-info ID` (sidecar), `--level / --unit / --check / --fail-only`, `--slow N`, `--cfg`.

## 5. Files

```
lib/ai_log/   ai_log_pkg.sv, ai_log_macros.svh   record contract, header, failure context, digest, sidecar
              ailog_query.py, ai_log_lint.py
lib/ai_env/   ai_item, ai_model + ai_chain_model, ai_scoreboard, ai_link_checker,
              ai_unit_base / ai_unit_env #(T)     project-independent base classes
example/      vip/ xfer_*   env/ leaf (L1), ab (L2), sys (L3, fan-out), example_tests   example.f
docs/         ai_rca_prompt.md                   RCA agent instructions + worked examples
paper_draft/  section3_draft.md, section7_addition_draft.md, section3_notes_ko.md
```

## 6. Assumptions and status

- **F1 by ordinal** (`<unit>.<port>#<n>`): valid for in-order, lossless ports only. A reordering unit needs a
  tag-carried key.
- **The digest origin is a candidate** (lowest level, then earliest), not a verdict.
- **RTL scope is set by hand** in `propagate()`.
- **Verification so far:** elaborated with slang (pyslang 12.2) against accellera uvm-core with 0 errors; negative
  controls with injected typos were detected. The query tool was exercised on synthetic logs.
  **Not yet simulated with VCS**, so the runtime behaviour (header, digest, sidecar, suppressed-error counting) has
  not been observed.
