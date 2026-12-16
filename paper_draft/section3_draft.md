# Section III draft (replaces Section III and Table I)

> Draft for review. It replaces the current Section III ("Four Fields for AI-Readable Logs") and Table I.
> Option B: Section III covers only the evaluated record contract. The presentation layers are proposed in a new
> Section VII paragraph (`section7_addition_draft.md`).
> Bracketed numbers refer to the existing reference list, plus two new entries [13], [14] at the end.
> Listing 1 and Figure 2 are unchanged. The record syntax of III.C is the syntax used in the Section VI runs.

---

## III. FOUR FIELDS FOR AI-READABLE LOGS

UVM already provides most of what an agent needs: `get_transaction_id()`, `get_full_name()`, report IDs and messages,
and access to comparator and objection state. The missing piece is consistent use. Engineers choose different IDs and
write free-text messages. Expected and actual values are often printed only when a check fails. An agent must then
read more logs and source files to understand a failure.

This section defines **what each record must contain**: a record contract of four fields. Section VI evaluates the
contract in its full form, condition C, where every record, including every passing comparison, is written to the
simulation log. How records should be arranged in the outputs an agent reads is a separate question; Section VII
discusses it in the light of the results.

### A. Design goals taken from software fault localization

We take *methods* rather than formats from software debugging and observability work. None of the cited works
proposes a log format for verification. The mapping below states what each work showed and what we adopt from it.

- **G1. Correlate the evidence of one operation across components.** Distributed tracing propagates a trace context
  through every component that handles a request and attaches its identifiers to each log record [13], [14].
  DeepTraLog [9] links logs and trace spans through these identifiers and builds a graph of one request's events for
  anomaly detection. It is not an LLM method; we adopt the linkage, not the detector.
- **G2. Localize hierarchically before reading code.** Agentless [7] gives the model a compressed view of the repository
  structure and narrows the search from file to function to line before it generates a patch. We adopt the idea that
  structure should be visible before source is opened.
- **G3. Expose intermediate state and verdicts.** LDB [6] splits a program into blocks and shows intermediate variable
  values after each block, so that the model can verify execution one block at a time. In a testbench the checker
  is already the oracle. We therefore record the checker's verdict at each block boundary, including passing ones,
  instead of asking the model to judge the state.
- **G4. Presentation affects LLM analysis.** LogPrompt [8] shows that the prompting strategy changes the results of
  LLM log parsing and anomaly detection on raw logs. It does not compare structured with unstructured logs. Our use
  of a fixed event vocabulary is therefore a hypothesis, not a result carried over from [8].

### B. The four fields

Each record carries four kinds of information. The contract uses existing UVM features and does not change the UVM
standard.

**F1: Transaction key (G1).** Create a key once for each transaction at the point where it is first observed, and pass
it unchanged through the sequence, driver, monitor and scoreboard. A single search then finds that transaction's
records, in the same way as a trace identifier in distributed tracing [13], [14]. If one operation crosses two domains,
such as a TL-UL write that produces a UART character, each domain keeps its own key. The component that relates
them, such as the scoreboard or a boundary checker, records the link between the two keys.

**F2: Component path and check ID (G2).** Combine the component path with a `check_id` that uniquely identifies the
check site, for example `env.boundary:B_TX_PARITY_IN`. The path identifies the reporting level (Section V), and the ID
identifies the comparison. This gives the agent a location before it opens any source file, which is the first step
of the hierarchical narrowing used by Agentless [7].

**F3: Event type and data (G4).** Use an `event_type` from a fixed list, with key/value data. The failure types are
`SCB_MISMATCH`, `TIMEOUT`, `PROTOCOL_VIOLATION` and `INVARIANT_BREAK`. The observation types are `CHECKPOINT`,
`INVARIANT_SNAPSHOT` and `TRANSACTION`. The testbench states the event type directly rather than leaving the model to
infer it from text. We expect this to help the agent select records (G4), but we do not evaluate the effect of this
field separately (Section VI.C).

