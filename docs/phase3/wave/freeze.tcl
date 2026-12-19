set sigs [list \
  tb_core.clk \
  tb_core.dut.if_pc \
  tb_core.dut.idex_pc_q \
  tb_core.dut.exmem_alu_result_q \
  tb_core.dut.mem_stall \
  tb_core.dut.mem_stage_inst.tlb_hit \
  tb_core.dut.mem_stage_inst.c_ready \
  tb_core.dut.memwb_valid_q \
  tb_core.dut.memwb_repeat_q \
  tb_core.dut.memwb_retire ]
gtkwave::addSignalsFromList $sigs
gtkwave::/Edit/Highlight_All
gtkwave::/Edit/Data_Format/Hex
gtkwave::/Edit/UnHighlight_All
gtkwave::setZoomRangeTimes 100000 360000