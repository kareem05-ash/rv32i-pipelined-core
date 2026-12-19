set sigs [list \
  tb_cache.clk \
  tb_cache.req_valid \
  tb_cache.req_addr \
  tb_cache.resp_ready \
  tb_cache.dut.state_q \
  tb_cache.m_valid \
  tb_cache.m_addr \
  tb_cache.m_ready \
  tb_cache.hit_count \
  tb_cache.miss_count ]
gtkwave::addSignalsFromList $sigs
gtkwave::/Edit/Highlight_All
gtkwave::/Edit/Data_Format/Hex
gtkwave::/Edit/UnHighlight_All
gtkwave::setZoomRangeTimes 20000 190000