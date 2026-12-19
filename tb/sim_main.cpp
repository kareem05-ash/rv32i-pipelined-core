// ============================================================
// sim_main.cpp — C++ main for the *coverage* build (`make cov`).
//
// Verilator's generated --binary main does not write the functional
// coverage database, so this main is identical to it except that it
// writes the counts at the end of the run:
//
//     Vtb_core_cov +PROGRAM=x.hex +COV_FILE=cov/x.dat
//
// If +COV_FILE is absent nothing is written.
// ============================================================
#include <memory>
#include <string>

#include "Vtb_core.h"
#include "verilated.h"
#include "verilated_cov.h"

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> ctx{new VerilatedContext};
    ctx->commandArgs(argc, argv);
    const std::unique_ptr<Vtb_core> top{new Vtb_core{ctx.get()}};

    while (!ctx->gotFinish()) {
        top->eval();
        if (!top->eventsPending()) break;
        ctx->time(top->nextTimeSlot());
    }
    top->final();

    // commandArgsPlusMatch returns "+COV_FILE=<path>" (or "" if absent)
    const std::string arg = ctx->commandArgsPlusMatch("COV_FILE");
    const std::string prefix = "+COV_FILE=";
    if (arg.size() > prefix.size()) {
        ctx->coveragep()->write(arg.substr(prefix.size()).c_str());
    }
    return 0;
}
