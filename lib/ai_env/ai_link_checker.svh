`ifndef AI_LINK_CHECKER_SVH
`define AI_LINK_CHECKER_SVH

// Boundary checker between two child units (producer.out -> consumer.in).
// Lives in the PARENT unit. Two jobs:
//   1. check the connection: consumer input == glue(producer output)
//   2. link keys across units: f1 = producer key, link = consumer key
// Both child monitors observe the same connection; items are paired in order,
// independent of which monitor writes first in a time step.
class ai_link_checker #(type T = ai_item) extends uvm_component;
  `uvm_component_param_utils(ai_link_checker #(T))

  uvm_analysis_imp_ai_in  #(T, ai_link_checker #(T)) prod_imp;   // producer.ap("out")
  uvm_analysis_imp_ai_out #(T, ai_link_checker #(T)) cons_imp;   // consumer.ap("in")

  ai_model #(T) glue;              // logic between the units; null = direct wire.
                                   // glue.predict() == null: item not routed to this consumer
  string        check_id = "LINK";

  protected T m_prod_q[$];
  protected T m_cons_q[$];

  function new(string name, uvm_component parent);
    super.new(name, parent);
    prod_imp = new("prod_imp", this);
    cons_imp = new("cons_imp", this);
  endfunction

  function void end_of_elaboration_phase(uvm_phase phase);
    ai_log::declare_check(get_full_name(), check_id, "cons.in==glue(prod.out)",
                          (glue == null) ? "wire" : glue.desc(), `__FILE__);
  endfunction

  function void write_ai_in(T t);
    m_prod_q.push_back(t);
    pair_up();
  endfunction

  function void write_ai_out(T t);
    m_cons_q.push_back(t);
    pair_up();
  endfunction

  protected function void pair_up();
    while (m_prod_q.size() != 0) begin
      T p, c, e;
      p = m_prod_q[0];
      e = (glue == null) ? p : glue.predict(p);
      if (e == null) begin             // routed elsewhere: no consumer item expected
        void'(m_prod_q.pop_front());
        continue;
      end
      if (m_cons_q.size() == 0) break; // wait for the consumer side
      void'(m_prod_q.pop_front());
      c = m_cons_q.pop_front();
      `AI_CHK(check_id, p.key, c.key, "", e.compare(c), e.val(), c.val(), e.delta(c),
              {p.key, "(", p.val(), ")"}, (glue == null) ? "wire" : glue.desc(), "");
    end
  endfunction

  function void snapshot();
    `AI_PENDING({check_id, "_STATE"}, (m_prod_q.size() != 0) ? m_prod_q[0].key : "-",
                m_prod_q.size() + m_cons_q.size(),
                $sformatf("prod_pending=%0d,cons_pending=%0d", m_prod_q.size(), m_cons_q.size()));
  endfunction
endclass

`endif // AI_LINK_CHECKER_SVH
