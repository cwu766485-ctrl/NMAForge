// Structured Mutation Catalog for NMAForge CCL UVM v1.8.1 (MUT01-MUT17).
typedef enum int {
    MUT_DRIVER_MAPPING,
    MUT_ARITHMETIC,
    MUT_ADDRESS,
    MUT_COMPLETION,
    MUT_CHECKER,
    MUT_MEM_PRELOAD,
    MUT_MEM_RSP
} ccl_mut_kind_e;

typedef struct {
    string         id;
    ccl_mut_kind_e kind;
    string         description;
    string         expected_checker;
} ccl_mut_entry_t;

class ccl_mutation_suite;
    static function void get_catalog(output ccl_mut_entry_t cat[$]);
        cat.delete();
        cat.push_back('{"MUT01", MUT_DRIVER_MAPPING, "Driver maps M=N (corrupted launch field)", "CCL_STIM_MISMATCH"});
        cat.push_back('{"MUT02", MUT_DRIVER_MAPPING, "Driver drops launch_valid pulse", "CCL_STIM_DROP"});
        cat.push_back('{"MUT03", MUT_DRIVER_MAPPING, "Driver emits duplicate launch_valid pulse", "CCL_STIM_DUP"});
        cat.push_back('{"MUT04", MUT_ARITHMETIC,     "RTL INT8 signed operand changed to unsigned", "CCL_MISMATCH"});
        cat.push_back('{"MUT05", MUT_ARITHMETIC,     "RTL MAC accumulation add changed to sub", "CCL_MISMATCH"});
        cat.push_back('{"MUT06", MUT_ADDRESS,        "Matrix write address shifted by +4 bytes", "CCL_LEDGER"});
        cat.push_back('{"MUT07", MUT_ADDRESS,        "Word req_addr perturbed during stall", "CCL_PROTOCOL"});
        cat.push_back('{"MUT08", MUT_COMPLETION,     "Engine completes with outstanding read > 0", "CCL_EARLY_DONE"});
        cat.push_back('{"MUT09", MUT_COMPLETION,     "Engine issues late write after abort", "CCL_LATE_WRITE"});
        cat.push_back('{"MUT10", MUT_DRIVER_MAPPING, "RTL uses unlatched launch length in last_k", "CCL_MISMATCH|CCL_LEDGER"});
        cat.push_back('{"MUT11", MUT_COMPLETION,     "Watchdog limit forced to 0", "CCL_MISMATCH|CCL_STIM_MISMATCH"});
        cat.push_back('{"MUT12", MUT_COMPLETION,     "Stale completion emitted after reset", "CCL_SB"});
        cat.push_back('{"MUT13", MUT_CHECKER,        "Scoreboard skips SPAD word comparison", "CCL_TEST_FAIL"});
        cat.push_back('{"MUT14", MUT_CHECKER,        "SVA a_word_req_stable deleted", "!CCL_PROTOCOL"});
        cat.push_back('{"MUT15", MUT_CHECKER,        "Golden model output word corrupted", "CCL_MISMATCH"});
        cat.push_back('{"MUT16", MUT_MEM_PRELOAD,    "1-bit corruption during SPAD preload", "CCL_MEM_PRELOAD"});
        cat.push_back('{"MUT17", MUT_MEM_RSP,        "1-bit corruption in SPAD read response", "CCL_MEM_RSP_ERR"});
    endfunction
endclass
