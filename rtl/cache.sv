// ============================================================
// cache.sv — Direct-mapped, write-through, no-write-allocate
// data cache (Phase 3).
//
// Organization : NUM_SETS sets x 1 way x BLOCK_SIZE bytes
// Load hit     : combinational, resp_ready = 1 (no stall)
// Load miss    : FSM refills the whole line one word at a time,
//                then the same request hits and completes
// Store        : always written through to backing memory
//                (stalls until mem_resp_ready). On a hit the cached
//                copy is updated; on a miss the cache is NOT
//                allocated (no-write-allocate).
//
// Contract with the pipeline: while resp_ready == 0 the request
// (req_valid/we/addr/wdata/size) must be held stable. The request
// completes on the clock edge where resp_ready == 1.
// Requests must be naturally aligned (Phase 2 traps misaligned
// accesses before they reach MEM).
//
// Counters: every completed access is counted once as a hit or a
// miss (the post-refill retry of a load is not counted again).
// ============================================================
module cache #(
    parameter int NUM_SETS   = 16,
    parameter int BLOCK_SIZE = 16, // bytes per cache line
    parameter int ASSOC      = 1   // only 1 (direct-mapped) is implemented
) (
    input  logic        clk,
    input  logic        rst_n,

    // CPU-side request interface
    input  logic        req_valid,
    input  logic        req_we,
    input  logic [31:0] req_addr,
    input  logic [31:0] req_wdata,
    input  logic [1:0]  req_size,      // 00=byte, 01=half, 10=word
    input  logic        req_unsigned,  // loads: zero-extend
    output logic [31:0] resp_rdata,
    output logic        resp_ready,

    // Backing-memory interface
    output logic        mem_req_valid,
    output logic        mem_req_we,
    output logic [31:0] mem_req_addr,
    output logic [31:0] mem_req_wdata,
    output logic [1:0]  mem_req_size,
    input  logic [31:0] mem_resp_rdata,
    input  logic        mem_resp_ready,

    // Statistics
    output logic [31:0] hit_count,
    output logic [31:0] miss_count
);

  localparam int WORDS  = BLOCK_SIZE / 4;
  localparam int OFF_W  = $clog2(BLOCK_SIZE);
  localparam int WOFF_W = OFF_W - 2;
  localparam int IDX_W  = $clog2(NUM_SETS);
  localparam int TAG_W  = 32 - IDX_W - OFF_W;

  initial begin
    if (ASSOC != 1) $fatal(1, "cache: only ASSOC=1 (direct-mapped) is implemented");
  end

  typedef enum logic {S_IDLE, S_REFILL} state_e;
  state_e state_q;

  // ---------------- storage ----------------
  logic [31:0]        data_q [NUM_SETS][WORDS];
  logic [TAG_W-1:0]   tag_q  [NUM_SETS];
  logic [NUM_SETS-1:0] valid_q;

  // ---------------- address split ----------------
  logic [IDX_W-1:0]  idx;
  logic [TAG_W-1:0]  tag;
  logic [WOFF_W-1:0] woff;

  assign idx  = req_addr[OFF_W +: IDX_W];
  assign tag  = req_addr[31:OFF_W+IDX_W];
  assign woff = req_addr[OFF_W-1:2];

  logic [31:0] line_word;
  logic        hit;
  assign line_word = data_q[idx][woff];
  assign hit       = valid_q[idx] && (tag_q[idx] == tag);

  // ---------------- refill bookkeeping ----------------
  logic [31-OFF_W:0] fill_base_q;   // line address being fetched
  logic [WOFF_W-1:0] wcnt_q;        // next word to fetch
  logic              refill_done_q; // next hit is the retry of a counted miss

  logic [IDX_W-1:0] fill_idx;
  logic [TAG_W-1:0] fill_tag;
  assign fill_idx = fill_base_q[IDX_W-1:0];
  assign fill_tag = fill_base_q[31-OFF_W:IDX_W];

  // ---------------- load data extraction ----------------
  logic [31:0] shifted;
  assign shifted = line_word >> {req_addr[1:0], 3'b000};

  always_comb begin
    case (req_size)
      2'b00:   resp_rdata = req_unsigned ? {24'd0, shifted[7:0]}
                                         : {{24{shifted[7]}}, shifted[7:0]};
      2'b01:   resp_rdata = req_unsigned ? {16'd0, shifted[15:0]}
                                         : {{16{shifted[15]}}, shifted[15:0]};
      default: resp_rdata = line_word;
    endcase
  end

  // ---------------- store merge (for write hits) ----------------
  logic [31:0] st_base_mask, st_mask, st_new;

  always_comb begin
    case (req_size)
      2'b00:   st_base_mask = 32'h0000_00FF;
      2'b01:   st_base_mask = 32'h0000_FFFF;
      default: st_base_mask = 32'hFFFF_FFFF;
    endcase
    st_mask = st_base_mask << {req_addr[1:0], 3'b000};
    st_new  = (line_word & ~st_mask) | ((req_wdata << {req_addr[1:0], 3'b000}) & st_mask);
  end

  // ---------------- combinational outputs ----------------
  always_comb begin
    mem_req_valid = 1'b0;
    mem_req_we    = 1'b0;
    mem_req_addr  = req_addr;
    mem_req_wdata = req_wdata;
    mem_req_size  = req_size;
    resp_ready    = !req_valid;

    case (state_q)
      S_IDLE: begin
        if (req_valid) begin
          if (req_we) begin
            mem_req_valid = 1'b1;
            mem_req_we    = 1'b1;
            resp_ready    = mem_resp_ready;
          end else begin
            resp_ready    = hit;
          end
        end
      end
      S_REFILL: begin
        mem_req_valid = 1'b1;
        mem_req_addr  = {fill_base_q, wcnt_q, 2'b00};
        mem_req_wdata = 32'd0;
        mem_req_size  = 2'b10;
      end
      default: ;
    endcase
  end

  // ---------------- array writes (no reset needed) ----------------
  logic store_commit, fill_we, fill_last;
  assign store_commit = (state_q == S_IDLE) && req_valid && req_we && mem_resp_ready && hit;
  assign fill_we      = (state_q == S_REFILL) && mem_resp_ready;
  assign fill_last    = fill_we && (wcnt_q == WOFF_W'(WORDS - 1));

  always_ff @(posedge clk) begin
    if (store_commit) data_q[idx][woff]         <= st_new;
    if (fill_we)      data_q[fill_idx][wcnt_q]  <= mem_resp_rdata;
    if (fill_last)    tag_q[fill_idx]           <= fill_tag;
  end

  // ---------------- control state ----------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state_q       <= S_IDLE;
      valid_q       <= '0;
      wcnt_q        <= '0;
      fill_base_q   <= '0;
      refill_done_q <= 1'b0;
      hit_count     <= 32'd0;
      miss_count    <= 32'd0;
    end else begin
      case (state_q)
        S_IDLE: begin
          if (req_valid) begin
            if (req_we) begin
              refill_done_q <= 1'b0;
              if (mem_resp_ready) begin
                if (hit) hit_count  <= hit_count + 32'd1;
                else     miss_count <= miss_count + 32'd1;
              end
            end else if (hit) begin
              if (refill_done_q) refill_done_q <= 1'b0;
              else               hit_count     <= hit_count + 32'd1;
            end else begin
              miss_count    <= miss_count + 32'd1;
              state_q       <= S_REFILL;
              wcnt_q        <= '0;
              fill_base_q   <= req_addr[31:OFF_W];
              valid_q[idx]  <= 1'b0;
              refill_done_q <= 1'b0;
            end
          end
        end

        S_REFILL: begin
          if (mem_resp_ready) begin
            if (fill_last) begin
              valid_q[fill_idx] <= 1'b1;
              refill_done_q     <= 1'b1;
              state_q           <= S_IDLE;
            end else begin
              wcnt_q <= wcnt_q + WOFF_W'(1);
            end
          end
        end

        default: state_q <= S_IDLE;
      endcase
    end
  end

endmodule : cache
