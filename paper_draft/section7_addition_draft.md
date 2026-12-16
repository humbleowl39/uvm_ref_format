# Section VII addition draft (option B)

> Insert directly after the paragraph **"Easy to parse does not mean easy to use."** in Section VII.
> The text keeps the run-in heading style of Section VII. Everything here is a proposal and is not evaluated.
> Reference numbers [13], [14] are the new entries from `section3_draft.md`.

---

**Arrange the evidence for selective reading.** The four fields say *what* each record must contain. They do not say
which records an agent should read first, or which context should be stated once instead of on every line. In
condition C every passing checkpoint went to the main log. Those records made the log large without guiding the
agent to the few lines that mattered. We propose five presentation layers that keep F1–F4 on every event record and
change only where information appears. We have implemented them in a reference library but not evaluated them.

1. **Header and check catalog.** At the start of the run, the outermost environment prints a unit map. The check
   catalog is written to the sidecar file (item 5) and queried per check, because it grows with the number of checks.
   - The unit map gives each verification unit's level, its TB path, and the RTL instance it observes.
   - The check catalog gives, for each `check_id`, what is compared, which model produced the expected value, and the
     source file.
   - Context common to many records is stated once, as resource attributes are in OpenTelemetry [14]. The structure is
     visible before any source file is opened, as with the repository skeleton of Agentless [7]. This targets the
     number of files requested.
2. **Failure-local context.** A failure record additionally carries:
   - the input from which the expected value was computed, and the model that computed it;
   - the last passing checkpoint on the same transaction chain;
   - a waveform window that ends at the failure, for the RTL instance of the reporting unit;
   - the configuration version under which the transaction entered and left the unit. Every configuration change
     gets its own key, so a change that happens while a transaction is inside a unit is reported explicitly. This
     targets the configuration-interaction bugs of Section VI.A [11], which a data-only chain cannot connect.

   Passing checkpoints then need not appear in the main log, because the failure points to the last one (the
   block-level verdict of LDB [6]). The window supports the "least costly evidence first" step of Section V.
3. **Run digest.** At the end of the run, the outermost environment groups failures by transaction chain (keys
   joined by links) and marks an origin candidate: the failure at the lowest level, then the earliest. This applies the
   Section V policy inside the testbench. It is a heuristic and can mislead when a fault's effects never reach the
   ports of any sub-environment (Section V.C).
4. **Spans.** Each unit comparison records when the transaction entered the unit and its latency. Pending records
   name the oldest transaction still inside each unit and since when. A hang is then located by the open span, not
   only by counts, and a value-correct but late transaction becomes visible. This is the span of distributed tracing
   [13], applied to one unit.
5. **Two channels.** The main log keeps the header, failure and snapshot records, and the digest. A sidecar file keeps
   every record for tool-based retrieval by key or check. The main log then no longer grows with the number of passing
   comparisons. Failures are capped per check in the main log (three by default); the rest go to the sidecar, are
   still counted as errors, and are totalled in the digest. A fault that corrupts every transaction therefore adds
   a few lines to the main log, not one line per transaction and level.

A failure record in this arrangement could read:

```
[AILOG] #9 f1=b.in#0 f2=L1:sys_env.ab_env.b_env:B_IO f3=SCB_MISMATCH{link=b.out#0,t_in=65000,lat=20000}
        f4=checkpoint{expected=0x68,actual=0x69,delta=0x01}
        | from=b.in#0(0x3d) via=xor55 last_ok=L1:sys_env.ab_env.a_env:A_IO@65000#6
          chain=a.in#0 wave=[65000,85000]:tb.dut.u_ab.u_b cfg=cfg#0{b_key=0x55}
```

The sequence number orders records that share a timestamp. F2 names only the level, unit and check, because the full
path is in the header. `delta` states how the values differ (here, bit 0) rather than only that they differ. The agent side matters as much: the
format was designed for queries, but in our runs the agent read the log from start to finish. Following LogPrompt [8],
we pair the layers with fixed instructions: a reading procedure that applies the Section V policy, a required answer
format that cites record numbers, and worked examples. Whether these layers and instructions recover the benefit
that the full format did not show is open. Each can be tested alone against C-off with the existing harness.

---

## Section VIII addition (future work)

Append to the last paragraph of Section VIII:

> We also plan to evaluate the presentation layers proposed in Section VII one at a time against C-off: header, failure-local context (including configuration versions), run digest, spans, the two-channel split, and the agent instructions.

---

## Optional: compact table for VII (only if space allows)

**Table IV. Proposed presentation layers (not evaluated).**

| Layer | Content | Method adopted from | Targets |
|---|---|---|---|
| Header | Unit map (level, TB path → RTL instance); check catalog in the sidecar, queried per check | Shared resource attributes [14]; repository skeleton [7] | Files requested |
| Failure-local context | Provenance of the expected value, last agreement, chain root, waveform window, configuration version | Last verified block, LDB [6]; trace context [13] | Log size; TB-vs-RTL decision; configuration bugs |
| Run digest | Failures grouped by chain; origin candidate | Section V policy (this work) | First-cause selection |
| Spans | Entry time and latency per unit; open spans in pending records | Spans of distributed tracing [13] | Hangs; timing-flow bugs |
| Two channels | Main log: failures and summaries; sidecar: all records | Structured logging practice [14] | Log size; log-only success |
| Agent instructions | Reading procedure, answer format, worked examples | Prompting strategies, LogPrompt [8] | Agent reads selectively |
