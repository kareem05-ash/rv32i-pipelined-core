// ============================================================
// mem_backend.sv — dmem with a fixed access latency.
// A request held on the interface completes in the cycle where
// resp_ready == 1, i.e. LATENCY cycles after it was first
// presented (LATENCY=1 -> ready in the same cycle, like dmem).
// Writes hit dmem exactly once, in the ready cycle.
// ============================================================
module mem_backend #(
    parameter int LATENCY = 4,
    parameter int BYTES   = 16384
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        req_valid,
    input  logic        req_we,
    input  logic [31:0] req_addr,
    input  logic [31:0] req_wdata,
    input  logic [1:0]  req_size,
    input  logic        req_unsigned,
    output logic [31:0] resp_rdata,
    output logic        resp_ready
);

  localparam logic [7:0] LAST = 8'(LATENCY - 1);

  logic [7:0] cnt_q;

  assign resp_ready = req_valid && (cnt_q == LAST);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)                        cnt_q <= 8'd0;
    else if (!req_valid || resp_ready) cnt_q <= 8'd0;
    else                               cnt_q <= cnt_q + 8'd1;
  end

  dmem #(.BYTES(BYTES)) u_dmem (
      .clk        (clk),
      .addr       (req_addr),
      .wdata      (req_wdata),
      .we         (req_valid && req_we && resp_ready),
      .size       (req_size),
      .is_unsigned(req_unsigned),
      .rdata      (resp_rdata)
  );

endmodule : mem_backend
