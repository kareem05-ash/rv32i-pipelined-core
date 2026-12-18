set sigs [list \
  tb_tlb.clk \
  tb_tlb.lookup_valid \
  tb_tlb.vaddr \
  tb_tlb.tlb_hit \
  tb_tlb.refill_en \
  tb_tlb.refill_vpn \
  tb_tlb.refill_ppn \
  tb_tlb.paddr \
  tb_tlb.hit_count \
  tb_tlb.miss_count ]
gtkwave::addSignalsFromList $sigs
gtkwave::/Edit/Highlight_All
gtkwave::/Edit/Data_Format/Hex
gtkwave::/Edit/UnHighlight_All
gtkwave::setZoomRangeTimes 15000 120000