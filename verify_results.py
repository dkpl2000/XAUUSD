#!/usr/bin/env python3
"""Independently replay exported baseline trades using vectorized M1 quotes.

Does not call the backtest execution engine. Checks the FIRST exit, accounting,
non-overlap, signal timing, split boundaries and aggregate results for every trade.
Run after research.py. Outputs verification.json and tma_core_verification.json.
TMA checks compile the supplied MQL5 core after array-syntax-only adaptation to C++.
A C++17 compiler (g++) is required; MetaTrader runtime parity is not claimed.
"""
import hashlib
import json
import os
import subprocess
import tempfile
from pathlib import Path

import numpy as np
import pandas as pd

from research import Config, Market, ROOT, SPLITS, bars_from_minutes, tma


class CompiledTmaCore:
    """Execute the actual core math, changing only MQL5 dynamic-array syntax.

    All compiler sources, temporary files and executables remain in the workspace.
    Binary I/O avoids text precision loss when comparing with NumPy convolution.
    """
    def __enter__(self):
        self.temp = tempfile.TemporaryDirectory(prefix=".tma_core_", dir=ROOT)
        work = Path(self.temp.name)
        source = (ROOT/"TMA_Core.mqh").read_text(encoding="utf-8-sig")
        replacements = {
            "double m_w[];": "std::vector<double> m_w;",
            "double m_sw[];": "std::vector<double> m_sw;",
            "const double &price[]": "const std::vector<double> &price",
            "double &sm[]": "std::vector<double> &sm",
            "double &p1[]": "std::vector<double> &p1",
            "double &tma[]": "std::vector<double> &tma",
        }
        try:
            for old, new in replacements.items():
                if source.count(old) != 1:
                    raise ValueError(f"Core syntax changed: expected exactly one {old!r}")
                source = source.replace(old, new)
            prelude = '''#include <vector>
#include <cmath>
#include <limits>
#include <iostream>
#include <cstdint>
#include <string>
const double EMPTY_VALUE = std::numeric_limits<double>::max();
double MathPow(double a, double b) { return std::pow(a, b); }
void ArrayResize(std::vector<double>& a, int n) { a.resize(n); }
'''
            main = '''
int main(int argc, char** argv) {
    if (argc != 5) return 2;
    CTmaCalc calc;
    if (!calc.Init(std::stoi(argv[1]), std::stod(argv[2]),
                   std::stoi(argv[3]), std::stod(argv[4]))) return 3;
    uint64_t n;
    std::cin.read(reinterpret_cast<char*>(&n), sizeof(n));
    if (!std::cin || n > 2000000) return 4;
    std::vector<double> p(n), sm(n), p1(n), out(n);
    std::cin.read(reinterpret_cast<char*>(p.data()), n*sizeof(double));
    if (!std::cin) return 5;
    for (size_t i=0; i<n; ++i) calc.Update(static_cast<int>(i), p, sm, p1, out);
    int64_t first = calc.FirstValid();
    std::cout.write(reinterpret_cast<const char*>(&first), sizeof(first));
    std::cout.write(reinterpret_cast<const char*>(out.data()), n*sizeof(double));
}
'''
            cpp = work/"core_check.cpp"
            cpp.write_text(prelude+source+main, encoding="utf-8")
            self.binary = work/"core_check"
            env = dict(os.environ, TMPDIR=str(work))
            subprocess.run(["g++", "-std=c++17", "-O2", "-fno-fast-math", str(cpp),
                            "-o", str(self.binary)], check=True, capture_output=True, env=env)
        except BaseException:
            self.temp.cleanup()
            raise
        return self

    def __exit__(self, *exc):
        self.temp.cleanup()

    def calculate(self, values, period=14, exponent=1., smooth=1, smooth_exponent=5.):
        values = np.asarray(values, dtype=np.float64)
        payload = np.array([len(values)], dtype=np.uint64).tobytes()+values.tobytes()
        run = subprocess.run([str(self.binary), str(period), str(exponent),
                              str(smooth), str(smooth_exponent)], input=payload,
                             capture_output=True, check=True)
        if len(run.stdout) != 8+8*len(values):
            raise ValueError("Unexpected core output length")
        first = int(np.frombuffer(run.stdout[:8], dtype=np.int64)[0])
        result = np.frombuffer(run.stdout[8:], dtype=np.float64).copy()
        result[result == np.finfo(np.float64).max] = np.nan
        return first, result


