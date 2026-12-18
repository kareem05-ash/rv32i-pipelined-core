| Program | Mode | Cycles | Instrs | CPI | CPI (ideal mem) | Mem-stall cycles | D$ hit % | TLB hit % | Trace vs golden |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :---: |
| loc_spatial | cache+tlb | 4763 | 2567 | 1.855 | 1.003 | 2189 | 74.9 | 99.6 | PASS |
| loc_spatial | no cache | 4113 | 2567 | 1.602 | 1.003 | 1539 | 0.0 | 0.0 | PASS |
| loc_temporal | cache+tlb | 5664 | 5446 | 1.040 | 1.025 | 81 | 99.5 | 99.8 | PASS |
| loc_temporal | no cache | 8658 | 5446 | 1.590 | 1.025 | 3075 | 0.0 | 0.0 | PASS |
| loc_conflict | cache+tlb | 10012 | 1288 | 7.773 | 1.005 | 8717 | 0.0 | 99.6 | PASS |
| loc_conflict | no cache | 2834 | 1288 | 2.200 | 1.005 | 1539 | 0.0 | 0.0 | PASS |
| loc_tlb_fit | cache+tlb | 1381 | 1129 | 1.223 | 1.065 | 179 | 96.9 | 96.9 | PASS |
| loc_tlb_fit | no cache | 1973 | 1129 | 1.748 | 1.065 | 771 | 0.0 | 0.0 | PASS |
| loc_tlb_thrash | cache+tlb | 5066 | 2153 | 2.353 | 1.034 | 2840 | 96.9 | 0.0 | PASS |
| loc_tlb_thrash | no cache | 3765 | 2153 | 1.749 | 1.034 | 1539 | 0.0 | 0.0 | PASS |
| mem_func | cache+tlb | 688 | 149 | 4.617 | 1.074 | 528 | 7.5 | 17.5 | PASS |
| mem_func | no cache | 280 | 149 | 1.879 | 1.074 | 120 | 0.0 | 0.0 | PASS |