**F4: State record (G3).** Record either a comparison checkpoint `{expected, actual, delta}` or a snapshot of TB state.
Examples are outstanding transactions, queue depths, objection count and reset state. Passing comparisons are also
recorded, so the agent can find the last point where the model and the DUT agreed. This is the block-level verdict of
G3. Frequently repeated checks can use a higher UVM verbosity level.

Table I summarizes the contract.

**Table I. Four-field contract: recorded content, adopted method, what that work showed, and the original UART.**

| Field | Recorded content | UVM feature | Method adopted from | What that work showed | Original UART |
|---|---|---|---|---|---|
| F1 key | One key per transaction and domain; relating records carry the link between keys | Transaction ID / item field | Trace context [13], [14]; DeepTraLog [9] | Shared identifiers link logs and spans of one request; [9] uses them to build event graphs for anomaly detection (not an LLM method) | Absent; TL `a_source` is a reused bus tag |
| F2 location | Component path + unique `check_id` | Component name, report ID | Agentless [7] | Hierarchical narrowing (file, function, line) before repair | Path only; scoreboard checks share one ID |
| F3 event | Fixed event vocabulary + key/value data | Report ID / message | LogPrompt [8] | Prompting strategy changes LLM log analysis on raw logs; structured vs. raw logs not compared | Free text and severity |
| F4 state | Checkpoint `{expected, actual, delta}` incl. passing comparisons; TB state snapshot | Comparator, objection, queue state | LDB [6] | Block-level intermediate state lets an LLM verify execution step by step | Values on failure only |

All four fields are evaluated together as condition C (Section VI). The effect of each field is not isolated.

### C. Record format

Each record is one line, with a fixed prefix followed by the four fields in order. A regular expression can select
the records, and simple splitting can separate the fields without a full parser. Individual field values contain no
spaces or commas. The following UART example reports an incorrect parity input on the first transmitted byte. It is
wrapped here for readability.

```
[AILOG] f1=tx#0 f2=uvm_test_top.env.boundary:B_TX_PARITY_IN
        f3=SCB_MISMATCH{fifo_after=none,parity_odd=1}
        f4=checkpoint{expected=0,actual=1,delta=differs}
```

The test assigns `tx#0` when it creates the byte. Seven records in this run's default log use that key: boundary
checks, a submodule data check, and top-level scoreboard comparisons.

### D. One logging function and a format switch

All records from the refactored components pass through one logging function (Listing 1). Those components do not
call `uvm_info` or `uvm_error` directly; a lint rule checks this requirement.

A plusarg selects the output. `+AI_LOG_FMT=contract` prints all four fields. `+AI_LOG_FMT=legacy` prints the same event
in the original OpenTitan style: free text with the component path, values only on failure, and no transaction key or
passing checkpoints. `+AI_LOG_FMT=no_f<k>` removes one field.

C-off and C therefore use the same compiled simulation and differ only in log format. In C, every record, including
every passing checkpoint, is written to the simulation log. This produces much larger logs, as Section VI explains.
RTL assertions and UVM's own messages are outside the contract.

---

### New reference entries

- [13] B. H. Sigelman, L. A. Barroso, M. Burrows, P. Stephenson, M. Plakal, D. Beaver, S. Jaspan, and C. Shanbhag,
  "Dapper, a large-scale distributed systems tracing infrastructure," Google, Tech. Rep. dapper-2010-1, 2010.
- [14] OpenTelemetry Authors, "OpenTelemetry Specification: Logs Data Model,"
  https://opentelemetry.io/docs/specs/otel/logs/data-model/ (accessed <date>).

### Consistency edits needed elsewhere

- **II.B, last paragraph:** replace *"LogPrompt [8] shows that log presentation affects LLM analysis"* with
  *"LogPrompt [8] shows that the prompting strategy changes LLM log analysis"*. Add one sentence on distributed tracing
  [13], [14] as the origin of shared trace identifiers.
- **III.A (old F3 text):** the sentence *"Because log structure affects LLM analysis [8], …"* is removed. Its replacement
  is G4 and the F3 paragraph above.
- **VII:** insert the paragraphs of `section7_addition_draft.md` after "Easy to parse does not mean easy to use".
- **VIII, future work:** add the sentence given at the end of `section7_addition_draft.md`.
