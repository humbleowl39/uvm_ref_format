`ifndef AI_ITEM_SVH
`define AI_ITEM_SVH

// Base item: carries the F1 key and knows how to print itself for F3 / F4.
class ai_item extends uvm_sequence_item;
  string   key;     // F1, e.g. "a.in#3"
  realtime t_obs;   // observation time, set by the monitor (span start / end)

  `uvm_object_utils_begin(ai_item)
    `uvm_field_string(key, UVM_ALL_ON | UVM_NOCOMPARE)
  `uvm_object_utils_end

  function new(string name = "ai_item");
    super.new(name);
  endfunction

  // F3 payload fragment "k=v,k=v" (no spaces)
  virtual function string kv();
    return "";
  endfunction

  // F4 value (no spaces, no commas), e.g. "0x3c"
  virtual function string val();
    return "";
  endfunction

  // F4 delta against another item: HOW it differs (e.g. xor "0x01"), not only THAT.
  virtual function string delta(ai_item other);
    return "differs";
  endfunction
endclass

`endif // AI_ITEM_SVH