def check_tma_core(market):
    cases, baseline_signals, reruns = [], {}, []
    candidates = json.loads((ROOT/"results/locked_candidates.json").read_text())["selected"]
    for entry in candidates:
        cfg = Config(**entry["config"])
        baseline_signals[cfg.key] = market.signals(cfg)
    with CompiledTmaCore() as core:
        # Default and two previously published neighbors on every M1/M3/M5/M15/H1 bar.
        for tf in (1, 3, 5, 15, 60):
            values = bars_from_minutes(market.raw, tf).close.to_numpy()
            for period in (10, 14, 20):
                first, actual = core.calculate(values, period=period)
                expected = tma(values, period=period)
                np.testing.assert_allclose(actual, expected, rtol=0, atol=1e-9, equal_nan=True)
                assert first == 2*(period-1)
                slope_a, slope_b = np.diff(actual), np.diff(expected)
                differing = ((np.sign(slope_a) != np.sign(slope_b)) &
                             np.isfinite(slope_a) & np.isfinite(slope_b))
                cases.append({"tf": tf, "period": period, "bars": len(values),
                              "first_valid": first,
                              "max_abs_error": float(np.nanmax(abs(actual-expected))),
                              "slope_sign_differences": int(differing.sum()),
                              "max_slope_at_sign_difference": float(max(
                                  np.max(abs(slope_a[differing]), initial=0.),
                                  np.max(abs(slope_b[differing]), initial=0.)))})
                if differing.any():
                    assert np.max(abs(slope_a[differing])) < 1e-9
                    assert np.max(abs(slope_b[differing])) < 1e-9
                # Inject actual core results, then regenerate the LOCKED strategies only.
                market.feat(tf, period)["tma"] = actual
        for entry in candidates:
            cfg = Config(**entry["config"])
            current = market.signals(cfg)
            old = baseline_signals[cfg.key]
            np.testing.assert_array_equal(current[0], old[0])
            np.testing.assert_allclose(current[1], old[1], rtol=0, atol=0)
            for split in SPLITS:
                actual = market.run(cfg, split, signals=current)
                ledger = pd.read_csv(ROOT/f"results/trades_{cfg.family}_{split}.csv")
                # Source-derived TMA must preserve every executed trade, not just PF.
                numeric = ["entry_i", "exit_i", "side", "entry", "exit", "risk", "pnl_price", "r"]
                np.testing.assert_allclose(actual[:, :8], ledger[numeric].to_numpy(),
                                           rtol=0, atol=1e-9)
                reruns.append({"family": cfg.family, "split": split,
                               "trades": len(actual), "all_trades_unchanged": True})
        # Non-default weighting and smoothing exercise all branches of the core.
        rng = np.random.default_rng(20261220)
        values = 3000+np.cumsum(rng.normal(size=2000))
        for p, lam, sp, slam in ((2, 1., 1, 5.), (14, .5, 3, 2.),
                                (20, 2., 5, 5.), (14, 1., 1, 5.)):
            first, actual = core.calculate(values, p, lam, sp, slam)
            expected = tma(values, p, lam, sp, slam)
            np.testing.assert_allclose(actual, expected, rtol=0, atol=1e-9, equal_nan=True)
            _, prefix = core.calculate(values[:1000], p, lam, sp, slam)
            np.testing.assert_array_equal(actual[:1000], prefix)
            cases.append({"dataset": "synthetic", "period": p, "exponent": lam,
                          "smooth": sp, "smooth_exponent": slam, "bars": len(values),
                          "first_valid": first, "prefix_invariant": True,
                          "max_abs_error": float(np.nanmax(abs(actual-expected)))})
    result = {"status": "passed", "method": "Actual MQL5 core with array-syntax-only C++17 adaptation",
              "not_mt5_runtime_export": True,
              "source_sha256": hashlib.sha256((ROOT/"TMA_Core.mqh").read_bytes()).hexdigest(),
              "data_sha256": market.audit["data_sha256"],
              "locked_manifest_sha256": hashlib.sha256((ROOT/"results/locked_candidates.json").read_bytes()).hexdigest(),
              "absolute_tolerance": 1e-9, "cases": cases, "locked_reruns": reruns,
              "numeric_comparisons": sum(x["bars"] for x in cases),
              "unchanged_trades": sum(x["trades"] for x in reruns),
              "max_abs_error": max(x["max_abs_error"] for x in cases)}
    (ROOT/"results/tma_core_verification.json").write_text(json.dumps(result, indent=2), encoding="utf-8")
    return result


def verify():
    market = Market(ROOT/"XAUUSD_M1.csv.gz")
    core_check = check_tma_core(market)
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
              "tma_core_math_verified": core_check["status"] == "passed",
              "tma_core_comparisons": core_check["numeric_comparisons"],
              "tma_core_max_abs_error": core_check["max_abs_error"],
              "limitations": "Core math and ledger consistency verified, not MT5 runtime buffers or broker/tick realism."}
    (ROOT/"results/verification.json").write_text(json.dumps(result, indent=2), encoding="utf-8")
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    verify()
