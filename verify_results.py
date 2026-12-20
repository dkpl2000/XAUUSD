#!/usr/bin/env python3
"""Independently replay exported baseline trades using vectorized M1 quotes.

Does not call the backtest execution engine. Checks the FIRST exit, accounting,
non-overlap, signal timing, split boundaries and aggregate results for every trade.
Run after research.py. Output: results/verification.json.
"""
import json

import numpy as np
import pandas as pd

from research import Config, Market, ROOT, SPLITS


def verify():
    market = Market(ROOT/"XAUUSD_M1.csv.gz")
    finalists = json.loads((ROOT/"results/finalists.json").read_text())
    checked = []
    for candidate in finalists:
        cfg = Config(**candidate["config"])
        sig, atr = market.signals(cfg)
        for split, (start, end) in SPLITS.items():
            path = ROOT/f"results/trades_{cfg.family}_{split}.csv"
            ledger = pd.read_csv(path, parse_dates=["entry_time", "exit_time"])
            prev_exit = -1
            for row in ledger.itertuples():
                a, b, side = int(row.entry_i), int(row.exit_i), int(row.side)
                assert a > prev_exit and b >= a, (cfg.key, a, b, prev_exit)
                prev_exit = b
                assert pd.Timestamp(start) <= row.entry_time <= row.exit_time < pd.Timestamp(end)
                assert row.entry_time == market.idx[a] and row.exit_time == market.idx[b]
                assert side == sig[a], (cfg.key, "signal mismatch")
                assert np.isclose(row.risk, atr[a]*cfg.stop)
                entry = market.ohlc[a, 0]+(market.spread[a]*.001 if side == 1 else 0)+side*.03
                assert np.isclose(row.entry, entry, rtol=0, atol=1e-8)
                assert market.spread[a]*.001+.13 <= .3*row.risk
                assert 1 <= market.hour[a] < 20
                sl, tp = entry-side*row.risk, entry+side*cfg.rr*row.risk
                quotes = market.ohlc[a:b+1].copy()
                if side == -1:
                    quotes += market.spread[a:b+1, None]*.001
                op, high, low, close = quotes.T
                stop_open = op <= sl if side == 1 else op >= sl
                target_open = op >= tp if side == 1 else op <= tp
                stop = low <= sl if side == 1 else high >= sl
                target = high >= tp if side == 1 else low <= tp
                time = ((market.ts[a:b+1]-market.ts[a] >= 120*60) |
                        (market.hour[a:b+1] >= 21) | (market.hour[a:b+1] < 1))
                session = (market.hour[a:b+1] == 20) & (market.minute[a:b+1] == 59)
                terminal = np.zeros(b-a+1, bool)
                split_last = market.idx.searchsorted(pd.Timestamp(end))-1
                terminal[-1] = b == split_last
                events = np.flatnonzero(stop_open | target_open | stop | target | time | session | terminal)
                assert len(events) and events[0] == b-a, (cfg.key, "earlier/later exit", a, b, events)
                k = int(events[0])
                ambiguous = 0
                if stop_open[k]:
                    expected, reason = op[k]-side*.03, "stop"
                elif target_open[k]:
                    expected, reason = tp-side*.03, "target"
                elif time[k]:
                    expected, reason = op[k]-side*.03, "time"
                elif stop[k]:
                    expected, reason, ambiguous = sl-side*.03, "stop", int(target[k])
                elif target[k]:
                    expected, reason = tp-side*.03, "target"
                else:
                    expected, reason = close[k]-side*.03, "session_or_split_end"
                assert reason == row.reason and ambiguous == row.ambiguous
                assert np.isclose(row.exit, expected, rtol=0, atol=1e-8)
                pnl = side*(expected-entry)-.07
                assert np.isclose(row.pnl_price, pnl, rtol=0, atol=1e-8)
                assert np.isclose(row.r, pnl/row.risk, rtol=0, atol=1e-8)
            assert len(ledger) == candidate[split]["n"]
            assert np.isclose(ledger.r.sum(), candidate[split]["net_r"], rtol=0, atol=1e-8)
            checked.append({"family": cfg.family, "split": split, "trades_verified": len(ledger)})
    result = {"status": "passed", "independent_execution_replay": True,
              "checks": checked, "total_trades": sum(x["trades_verified"] for x in checked),
              "limitations": "Verifies implementation consistency, not broker/tick realism or TMA core parity."}
    (ROOT/"results/verification.json").write_text(json.dumps(result, indent=2), encoding="utf-8")
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    verify()
