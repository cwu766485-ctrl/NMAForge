"""Read one RC2 trial. Never launch Vivado, retry a build, or promote artifacts."""
import argparse
import json
import math
from pathlib import Path
import time


def review(stage):
    exit_file = stage/'board.exit'
    if not exit_file.is_file():
        return {'state': 'AWAITING_EXIT'}
    code = int(exit_file.read_text(encoding='utf-8-sig').strip())
    result = {'state': 'FAIL' if code else 'INCOMPLETE', 'exit': code}
    board = stage/'board'
    reports = board/'reports'
    summary = reports/'board_summary.txt'
    if not summary.is_file():
        return result
    params = dict(line.split('=',1) for line in summary.read_text().splitlines() if '=' in line)
    result['summary'] = params
    expected = dict(PROFILE='zu15eg_bringup_128k', PART='xczu15eg-ffvb1156-2-i',
                    PL_FREQ_MHZ='100', ENABLE_CNM='0', ENABLE_MATRIX_B_CACHE='0',
                    ENABLE_ILA='1', SPAD_BYTES='131072', DMA_MAX_BURST_BEATS='32',
                    DMA_METADATA_MAX_BURST='32', DRC_ERRORS='0')
    result['mismatches'] = [k for k,v in expected.items() if params.get(k)!=v]
    artifacts = [board/p for p in ('cimforge_board.bit','cimforge_board.xsa','cimforge_board.ltx','psu_init.tcl')]
    artifacts += [reports/p for p in ('timing_routed.rpt','route_status.rpt','clocks_routed.rpt',
                                     'drc_routed.rpt','methodology_routed.rpt','power_routed.rpt',
                                     'utilization_routed.rpt')]
    result['missing'] = [p.name for p in artifacts if not p.is_file() or not p.stat().st_size]
    slacks = [float(params.get(k,'nan')) for k in ('SETUP_SLACK_NS','HOLD_SLACK_NS')]
    if code or result['mismatches'] or any(math.isfinite(v) and v < 0 for v in slacks):
        result['state'] = 'FAIL'
    elif not result['missing'] and all(math.isfinite(v) for v in slacks):
        # Manual checks still include route completeness, unconstrained paths,
        # TNS, THS, clock relationships and review of all critical warnings.
        result['state'] = 'ROUTED_REVIEW_REQUIRED'
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('stage', type=Path)
    parser.add_argument('--watch', action='store_true', help='wait up to 12 hours in five-minute intervals')
    args = parser.parse_args()
    stage = args.stage.resolve(strict=True)
    if (stage/'source_revision.txt').read_text().strip() != '51a28a9ad1a175d5923bc6cc15affbcaaed1bb88':
        parser.error('Wrong timing revision')
    deadline = time.monotonic() + 12*3600
    while True:
        result = review(stage)
        if not args.watch or result['state'] != 'AWAITING_EXIT':
            break
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            result['state'] = 'WATCH_LIMIT_REVIEW'
            break
        time.sleep(min(300, remaining))
    print(json.dumps(result, indent=2), flush=True)
    return 0 if result['state'] == 'ROUTED_REVIEW_REQUIRED' else 1


if __name__ == '__main__':
    raise SystemExit(main())
