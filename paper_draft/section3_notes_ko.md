# Section III / Table I 개정 + Section VII 추가 — 변경 사항 정리 (B안)

| 파일 | 내용 |
|---|---|
| `section3_draft.md` | Section III 전체와 Table I 교체본 (영문). **평가한 레코드 계약만** 포함 |
| `section7_addition_draft.md` | Section VII에 넣을 단락 (제시 계층 4개, 제안·미평가), VIII에 붙일 문장 1개, 선택 사항인 Table IV |

## 1. 핵심 변경

| 항목 | 기존 | 개정 |
|---|---|---|
| Section III 범위 | 4-field | 4-field 계약만 다룸 (제목 유지). 평가된 내용만 남김 |
| SW 논문 인용 방식 | field와 논문의 1:1 대응 | **방법 단위**(III.A의 G1–G4). 각 논문이 실제로 보인 것을 함께 명시 |
| F1 근거 | DeepTraLog | 분산 추적 trace context [13], [14]를 주 근거로 하고, DeepTraLog는 활용 사례 (LLM 방법이 아님을 명시) |
| F3 근거 | *"log structure affects LLM analysis [8]"* | LogPrompt는 prompt 전략의 효과만 보였다고 정정하고, F3의 효과는 **가설**로 명시 |
| F4 근거 | LDB | 유지. "TB에서는 checker가 oracle"이라는 차이를 명시 |
| Table I | Field / UVM feature / Related work / Original UART | Field / 기록 내용 / UVM feature / 채택한 방법 / **그 연구가 보인 것** / Original UART. 표 아래에 "4개 field를 묶어서(C) 평가했고, field별 효과는 분리하지 않았다"를 명시 |
| 제시 계층 | — | Section VII의 새 run-in 단락 **"Arrange the evidence for selective reading."** 에 배치. "Easy to parse does not mean easy to use" 단락 바로 뒤에 들어가서, 그 단락이 지적한 문제(로그 크기, 처음부터 끝까지 읽기)에 대한 제안으로 이어짐 |

## 2. 다른 절 수정 목록

- **II.B:** LogPrompt 문장을 정정하고, 분산 추적 [13], [14] 문장을 추가합니다.
- **VII:** `section7_addition_draft.md`의 단락을 삽입합니다.
- **VIII:** "Section VII의 제시 계층을 C-off 대비 하나씩 평가" 문장을 추가합니다.
- **참고문헌:** [13] Dapper, [14] OpenTelemetry Logs Data Model을 추가합니다.
- **유지:** Listing 1, Figure 2, III.C 레코드 문법(실험에서 쓴 문법)은 그대로 둡니다.

## 3. 아직 확인이 필요한 것

- **[13], [14] 서지 정보:** 제가 기억한 내용으로 썼습니다. Dapper 저자 목록과 report 번호, OTel URL과 접근일을 확인해 주세요.
- **인용 수치:** LDB와 Agentless는 원문을 다시 확인하지 않아서 정성적으로만 서술했습니다.
- **Table IV:** 페이지 여유가 있을 때만 넣으면 됩니다. 본문 단락만으로도 내용은 완결됩니다.

## 4. reference code와의 대응

| 논문 위치 | 코드 |
|---|---|
| III (레코드 계약) | `ai_log_pkg.sv`의 `emit` / `chk` (F1–F4, `link`) |
| VII-1 Header | `print_header()`, `register_unit()`, `declare_check()` |
| VII-2 실패 확장 | `chk()`의 `from`/`via`, `emit()`의 `last_ok`/`chain`/`wave` |
| VII-3 Digest | `print_digest()` |
| VII-5 두 채널 (VII-4는 Spans) | `ailog.jsonl` sidecar. `+AI_LOG_PASS=log`가 논문의 C 조건 |

## 5. R2 / R3 / R4 반영 (Section VII 단락에 추가됨)

| 항목 | 논문 초안 | 코드 |
|---|---|---|
| R2 config chain | 실패 확장에 "진입/진출 시 config 버전" 추가. 근거는 논문 VI.A의 configuration-interaction 버그 [11] | `ai_log::cfg_write()` / `cfg_now()` / `cfg_desc()`, scoreboard의 `cfg_domain` |
| R4 span | 새 계층 "Spans" 추가. 근거는 분산 추적의 span [13] | scoreboard F3의 `t_in`, `lat`, `max_lat` → TIMEOUT `<id>_LAT`, `*_LAT_STATS`, pending의 `oldest_t_in` |
| R3 에이전트 지시문 | 단락 끝에 "LogPrompt [8]처럼 고정 절차, 답변 형식, 예시를 함께 준다" 추가. Table IV에 행 추가 | `docs/ai_rca_prompt.md` |
