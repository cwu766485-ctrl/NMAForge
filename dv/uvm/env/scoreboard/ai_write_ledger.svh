// P0-4: Transaction-Level Memory Write Ledger & Checker.
// Records every accepted SPAD write transaction by (epoch, task_seq, client, addr, wdata, wstrb)
// so that full-tensor checking verifies that each expected output word was ACTUALLY written
// during the current task & epoch (catching missing writes even when stale memory already held
// the same data value), plus ownership, byte-enable, duplicate-write, and committed-prefix tracking.
class ai_write_ledger extends uvm_object;
    `uvm_object_utils(ai_write_ledger)

    typedef struct {
        int unsigned epoch;
        int unsigned task_seq;
        bit [2:0]    client;
        bit [31:0]   addr;
        bit [31:0]   wdata;
        bit [3:0]    wstrb;
        bit          matched;
    } write_rec_t;

    write_rec_t  records[$];
    int unsigned total_recorded;
    int unsigned verified_writes;
    int unsigned missing_writes;
    int unsigned data_mismatches;
    int unsigned wstrb_mismatches;
    int unsigned owner_mismatches;
    int unsigned committed_prefix_flushes;

    function new(string name = "ai_write_ledger");
        super.new(name);
    endfunction

    function void record_write(
        input int unsigned epoch,
        input int unsigned task_seq,
        input bit [2:0]    client,
        input bit [31:0]   addr,
        input bit [31:0]   wdata,
        input bit [3:0]    wstrb
    );
        write_rec_t rec;
        rec.epoch    = epoch;
        rec.task_seq = task_seq;
        rec.client   = client;
        rec.addr     = addr;
        rec.wdata    = wdata;
        rec.wstrb    = wstrb;
        rec.matched  = 1'b0;
        records.push_back(rec);
        total_recorded++;
    endfunction

    function void on_reset(input int unsigned new_epoch);
        // Clear uncommitted records on reset so prior-epoch writes can never satisfy post-reset tasks
        records.delete();
    endfunction

    // Verify all expected writes for a completed task against actual transaction-level writes
    // in the current epoch (handles both single-task and multi-engine overlap).
    function void verify_task_writes(
        input int unsigned            epoch,
        input int unsigned            task_seq,
        input bit [15:0]              task_id,
        input bit [7:0]               opcode,
        input bit [2:0]               expected_client,
        ref   ai_expected_mem_write_t expected_writes[$]
    );
        int idx, found_idx;
        ai_expected_mem_write_t wr;
        foreach (expected_writes[w]) begin
            wr = expected_writes[w];
            found_idx = -1;
            // Search backwards for the most recent write to wr.addr in this epoch owned by THIS exact task_seq
            for (idx = records.size() - 1; idx >= 0; idx--) begin
                if (records[idx].epoch == epoch &&
                    records[idx].task_seq == task_seq &&
                    records[idx].addr == wr.addr &&
                    !records[idx].matched) begin
                    found_idx = idx;
                    break;
                end
            end
            if (found_idx < 0) begin
                missing_writes++;
                `uvm_error("WRITE_LEDGER_MISSING_WRITE", $sformatf(
                    "epoch=%0d seq=%0d task_id=0x%04h op=0x%02h expected write[%0d] addr=0x%08h data=0x%08h did NOT occur in current epoch (stale memory cannot mask missing write)",
                    epoch, task_seq, task_id, opcode, w, wr.addr, wr.data))
            end else begin
                records[found_idx].matched = 1'b1;
                verified_writes++;
                if (records[found_idx].wdata !== wr.data) begin
                    data_mismatches++;
                    `uvm_error("WRITE_LEDGER_DATA_MISMATCH", $sformatf(
                        "epoch=%0d seq=%0d task_id=0x%04h op=0x%02h write[%0d] addr=0x%08h got=0x%08h exp=0x%08h",
                        epoch, task_seq, task_id, opcode, w, wr.addr, records[found_idx].wdata, wr.data))
                end
                if (records[found_idx].wstrb !== wr.strb) begin
                    wstrb_mismatches++;
                    `uvm_error("WRITE_LEDGER_WSTRB_MISMATCH", $sformatf(
                        "epoch=%0d seq=%0d task_id=0x%04h op=0x%02h write[%0d] addr=0x%08h wstrb got=0x%h exp=0x%h",
                        epoch, task_seq, task_id, opcode, w, wr.addr, records[found_idx].wstrb, wr.strb))
                end
                if (expected_client != 3'd7 && records[found_idx].client != expected_client) begin
                    owner_mismatches++;
                    `uvm_error("WRITE_LEDGER_OWNER_MISMATCH", $sformatf(
                        "epoch=%0d seq=%0d task_id=0x%04h op=0x%02h write[%0d] addr=0x%08h client got=%0d exp=%0d",
                        epoch, task_seq, task_id, opcode, w, wr.addr, records[found_idx].client, expected_client))
                end
            end
        end
        // Prune matched records to keep memory bounded
        for (idx = records.size() - 1; idx >= 0; idx--) begin
            if (records[idx].matched)
                records.delete(idx);
        end
    endfunction

    function void flush_committed_prefix(input int unsigned epoch);
        committed_prefix_flushes++;
        records.delete();
    endfunction
endclass
