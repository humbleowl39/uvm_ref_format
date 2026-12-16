# uvm_ref_format — bottom-up unit env + AI가 읽기 좋은 log 레퍼런스

DVCon 2027 논문 *"Feed the AI, Don't Lead the AI"* 의 참조 코드입니다. LLM 에이전트가 log만으로 RCA를 할 수 있도록 **UVM TB를 어떻게 구성할지**를 두 가지 측면에서 보여줍니다. 하나는 TB 계층 구조이고, 다른 하나는 log 구조입니다.

실제 DUT용 TB가 아니라서 DUT와 tb_top은 없습니다. **1절의 규칙을 따라 하면 되고**, 2절은 선택 사항입니다. 논문 초안은 `paper_draft/`에 있습니다.

## 1. 규칙

### 계층 구조

| # | 규칙 |
|---|---|
| H1 | **RTL unit마다 unit env 하나, bottom-up으로.** leaf는 submodule 하나를 검증하고, 부모는 자식 unit을 포함하며, 그 부모를 다시 상위 unit이 포함합니다. |
| H2 | **이름 붙은 같은 포트 뷰.** 모든 unit은 `ap(port)`, `model(out_port)`, `sqr(port)`, `key_prefix(port)`를 제공합니다. 부모는 이 뷰로만 자식을 조립합니다. |
| H3 | **부모가 추가하는 것은 세 가지뿐입니다.** (a) 자식 포트 연결과 TB unit → RTL instance 매핑(`propagate()`), (b) 내부 연결마다 link checker 하나(fan-out이면 소비자마다 하나), (c) 자기 포트를 지나는 data path마다 scoreboard 하나 |
| H4 | **leaf 위에서는 새 reference model을 만들지 않습니다.** 부모 path의 model은 그 path에 있는 자식 model을 이어 붙인 chain입니다. 경로 분기(routing)에서는 model이 `null`을 반환하고, fan-in이면 scoreboard 하나에 `in_order = 0`을 씁니다. |
| H5 | **외부 입력만 drive합니다.** 부모의 입력 포트에 붙은 자식만, 부모가 drive할 때만 drive합니다. 내부 포트는 관찰만 합니다. |
| H6 | **test당 root unit은 하나.** 가장 바깥 unit이 header, pending, digest를 출력합니다. env가 여러 개면 부모 unit 하나로 묶습니다. root가 두 개면 경고를 냅니다. |
| H7 | **레벨은 포함 관계로 정합니다.** leaf가 L1이고, 부모는 1 + 자식 레벨의 최댓값입니다. |

### log 구조

| # | 규칙 |
|---|---|
| L1 | **모든 기록은 함수 하나로.** `` `AI_EMIT `` / `` `AI_CHK ``만 씁니다. `uvm_info`/`uvm_error` 직접 호출은 금지합니다(lint로 검사). 설정 오류용 `uvm_fatal`은 허용합니다. |
| L2 | **모든 레코드에 4 field:** `[AILOG] #seq f1=<key> f2=<Ln>:<unit>:<check> f3=<EVENT>{link=..} f4=<state>` |
| L3 | **key는 포트마다 만들고 `link=`로 잇습니다.** 이어진 key들이 transaction chain이 되어, 모든 unit에 걸쳐 추적할 수 있습니다. |
| L4 | **모든 비교는 기록을 남깁니다.** 통과하면 `CHECKPOINT`, 실패하면 `expected/actual/delta`와 `from`(expected 계산의 입력), `via`(model), `last_ok`(chain의 마지막 일치 지점)를 남깁니다. |
| L5 | **main log에는 에이전트가 먼저 읽을 것만 둡니다.** header(unit 지도와 RTL scope), 실패, pending과 config snapshot, digest입니다. **나머지는 sidecar**(`ailog.jsonl`)에 둡니다: 통과 기록, transaction, 통계, check catalog |
| L6 | **check별 실패 출력 상한**(`+AI_LOG_MAX_SHOW=3`). 상한을 넘은 실패는 sidecar에만 기록하되 UVM_ERROR로는 계속 셉니다(`AILOG_SUPPRESSED`). digest에는 `count .. fails=N shown=3`으로 요약됩니다. |

## 2. 선택 사항

| 기능 | 언제 쓰나 |
|---|---|
| config chain (`cfg_write`, `cfg=`, `cfg_in_flight=`) | test 도중에 설정이 바뀔 수 있을 때 |
| span (`t_in`, `lat`, `max_lat` → TIMEOUT, pending의 열린 span) | 지연, stall, hang 버그가 중요할 때 |
| `+AI_LOG_FMT=legacy`, `no_f1..4`, `+AI_LOG_PASS=log` | 실험용 (논문의 C-off, field ablation, C 조건) |
| 에이전트 지시문 `docs/ai_rca_prompt.md` | LLM RCA 에이전트를 돌릴 때 |

## 3. 예시 계층

`sys(L3) = ab(L2){a, b} → fan-out → c, d`. 구조도와 출력 예시는 `README.md`의 3절과 4절을 참고하세요.

## 4. 가정과 검증 상태

- **F1 ordinal 방식:** 순서가 유지되고 데이터가 빠지지 않는 포트에서만 유효합니다.
- **origin:** 휴리스틱으로 고른 후보이고 판정이 아닙니다.
- **RTL scope:** 사람이 직접 적습니다.
- **검증한 것:** slang elaboration error 0건, 일부러 넣은 오타는 모두 검출했습니다.
- **검증하지 않은 것:** **VCS 시뮬레이션은 아직 하지 않았습니다.** header, digest, sidecar, 숨긴 실패의 개수 세기가 실제 실행에서 맞게 동작하는지는 아직 관찰하지 못했습니다.
