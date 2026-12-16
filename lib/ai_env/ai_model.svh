`ifndef AI_MODEL_SVH
`define AI_MODEL_SVH

// Reference model of ONE data path of a unit: input item -> expected output item.
// Return null when the item does not go to this path (routing / filtering).
class ai_model #(type T = ai_item) extends uvm_object;
  `uvm_object_param_utils(ai_model #(T))

  function new(string name = "ai_model");
    super.new(name);
  endfunction

  // Default: identity (a direct wire).
  virtual function T predict(T in);
    T out;
    $cast(out, in.clone());
    return out;
  endfunction

  // Compact model description: "via=" of a failure record, "model=" in the check catalog.
  virtual function string desc();
    return "wire";
  endfunction
endclass

// Bottom-up reuse of predictors: a parent unit's model for one path is the
// chain of its children's models along that path. No new reference model is
// written at the parent level.
class ai_chain_model #(type T = ai_item) extends ai_model #(T);
  `uvm_object_param_utils(ai_chain_model #(T))

  ai_model #(T) stages[$];

  function new(string name = "ai_chain_model");
    super.new(name);
  endfunction

  virtual function T predict(T in);
    T x;
    x = in;
    foreach (stages[i]) begin
      x = stages[i].predict(x);
      if (x == null) return null;   // routed away by one stage
    end
    return x;
  endfunction

  // "add1>xor55": the chain of child models, readable in one token.
  virtual function string desc();
    string d;
    d = "";
    foreach (stages[i]) d = {d, (i == 0) ? "" : ">", stages[i].desc()};
    return d;
  endfunction
endclass

`endif // AI_MODEL_SVH
