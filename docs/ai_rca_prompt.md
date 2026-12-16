# RCA agent instructions for AILOG output

Give this file to the RCA agent together with `run.log`, `ailog.jsonl` and the file list.
It applies the evidence policy of the paper (Section V) to the ailog/2 format. Following LogPrompt [8], it uses a
fixed procedure, a required answer format and worked examples, instead of free-form reading. All example
values below are illustrative.

## 1. Procedure

Do not read `run.log` from start to finish. Query it.

1. **Orient.** `ailog_query.py run.log --brief` prints the header (unit map with RTL instances, number of checks) and the
   digest (failures grouped by transaction chain, origin candidate, last agreement, pending state).
2. **Pick the chain.** Take the chain whose first failure is earliest. Treat later chains as possible consequences
   until shown otherwise. The main log shows at most `max_show` failures per check; `[AIDIGEST] count ..` lines
   give the real totals, and `ailog.jsonl` holds every failure (`--check <id> --fail-only`).
3. **Go to the lowest level.** The digest `origin=` is a *candidate*: the lowest-level failure, then the earliest.
   Confirm it. Read that failure record in full: `--level L1 --fail-only` or `--trace <chain root>`.
4. **Bound the fault.** `last_ok=` is the last agreement on the chain before its first failure. The fault entered
   between that check and the failing check. When both are in the same unit, the fault is inside that unit.
5. **Check the TB before the RTL.**
   - `from=` is the input the expected value was computed from. `via=` is the model that computed it.
     `ailog_query.py ailog.jsonl --check-info <check_id>` gives what is compared (the catalog is in the sidecar;
     query only the checks you need).
   - If `from=` already disagrees with the producer's output (compare with the link record), the fault is upstream
     or in the connection, not in this unit.
   - If the model name or its parameters do not match the configuration (`cfg=`), suspect the TB model.
6. **Check configuration.** `cfg_in_flight=old->new` means the configuration changed while the transaction was
   inside the unit. Decide which version the specification requires for that transaction before blaming either side.
   `--cfg` lists all configuration changes.
7. **Check the topology.** The unit map lists each unit's ports. On a fan-out, one producer feeds several
   consumers: if every consumer path fails, suspect the producer; if only one fails, suspect that consumer or its
   link.
8. **Check timing.** On a TIMEOUT or a hang, the pending records (`*_STATE`, `oldest=`, `oldest_t_in=`) show which
   unit holds which transaction since when (an open span). For wrong-but-passing behaviour, `ailog.jsonl --slow 5`
   lists latency outliers.
9. **Read source last, and narrowly.** Open the RTL instance given by `wave=` (or the unit map), around the logic
   that drives the failing port. Request a waveform only for the `wave=[t0,t1]` window and only if source is not
   enough.

## 2. Answer format

```
ROOT CAUSE   : <one sentence>
CLASS        : RTL bug | TB model bug | configuration/sequence issue | unknown
LOCATION     : <RTL instance> <file:line if known>
EVIDENCE     : #<seq> <why>, #<seq> <why>, ...   (cite record numbers; at least the failing and the last_ok record)
RULED OUT    : <alternatives and the record that rules each out>
PATCH        : <minimal change>
CONFIDENCE   : high | medium | low  — <what evidence would change it>
```

## 3. Worked example A: data fault inside a submodule

Digest and failure record:

```
[AIDIGEST] failures=3 chains=1 first=#9
[AIDIGEST] chain=a.in#0 origin=L1:sys_env.ab_env.b_env:B_IO@85000#9 last_ok=L1:sys_env.ab_env.a_env:A_IO@65000#6
           path=L1:..b_env:B_IO@85000>L2:..ab_env:AB_IO@85000>L3:sys_env:SYS_C_IO@105000>L3:sys_env:SYS_D_IO@105000 cfg=cfg#0{b_key=0x55}
[AILOG] #9 f1=b.in#0 f2=L1:sys_env.ab_env.b_env:B_IO f3=SCB_MISMATCH{link=b.out#0,t_in=65000,lat=20000}
        f4=checkpoint{expected=0x68,actual=0x69,delta=0x01}
        | from=b.in#0(0x3d) via=xor55 last_ok=L1:sys_env.ab_env.a_env:A_IO@65000#6 chain=a.in#0
          wave=[65000,85000]:tb.dut.u_ab.u_b cfg=cfg#0{b_key=0x55}
```

Reasoning:
- **Same cause:** there is one chain. The L2 `AB_IO` and L3 `SYS_C_IO`/`SYS_D_IO` failures share root `a.in#0`, so they are
  consequences of the L1 failure.
- **b's input was correct:** `last_ok` is `A_IO` (a's output was correct). The trace shows `AB_LINK` passing with
  `b.in#0 = 0x3d`.
- **The TB model is consistent:** `0x3d ^ 0x55 = 0x68`, matching `expected`, and `cfg` says `b_key=0x55`.
- **The fault is in b:** only bit 0 differs (`delta=0x01`). The latency is normal.

```
ROOT CAUSE   : u_b output bit 0 is wrong for input 0x3d (expected 0x3d^0x55=0x68, got 0x69).
CLASS        : RTL bug
LOCATION     : tb.dut.u_ab.u_b, logic driving out_data[0]
EVIDENCE     : #9 B_IO mismatch delta=0x01; #6 A_IO pass (a correct); AB_LINK pass b.in#0=0x3d (input correct)
RULED OUT    : TB model (0x3d^0x55=0x68, cfg b_key=0x55); upstream (AB_LINK pass); config change (no cfg_in_flight)
PATCH        : fix the XOR constant / bit 0 term in u_b
CONFIDENCE   : high — would drop if other inputs show a different bit pattern (then suspect a shared path)
```

## 4. Worked example B: configuration changed while in flight

```
[AILOG] #41 f1=b.in#7 f2=L1:sys_env.ab_env.b_env:B_IO f3=SCB_MISMATCH{link=b.out#7,t_in=300000,lat=60000}
        f4=checkpoint{expected=0x12,actual=0x47,delta=0x55}
        | from=b.in#7(0x47) via=xor55 ... cfg=cfg#1{b_key=0x00} cfg_in_flight=cfg#1->cfg#2
[AILOG] #40 f1=cfg#2 f2=L-:uvm_test_top:CFG_CFG f3=INVARIANT_SNAPSHOT{} f4=snapshot{b_key=0x55}
```

Reasoning:
- **The configuration changed mid-transaction:** `cfg#2` (#40) was written while `b.in#7` was inside b
  (`cfg_in_flight=cfg#1->cfg#2`).
- **Each side used a different version:** `delta=0x55` is exactly the key difference. The DUT applied the old key
  (0x00) and the TB model applied the new one (0x55).
- **The spec decides:** whether this is an RTL bug or a TB model bug depends on which version the specification
  requires for an in-flight transaction.

```
CLASS        : configuration/sequence issue (decide by spec: key sampled at input or at output?)
EVIDENCE     : #41 delta=0x55 == key change; #40 cfg#2 written at t inside [t_in, t_in+lat]
CONFIDENCE   : high for the mechanism, low for blame until the spec rule is checked
```

## 5. Rules

- Cite record numbers (`#seq`) for every claim. Do not state values you did not read from a record or a file.
- The digest origin is a candidate. If the faulty logic has no sub-env, the origin can point at the first unit that
  *observes* the effect, not at the unit that causes it.
- Prefer one precise source read over many broad ones. Do not ask for a full waveform.
