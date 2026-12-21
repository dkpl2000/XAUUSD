#!/usr/bin/env python3
"""Causal XAUUSD research. Run: python research.py [--output results].

Signals are computed on completed bars; execution is always on M1 bid/ask.
TMA matches the supplied TMA_Core.mqh formula; verify_results.py checks its math.
SMC implementation below follows the repo's CC BY-NC-SA 4.0 swing logic.
"""
from __future__ import annotations

import argparse
import hashlib
import itertools
import json
import platform
from dataclasses import asdict, dataclass, replace
from pathlib import Path

import numpy as np
import pandas as pd
from numba import njit

ROOT = Path(__file__).resolve().parent
SPLITS = {"train": ("2023-11-30", "2025-01-01"),
          "validation": ("2025-01-01", "2026-01-01"),
          "test": ("2026-01-01", "2027-01-01")}
FAMILIES = ("tma", "dual", "channel", "tma_smc")
TRADE_COLS = ["entry_i", "exit_i", "side", "entry", "exit", "risk",
              "pnl_price", "r", "reason", "ambiguous"]


def inside_workspace(value: str | Path) -> Path:
    path = Path(value).resolve()
    if not path.is_relative_to(ROOT):
        raise ValueError(f"Path outside workspace: {path}")
    return path


def lwma(values: np.ndarray, period: int, exponent: float = 1.) -> np.ndarray:
    """Chronological trailing convolution; newest sample has highest weight."""
    if period < 1 or exponent <= 0:
        raise ValueError("Invalid LWMA parameters")
    out = np.full(len(values), np.nan)
    if len(values) >= period:
        weights = np.arange(period, 0, -1, dtype=float) ** exponent
        out[period - 1:] = np.convolve(values, weights / weights.sum(), "valid")
    return out


def tma(values, period=14, exponent=1., smooth=1, smooth_exponent=5.):
    return lwma(lwma(lwma(np.asarray(values), smooth, smooth_exponent),
                     period, exponent), period, exponent)


def ema(values, period):
    # MT5 EMA's start-up may differ; first 300 signal/HTF bars are excluded.
    return pd.Series(np.asarray(values)).ewm(span=period, adjust=False).mean().to_numpy()


@njit(cache=True)
def smc_swing(high, low, close, length=50):
    """Confirmed swing bias: pivot at i-length becomes knowable only at i.

    Port of UpdatePivots + CheckBreak(swing), not a symmetric pivot shortcut.
    No internal confluence filter (the source has a suspicious wick formula).
    """
    bias_out = np.zeros(len(close), np.int8)
    leg, bias = 0, 0
    ph, pl = 0., 0.
    has_h, has_l, crossed_h, crossed_l = False, False, False, False
    for i in range(len(close)):
        if i >= length:
            hh, ll = high[i], low[i]
            for k in range(1, length):
                hh, ll = max(hh, high[i-k]), min(ll, low[i-k])
            prev = leg
            if high[i-length] > hh:
                leg = 0
            elif low[i-length] < ll:
                leg = 1
            if leg - prev == 1:
                pl, has_l, crossed_l = low[i-length], True, False
            elif leg - prev == -1:
                ph, has_h, crossed_h = high[i-length], True, False
        if i > 0:
            if has_h and not crossed_h and close[i] > ph and close[i-1] <= ph:
                crossed_h, bias = True, 1
            if has_l and not crossed_l and close[i] < pl and close[i-1] >= pl:
                crossed_l, bias = True, -1
        bias_out[i] = bias
    return bias_out


def bars_from_minutes(raw, minutes):
    grouped = raw.resample(f"{minutes}min", label="left", closed="left", origin="start_day")
    bars = grouped.agg({"open": "first", "high": "max", "low": "min",
                        "close": "last", "spread": "last"})
    # Do not synthesize bars over missing minutes, maintenance or weekends.
    count = grouped.close.count()
    return bars.loc[count.eq(minutes)].dropna().copy()


def features(raw, minutes, period=14, fast=50, slow=58):
    b = bars_from_minutes(raw, minutes)
    c = b.close.to_numpy()
    b["fast"], b["slow"] = ema(c, fast), ema(c, slow)
    b["tma"] = tma(c, period)
    for label in ("high", "low", "close"):
        b[f"ch_{label}"] = ema(b[label], 9)
    tr = np.maximum(b.high - b.low,
                    np.maximum(abs(b.high - b.close.shift()), abs(b.low - b.close.shift())))
    # Wilder/RMA ATR; warm-up truncation makes initial-seed differences immaterial.
    b["atr"] = tr.ewm(alpha=1/14, adjust=False).mean()
    b["smc"] = smc_swing(b.high.to_numpy(), b.low.to_numpy(), c)
    b["ready"] = np.arange(len(b)) >= 300
    b.index = b.index + pd.Timedelta(minutes=minutes)  # availability, NOT bar start
    return b


@dataclass(frozen=True)
class Config:
    family: str
    tf: int
    htf: int
    session: str
    stop: float
    rr: float
    tma_period: int = 14
    fast: int = 50
    slow: int = 58

    @property
    def key(self):
        return (f"{self.family}_M{self.tf}_H{self.htf}_{self.session}_"
                f"sl{self.stop:g}_rr{self.rr:g}_t{self.tma_period}_e{self.fast}-{self.slow}")


class Market:
    def __init__(self, path):
        raw = pd.read_csv(path, parse_dates=["time_server", "time_utc"])
        self.audit = {
            "rows": len(raw), "start": str(raw.time_server.iloc[0]),
            "end": str(raw.time_server.iloc[-1]),
            "missing": raw.isna().sum().to_dict(),
            "duplicate_timestamps": int(raw.time_server.duplicated().sum()),
            "sorted": bool(raw.time_server.is_monotonic_increasing),
            "server_equals_utc": bool(raw.time_server.equals(raw.time_utc)),
            "spread_quantiles_points": raw.spread.quantile([0, .01, .5, .9, .99, 1]).to_dict(),
            "gaps_over_one_minute": int((raw.time_server.diff() > pd.Timedelta(minutes=1)).sum()),
            "invalid_ohlc": int(((raw.high < raw[["open", "close", "low"]].max(axis=1)) |
                                  (raw.low > raw[["open", "close", "high"]].min(axis=1))).sum()),
            "data_sha256": hashlib.sha256(Path(path).read_bytes()).hexdigest(),
        }
        if (not self.audit["sorted"] or self.audit["duplicate_timestamps"] or
                self.audit["invalid_ohlc"] or any(self.audit["missing"].values())):
            raise ValueError("Data quality check failed")
        self.raw = raw.set_index("time_server")
        self.idx = self.raw.index
        self.ohlc = self.raw[["open", "high", "low", "close"]].to_numpy(float)
        self.spread = self.raw.spread.to_numpy(float)
        self.ts = self.idx.as_unit("s").asi8
        self.hour = self.idx.hour.to_numpy(np.int64)
        self.minute = self.idx.minute.to_numpy(np.int64)
        self.cache = {}

    def feat(self, tf, period=14, fast=50, slow=58):
        key = (tf, period, fast, slow)
        if key not in self.cache:
            self.cache[key] = features(self.raw, *key)
        return self.cache[key]

    def signals(self, cfg):
        b = self.feat(cfg.tf, cfg.tma_period, cfg.fast, cfg.slow)
        prev = b.shift()
        atr = b.atr
        upper = b[["fast", "slow"]].max(axis=1)
        lower = b[["fast", "slow"]].min(axis=1)
        up = (b.fast > b.slow) & (b.fast > prev.fast)
        down = (b.fast < b.slow) & (b.fast < prev.fast)
        if cfg.family in ("tma", "tma_smc"):
            long = (up & (b.tma > prev.tma) & (prev.close > prev.tma) &
                    (b.low <= b.tma + .2*atr) & (b.high >= b.tma - .2*atr) &
                    (b.close > b.tma) & (b.close - b.tma <= .8*atr))
            short = (down & (b.tma < prev.tma) & (prev.close < prev.tma) &
                     (b.high >= b.tma - .2*atr) & (b.low <= b.tma + .2*atr) &
                     (b.close < b.tma) & (b.tma - b.close <= .8*atr))
            if cfg.family == "tma_smc":
                long, short = long & b.smc.eq(1), short & b.smc.eq(-1)
        elif cfg.family == "dual":
            long = (up & (prev.close > prev[["fast", "slow"]].max(axis=1)) &
                    (b.low <= upper + .2*atr) & (b.high >= lower - .2*atr) &
                    (b.close > upper) & (b.close - upper <= .8*atr))
            short = (down & (prev.close < prev[["fast", "slow"]].min(axis=1)) &
                     (b.high >= lower - .2*atr) & (b.low <= upper + .2*atr) &
                     (b.close < lower) & (lower - b.close <= .8*atr))
        elif cfg.family == "channel":
            long = (up & (prev.close > prev.ch_high) & (b.low <= b.ch_high) &
                    (b.high >= b.ch_low) & (b.close > b.ch_high) &
                    (b.close-b.ch_high <= .8*atr))
            short = (down & (prev.close < prev.ch_low) & (b.high >= b.ch_low) &
                     (b.low <= b.ch_high) & (b.close < b.ch_low) &
                     (b.ch_low-b.close <= .8*atr))
        else:
            raise ValueError(cfg.family)
        long, short = long & (b.close > b.open), short & (b.close < b.open)
        ready = b.ready & np.isfinite(atr) & (atr > 0)
        if cfg.htf:
            h = self.feat(cfg.htf)
            mapped = h[["fast", "slow", "ready"]].reindex(b.index, method="ffill")
            # Reject stale HTF bars across a missing scheduled interval.
            available = pd.Series(h.index, index=h.index).reindex(b.index, method="ffill")
            fresh = (pd.Series(b.index, index=b.index)-available) < pd.Timedelta(minutes=cfg.htf)
            ready &= mapped.ready.fillna(False).astype(bool) & fresh
            long &= mapped.fast > mapped.slow
            short &= mapped.fast < mapped.slow
        hours = b.index.hour
        if cfg.session == "all":
            session = np.ones(len(b), dtype=bool)
        elif cfg.session == "day":
            session = (hours >= 7) & (hours < 20)
        elif cfg.session == "wide":
            session = (hours >= 1) & (hours < 20)
        else:
            raise ValueError(f"Unknown session: {cfg.session}")
        direction = np.select([long & ready & session, short & ready & session], [1, -1], 0).astype(np.int8)
        # Exact next-open match: never backfill a signal over a market gap.
        positions = self.idx.get_indexer(b.index)
        valid = positions >= 0
        signal = np.zeros(len(self.idx), np.int8)
        risk = np.zeros(len(self.idx), float)
        signal[positions[valid]] = direction[valid]
        risk[positions[valid]] = atr.to_numpy()[valid]
        return signal, risk

    def run(self, cfg, split, point=.001, spread_mult=1., commission=.07,
            slip=.03, signals=None, max_hold=120, side_only=0, delay=0):
        sig, atr = self.signals(cfg) if signals is None else signals
        if side_only:
            sig = np.where(sig == side_only, sig, 0).astype(np.int8)
        if delay:
            # Wall-clock exact one-minute execution delay, not row shift over gaps.
            old = self.idx.get_indexer(self.idx-pd.Timedelta(minutes=delay))
            ok = old >= 0
            ss, aa = np.zeros_like(sig), np.zeros_like(atr)
            ss[ok], aa[ok] = sig[old[ok]], atr[old[ok]]
            sig, atr = ss, aa
        start, end = SPLITS[split] if isinstance(split, str) else split
        lo, hi = self.idx.searchsorted(pd.Timestamp(start)), self.idx.searchsorted(pd.Timestamp(end))
        return execute(self.ohlc, self.spread*point*spread_mult, self.ts,
                       self.hour, self.minute, sig, atr, int(lo), int(hi),
                       cfg.stop, cfg.rr, commission, slip, max_hold)


@njit(cache=True)
def execute(ohlc, spread, ts, hour, minute, signal, atr, lo, hi,
            stop_mult, rr, commission, slip, max_hold):
    """One position, no pyramiding, actual fill-based stops, bid/ask exits.

    M1 spread held constant within each minute. Stop-first if both levels hit.
    Gap stops filled at worse open; favorable target gaps capped at target.
    r is net P&L / initial price-risk, including commission and slippage.
    """
    out = np.empty((np.count_nonzero(signal[lo:hi]), 10), np.float64)
    n, i = 0, lo
    while i < hi:
        side = signal[i]
        if side == 0 or atr[i] <= 0 or hour[i] < 1 or hour[i] >= 20:
            i += 1
            continue
        risk = atr[i]*stop_mult
        # Avoid trades with initial spread already near/beyond the stop.
        if spread[i] + 2*slip + commission > .3*risk:
            i += 1
            continue
        entry = ohlc[i, 0] + (spread[i] if side == 1 else 0.) + side*slip
        sl, tp = entry-side*risk, entry+side*rr*risk
        j, exit_price, reason, ambiguous = i, 0., 0, 0
        while j < hi:
            add = spread[j] if side == -1 else 0.
            op, high, low, close = (ohlc[j, 0]+add, ohlc[j, 1]+add,
                                   ohlc[j, 2]+add, ohlc[j, 3]+add)
            if (side == 1 and op <= sl) or (side == -1 and op >= sl):
                exit_price, reason = op-side*slip, 1
                break
            if (side == 1 and op >= tp) or (side == -1 and op <= tp):
                exit_price, reason = tp-side*slip, 2
                break
            if ts[j]-ts[i] >= max_hold*60 or hour[j] >= 21 or hour[j] < 1:
                exit_price, reason = op-side*slip, 3
                break
            hit_sl = low <= sl if side == 1 else high >= sl
            hit_tp = high >= tp if side == 1 else low <= tp
            if hit_sl:
                exit_price, reason, ambiguous = sl-side*slip, 1, int(hit_tp)
                break
            if hit_tp:
                exit_price, reason = tp-side*slip, 2
                break
            if j == hi-1 or (hour[j] == 20 and minute[j] == 59):
                exit_price, reason = close-side*slip, 4
                break
            j += 1
        pnl = side*(exit_price-entry)-commission
        out[n, 0], out[n, 1], out[n, 2] = i, j, side
        out[n, 3], out[n, 4], out[n, 5] = entry, exit_price, risk
        out[n, 6], out[n, 7] = pnl, pnl/risk
        out[n, 8], out[n, 9] = reason, ambiguous
        n += 1
        i = j+1  # no same-M1 exit/re-entry
    return out[:n]


def metrics(trades):
    if not len(trades):
        return {"n": 0, "net_r": 0., "mean_r": 0., "pf": 0., "win_rate": 0.,
                "max_dd_r": 0., "net_price": 0., "ambiguous": 0}
    r = trades[:, 7]
    eq = np.r_[0., np.cumsum(r)]
    losses = -r[r < 0].sum()
    return {"n": len(r), "net_r": float(r.sum()), "mean_r": float(r.mean()),
            "pf": float(r[r > 0].sum()/losses) if losses else 999.,
            "win_rate": float((r > 0).mean()),
            "max_dd_r": float((np.maximum.accumulate(eq)-eq).max()),
            "net_price": float(trades[:, 6].sum()),
            "ambiguous": int(trades[:, 9].sum())}


def export_trades(market, trades, path):
    frame = pd.DataFrame(trades, columns=TRADE_COLS)
    frame["entry_time"] = market.idx[trades[:, 0].astype(int)]
    frame["exit_time"] = market.idx[trades[:, 1].astype(int)]
    frame["reason"] = frame.reason.map({1: "stop", 2: "target", 3: "time", 4: "session_or_split_end"})
    frame.to_csv(path, index=False)
    return frame


def block_bootstrap(market, trades, start, end, repetitions=5000):
    """Five-trading-day moving-block resample of realized daily R, incl. zero days."""
    days = pd.DatetimeIndex(market.idx[(market.idx >= start) & (market.idx < end)].normalize().unique())
    daily = pd.Series(0., index=days)
    if len(trades):
        exits = market.idx[trades[:, 1].astype(int)].normalize()
        daily = pd.Series(trades[:, 7], index=exits).groupby(level=0).sum().reindex(days, fill_value=0.)
    a = daily.to_numpy()
    rng = np.random.default_rng(20261220)
    length = 5
    starts = rng.integers(0, len(a), size=(repetitions, (len(a)+length-1)//length))
    sample = a[(starts[:, :, None]+np.arange(length)) % len(a)].reshape(repetitions, -1)[:, :len(a)]
    totals = sample.sum(axis=1)
    return {"net_r_ci95": np.quantile(totals, [.025, .975]).tolist(),
            "prob_resampled_net_le_zero": float((totals <= 0).mean()),
            "daily_mean_r": float(a.mean()), "trading_days": len(a),
            "block_days": length, "replicates": repetitions}, daily


def grid():
    for family, tf, htf, session, stop, rr in itertools.product(
            FAMILIES, (1, 3, 5, 15), (0, 15, 60), ("wide", "day"), (1.5, 2., 2.5), (1.5, 2.)):
        if htf and htf <= tf:
            continue
        yield Config(family, tf, htf, session, stop, rr)


def research_metadata():
    """User-supplied symbol snapshot supports current, not all historical, settings."""
    core_path = ROOT/"TMA_Core.mqh"
    return {"python": platform.python_version(), "numpy": np.__version__,
            "pandas": pd.__version__, "splits": SPLITS,
            "tma_core_sha256": hashlib.sha256(core_path.read_bytes()).hexdigest() if core_path.exists() else None,
            "symbol_evidence": {
                "source": "https://www.genspark.ai/api/files/s/NVDmF6XI",
                "provided_on": "2026-12-20", "digits": 3, "point_from_digits": .001,
                "contract_size_xau": 100, "chart_mode": "Bid", "spread": "floating",
                "execution": "Market", "filling": "Fill or Kill",
                "min_volume": .01, "max_volume": 200, "volume_step": .01,
                "swap_type": "points", "swap_long_points": -468.3,
                "swap_short_points": 0, "triple_swap_day": "Wednesday",
                "historical_settings_verified": False,
                "commission_confirmed": False, "slippage_confirmed": False,
                "note": "Current symbol screenshot; no proof that all historical CSV bars used identical settings."},
            "assumptions": {"ohlc": "bid", "point": .001,
                            "roundtrip_commission_price": .07, "slippage_per_side_price": .03,
                            "max_hold_minutes": 120, "flat_at": "20:59 close; timestamps as supplied",
                            "risk_cost_cap": .3, "warmup_bars": 300,
                            "TMA_core_missing": not core_path.exists(), "time_zone_verified": False}}


def run_research(output):
    output.mkdir(parents=True, exist_ok=True)
    market = Market(ROOT/"XAUUSD_M1.csv.gz")
    audit = market.audit
    audit.update(research_metadata())
    (output/"audit.json").write_text(json.dumps(audit, indent=2), encoding="utf-8")
    rows, last_key, signals = [], None, None
    configs = list(grid())
    print(f"DATA {audit['rows']} rows; searching {len(configs)} configs on TRAIN + VALIDATION ONLY", flush=True)
    for k, cfg in enumerate(configs):
        sig_key = (cfg.family, cfg.tf, cfg.htf, cfg.session)
        if sig_key != last_key:
            signals, last_key = market.signals(cfg), sig_key
        row = {"key": cfg.key, **asdict(cfg)}
        for split in ("train", "validation"):
            row.update({f"{split}_{key}": val for key, val in metrics(market.run(cfg, split, signals=signals)).items()})
        rows.append(row)
        if (k+1) % 48 == 0:
            print(f"  evaluated {k+1}/{len(configs)}", flush=True)
    search = pd.DataFrame(rows)
    # Predeclared gate + one winner per family; never sort/rank by held-out year.
    search["eligible"] = ((search.train_n >= 200) & (search.validation_n >= 150) &
                           (search.train_pf > 1.03) & (search.validation_pf > 1.03) &
                           (search.train_net_r > 0) & (search.validation_net_r > 0))
    search["selection_score"] = np.minimum(
        search.train_net_r/(search.train_max_dd_r+1.),
        search.validation_net_r/(search.validation_max_dd_r+1.))
    search.to_csv(output/"search_train_validation.csv", index=False)
    selected, locked = [], []
    for family in FAMILIES:
        subset = search[(search.family == family) & search.eligible]
        passed_gate = len(subset) > 0
        if not passed_gate:
            # Explicitly exploratory fallback, not silently labelled a qualifying strategy.
            subset = search[(search.family == family) & (search.train_n >= 200) & (search.validation_n >= 150)]
        if not len(subset):
            continue
        winner = subset.sort_values(["selection_score", "key"], ascending=[False, True]).iloc[0]
        cfg = Config(**{k: (int(winner[k]) if k in ("tf", "htf", "tma_period", "fast", "slow") else winner[k])
                        for k in Config.__dataclass_fields__})
        selected.append((cfg, passed_gate))
        locked.append({"config": asdict(cfg), "key": cfg.key, "passed_gate": passed_gate,
                       "selection_score": float(winner.selection_score)})
    # Persist lock manifest before ANY test-year simulation.
    lock_text = json.dumps({"rule": "one/family; train>=200, val>=150, both PF>1.03; maximize min(netR/(DD+1)); fallback labelled exploratory",
                            "search_count": len(configs), "selected": locked}, indent=2)
    (output/"locked_candidates.json").write_text(lock_text, encoding="utf-8")
    print("LOCKED candidates before test:", lock_text, flush=True)
    finalists, robustness, monthly, annual = [], [], [], []
    daily_curves = {}
    for cfg, passed_gate in selected:
        signals = market.signals(cfg)
        detail = {"key": cfg.key, "config": asdict(cfg), "passed_gate": passed_gate}
        combined = []
        for split in SPLITS:
            trades = market.run(cfg, split, signals=signals)
            detail[split] = metrics(trades)
            frame = export_trades(market, trades, output/f"trades_{cfg.family}_{split}.csv")
            frame["split"] = split
            combined.append(frame)
            if split == "test":
                boot, daily = block_bootstrap(market, trades, *SPLITS[split])
                detail["test_bootstrap"] = boot
                daily_curves[cfg.family] = daily.cumsum()
                detail["test_long"] = metrics(trades[trades[:, 2] == 1])
                detail["test_short"] = metrics(trades[trades[:, 2] == -1])
                r = trades[:, 7]
                detail["test_without_best_5_trades_r"] = float(r.sum()-np.sort(r)[-5:].sum())
        all_trades = pd.concat(combined, ignore_index=True)
        all_trades["month"] = all_trades.exit_time.dt.to_period("M").astype(str)
        for mon, group in all_trades.groupby("month"):
            values = group[TRADE_COLS].copy()
            values["reason"] = 0  # textual reason not needed for aggregated metrics
            monthly.append({"family": cfg.family, "month": mon, "split": group.split.iloc[0],
                            **metrics(values.to_numpy(float))})
        for year, group in all_trades.groupby(all_trades.exit_time.dt.year):
            values = group[TRADE_COLS].copy()
            values["reason"] = 0
            annual.append({"family": cfg.family, "year": int(year), **metrics(values.to_numpy(float))})
        for split in ("validation", "test"):
            for name, kwargs in [("base", {}), ("spread_x2", {"spread_mult": 2.}),
                                  ("spread_x5", {"spread_mult": 5.}),
                                  ("point_0.01", {"point": .01}),
                                  ("slippage_0.10", {"slip": .1}),
                                  ("commission_0.14", {"commission": .14}),
                                  ("delay_1min", {"delay": 1}),
                                  ("hold_60min", {"max_hold": 60}),
                                  ("hold_180min", {"max_hold": 180})]:
                robustness.append({"family": cfg.family, "split": split, "scenario": name,
                                   **metrics(market.run(cfg, split, signals=signals, **kwargs))})
        # Local neighbors are diagnostics, NEVER a second optimization on the test set.
        neighbors = [replace(cfg, stop=s) for s in (cfg.stop-.25, cfg.stop+.25)]
        neighbors += [replace(cfg, rr=r) for r in (cfg.rr-.25, cfg.rr+.25)]
        if cfg.family in ("tma", "tma_smc"):
            neighbors += [replace(cfg, tma_period=p) for p in (10, 20)]
        if cfg.family == "dual":
            neighbors += [replace(cfg, fast=f, slow=s) for f, s in ((45, 53), (55, 63))]
        for neighbor in neighbors:
            ns = market.signals(neighbor)
            for split in ("validation", "test"):
                robustness.append({"family": cfg.family, "split": split,
                                   "scenario": f"neighbor:{neighbor.key}",
                                   **metrics(market.run(neighbor, split, signals=ns))})
        finalists.append(detail)
        print(f"FINAL {cfg.key}: TEST {detail['test']}", flush=True)
    pd.DataFrame(robustness).to_csv(output/"robustness.csv", index=False)
    pd.DataFrame(monthly).to_csv(output/"monthly.csv", index=False)
    pd.DataFrame(annual).to_csv(output/"annual.csv", index=False)
    pd.DataFrame(daily_curves).to_csv(output/"test_daily_cumulative_r.csv", index_label="date")
    (output/"finalists.json").write_text(json.dumps(finalists, indent=2), encoding="utf-8")
    make_report(output, search, finalists, pd.DataFrame(robustness), pd.DataFrame(monthly), audit)
    print(f"Saved results in {output}", flush=True)


def make_report(output, search, finalists, robustness, monthly, audit):
    """Self-contained Vietnamese report; no remote dependencies or image licenses."""
    import base64
    import io
    from html import escape
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    evidence_path = output/"tma_core_verification.json"
    core_evidence = json.loads(evidence_path.read_text()) if evidence_path.exists() else {}
    core_verified = (bool(audit.get("tma_core_sha256")) and
                     core_evidence.get("status") == "passed" and
                     core_evidence.get("source_sha256") == audit.get("tma_core_sha256") and
                     core_evidence.get("data_sha256") == audit.get("data_sha256") and
                     core_evidence.get("locked_manifest_sha256") == hashlib.sha256(
                         (output/"locked_candidates.json").read_bytes()).hexdigest())
    if core_verified:
        core_status = (f"Đã đối chiếu toán học với TMA_Core.mqh gốc (chỉ chuyển cú pháp mảng sang C++17): "
                       f"{core_evidence['numeric_comparisons']:,} giá trị, sai số tối đa "
                       f"{core_evidence['max_abs_error']:.3g}; "
                       f"{core_evidence['unchanged_trades']:,} lệnh từ cấu hình đã khóa không đổi. "
                       "Đây không phải export buffer từ MT5; vẫn cần kiểm chứng runtime khi triển khai.")
        sign_diffs = sum(c.get("slope_sign_differences", 0) for c in core_evidence["cases"])
        if sign_diffs:
            core_status += (f" Có {sign_diffs} sai khác dấu dốc gần bằng 0 ở bộ tham số phụ "
                            "do thứ tự làm tròn; tín hiệu và lệnh của cấu hình đã khóa không đổi.")
    else:
        core_status = "Chưa có chứng cứ đối chiếu core phù hợp checksum dữ liệu/mã hiện tại; chạy python verify_results.py."
    curves = pd.read_csv(output/"test_daily_cumulative_r.csv", index_col=0, parse_dates=True)
    fig, ax = plt.subplots(figsize=(11, 4.5))
    for family in curves:
        ax.plot(curves.index, curves[family], label=family)
    ax.axhline(0, color="grey", lw=.8)
    ax.set(title="Held-out 2026: cumulative realized R (not compounded)", ylabel="Net R")
    ax.legend(ncol=4)
    ax.grid(alpha=.2)
    fig.tight_layout()
    image = io.BytesIO()
    fig.savefig(image, format="png", dpi=140)
    plt.close(fig)
    image_b64 = base64.b64encode(image.getvalue()).decode()
    table = []
    for f in finalists:
        row = {"Nhóm": f["config"]["family"], "Khung": f"M{f['config']['tf']} / HTF {f['config']['htf']}",
               "Phiên": f["config"]["session"], "SL ATR": f["config"]["stop"], "TP R": f["config"]["rr"],
               "Qua sàng lọc": f["passed_gate"]}
        for split, label in (("train", "Train"), ("validation", "Val"), ("test", "Test")):
            m = f[split]
            row.update({f"{label} N": m["n"], f"{label} PF": round(m["pf"], 3),
                        f"{label} R": round(m["net_r"], 2), f"{label} DD R": round(m["max_dd_r"], 2)})
        row["Test R/lệnh"] = round(f["test"]["mean_r"], 4)
        row["Test win %"] = round(100*f["test"]["win_rate"], 1)
        row["Test CI95 net R"] = str(np.round(f["test_bootstrap"]["net_r_ci95"], 1).tolist())
        table.append(row)
    timeframe_summary = search.groupby("tf").agg(
        configs=("key", "size"), train_median_pf=("train_pf", "median"),
        validation_median_pf=("validation_pf", "median"),
        train_best_pf=("train_pf", "max"), validation_best_pf=("validation_pf", "max"))
    timeframe_summary.to_csv(output/"timeframe_summary.csv")
    passed = int(search.eligible.sum())
    if passed == 0:
        conclusion = (f"<b>0/{len(search)} cấu hình vượt cổng sàng lọc đã đặt trước.</b> "
                      "Các ứng viên bên dưới chỉ để theo dõi, không phải chiến lược đã xác nhận. "
                      "Không thể từ thí nghiệm này kết luận mọi chiến lược dùng indicator này đều không có lợi thế.")
    else:
        conclusion = f"{passed}/{len(search)} cấu hình vượt cổng train/validation; vẫn cần kiểm tra bằng chứng ngoài mẫu."
    conclusion += ("<p>M1/M3 có PF trung vị thấp hơn M15 trong miền luật đã thử. "
                   "TMA M15 + bộ lọc H1 là giả thuyết đáng theo dõi; thêm SMC50 chưa cải thiện kết quả test. "
                   "Không chuyển sang SELL-only chỉ vì phân rã BUY/SELL trên test khác nhau; đó sẽ là tối ưu sau khi xem test.</p>")
    cards = []
    for f in finalists:
        family, cfg = f["config"]["family"], f["config"]
        local = robustness[(robustness.family == family) & (robustness.split == "test")]
        neighbors = local[local.scenario.str.startswith("neighbor:")]
        ci = f["test_bootstrap"]["net_r_ci95"]
        qualified = (f["passed_gate"] and f["test"]["pf"] > 1 and ci[0] > 0)
        cards.append(f"<h3>{escape(family)} — {'Có bằng chứng ngoài mẫu có điều kiện' if qualified else 'Chưa xác nhận lợi thế đủ vững'}</h3>"
                     f"<p><code>{escape(f['key'])}</code>. Test long: {f['test_long']['net_r']:.2f}R; "
                     f"short: {f['test_short']['net_r']:.2f}R. Bỏ 5 lệnh tốt nhất: "
                     f"{f['test_without_best_5_trades_r']:.2f}R. Hàng xóm có lãi: "
                     f"{int((neighbors.net_r>0).sum())}/{len(neighbors)}. "
                     f"M1 chạm cả SL/TP (xử SL trước): {f['test']['ambiguous']}.</p>"
                     + local.round(4).to_html(index=False))
    body = f"""<!doctype html><html lang="vi"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>XAUUSD — Kiểm chứng TMA / Dual EMA</title><style>
body{{font:16px/1.65 system-ui,sans-serif;margin:0;background:#101722;color:#dce7f4}}main{{max-width:1400px;margin:auto;padding:32px}}
h1,h2,h3{{color:#fff;line-height:1.3}}h1{{font-size:36px}}h2{{margin-top:40px;color:#73dbbf}}a{{color:#8bc7ff}}
section{{overflow:auto}}table{{border-collapse:collapse;white-space:nowrap;font-size:13px;background:#172332;width:100%}}
th,td{{padding:8px 11px;border-bottom:1px solid #35475b;text-align:right}}th{{background:#233649}}td:first-child,th:first-child{{text-align:left}}
.warn{{border-left:4px solid #f4bc68;background:#30291e;padding:16px 22px}}code{{color:#91d9fb}}img{{width:100%;background:white;border-radius:8px}}
li{{margin-bottom:7px}}.muted{{color:#a4b8cd}}
</style><main><p class="muted">Nghiên cứu định lượng • 20/12/2026 • Tái lập bằng Python / NumPy / Numba</p>
<h1>XAUUSD: pullback quanh TMA và Dual EMA có lợi thế không?</h1>
<div class="warn"><b>Không suy ra lợi nhuận tương lai.</b> {core_status}<br>
Ảnh symbol người dùng cung cấp: Digits=3 → Point=0.001 theo quy ước MT5, contract size=100 XAU, chart theo Bid,
spread floating. Những thông số này hỗ trợ giả định cơ sở trước đây; không chứng minh cấu hình broker không đổi suốt 2023–2026.
Commission 0.07 USD/oz/vòng và slippage 0.03 USD/oz/chiều vẫn là giả định. Chưa xác minh nguồn dữ liệu, timezone hay tick Ask.</div>
<h2>Kết luận ngắn</h2><p>{conclusion}</p>
<section>{timeframe_summary.round(4).to_html()}</section>
<p>Giá trị best ở hai cột có thể thuộc hai cấu hình khác nhau; không phải một chiến lược kết hợp.</p>
<h2>Cập nhật sau khi nhận core và ảnh symbol</h2><ul>
<li>{core_status}</li>
<li>Core dùng ba lượt trailing LWMA (lượt smoothing=1 là bỏ qua), chỉ truy cập i-j; không phải centered TMA.
Với lịch sử giá không bị broker sửa, nến đã đóng không dùng dữ liệu tương lai. Nến đang chạy có thể đổi giá trị/màu.</li>
<li>Spread 112 points = 0.112 USD/oz; chi phí spread tương đương 11.20 USD cho 1 lot=100 oz, hoặc 0.112 USD cho 0.01 lot.
SL cách 1 USD/oz tương đương rủi ro giá 100 USD/lot, trước commission/slippage. Đây không phải giá trị margin.</li>
<li>Stress point_0.01 được giữ lại để tương thích báo cáo trước, nay nên hiểu là stress spread ×10,
không phải Point của symbol trong ảnh. Múi giờ file và lịch sử thông số symbol vẫn cần xác nhận.</li>
<li>Ảnh cho swap long=-468.3 points, short=0, thứ Tư nhân 3. Không đổi luật intraday 20:59 để né swap theo timestamp file;
chưa mô phỏng swap nếu dữ liệu thiếu khiến lệnh phải đi qua rollover. Không suy ra spread, commission hay slippage thực từ ảnh này.</li>
<li>Lần cập nhật chỉ xác minh lại công thức và chạy lại cấu hình đã khóa; không mở tìm kiếm mới, không chọn lại theo năm 2026.
Số liệu cũ không trở thành một mẫu ngoài mẫu mới sau khi kiểm tra lại.</li></ul>
<h2>1. Dữ liệu và thiết kế kiểm chứng</h2><ul>
<li>{audit['rows']:,} nến M1: {audit['start']} → {audit['end']}. Không null/trùng/vi phạm OHLC.
Có {audit['gaps_over_one_minute']} khoảng trống trên một phút; không nội suy. time_server bằng time_utc toàn bộ, nhưng điều đó không chứng minh timezone chính xác.</li>
<li>Train: trước 2025; validation: năm 2025; test giữ riêng: năm 2026. {len(search)} cấu hình được thử trên train/validation.
Một ứng viên/nhóm được khóa trong locked_candidates.json trước khi chạy test. Những ứng viên không qua cổng được ghi exploratory.</li>
<li>Cổng: ít nhất 200 lệnh train và 150 lệnh validation; PF cả hai >1.03. Chọn tối đa hóa min(net R/(DD R+1)) của hai mẫu.
Không chọn lại theo test. Test và các hàng xóm đã được xem sau lần chạy này; không còn là dữ liệu mù cho nghiên cứu tiếp theo.</li>
<li>Khung tín hiệu M1/M3/M5/M15, bộ lọc 0/M15/H1 (HTF phải lớn hơn khung tín hiệu).
Phiên wide: 01:00–19:59; day: 07:00–19:59 theo timestamp file. Đóng trước rollover: 20:59; giữ tối đa 120 phút.</li>
<li>SL: 1.5/2/2.5 ATR(14), TP: 1.5/2 lần khoảng SL. ATR kiểu Wilder, không tối ưu period ATR.
TMA14 λ=1, smoothing=1; Dual EMA50/58 close; channel EMA9 high/low/close; SMC swing50.</li></ul>
<h2>2. Luật giao dịch có thể tái lập</h2>
<p>Điều kiện chung BUY: EMA50 > EMA58 và EMA50 đang tăng; nến tín hiệu tăng (close > open).
SELL đối xứng. Khi có bộ lọc HTF, chiều EMA50/58 trên nến HTF <b>đã đóng</b> phải đồng thuận.
Loại 300 nến khởi động ở cả khung tín hiệu và HTF. Không dùng khung HTF đang hình thành hay HTF cũ qua khoảng trống.</p>
<ul><li><b>TMA:</b> TMA tăng; close trước > TMA trước; nến hiện tại giao vùng TMA ±0.2 ATR;
close > TMA và cách TMA không quá 0.8 ATR. Giá TMA chỉ được tính sau khi nến đóng.</li>
<li><b>Dual:</b> close trước > mép trên dải EMA50/58 trước; nến chạm/giao dải EMA ±0.2 ATR;
close lấy lại phía trên cả hai EMA, không cách mép trên quá 0.8 ATR.</li>
<li><b>Channel:</b> close trước > EMA9(high) trước; nến giao kênh EMA9(low)–EMA9(high);
close trở lại trên EMA9(high), cách không quá 0.8 ATR.</li>
<li><b>TMA + SMC:</b> cùng luật TMA, bổ sung swing bias50 = bullish được xác nhận theo chính thứ tự UpdatePivots → CheckBreak của repo.
Pivot nằm trong quá khứ nhưng chỉ được phép sử dụng sau 50 nến xác nhận. Không dùng nhãn HH/LL vẽ lùi làm thời điểm vào lệnh.</li></ul>
<h2>3. Mô hình khớp lệnh và chi phí</h2><ul>
<li>Tín hiệu sau close; vào tại open M1 kế tiếp đúng timestamp, không dời tín hiệu qua gap. Một vị thế; không martingale/pyramiding;
không vào lại trong cùng nến M1 vừa thoát.</li>
<li>BUY tại Bid open + spread + 0.03; SELL tại Bid open −0.03. BUY thoát theo Bid; SELL thoát theo Ask xấp xỉ Bid + spread của M1.
SL/TP tính từ giá khớp thực; trượt giá thoát bất lợi thêm 0.03. Commission vòng 0.07 USD/oz (tương đương 7 USD nếu lot=100 oz).</li>
<li>Spread lịch sử ×0.001, không suy Point theo số chữ số từng hàng. Mỗi phút spread được giả định cố định, không có tick xác nhận.
Bỏ lệnh nếu spread + 2×slippage + commission >30% SL. Stress cao hơn chạy lại cả quy tắc bỏ lệnh, nên số lệnh có thể thay đổi.</li>
<li>Chạm cả SL/TP trong một M1: tính SL trước. Gap qua SL khớp tại open bất lợi; gap qua TP chỉ tính tại TP.
Không có swap do đóng trong ngày theo timestamp giả định; nếu thiếu nến 20:59, có thể phải thoát tại open kế tiếp.</li>
<li>R = P&amp;L ròng / khoảng SL giá ban đầu, có thể lỗ hơn −1R do phí/gap.
PF là tổng R dương / trị tuyệt đối tổng R âm, tương ứng chuẩn hóa rủi ro, không phải lot cố định.
DD là drawdown trên equity <b>đã đóng lệnh</b>, không gồm sụt giảm thả nổi. Nếu giả định rủi ro cố định 0.25% vốn ban đầu/lệnh: 1R ≈0.25% vốn ban đầu; không phải mô phỏng broker margin hay tái đầu tư.</li></ul>
<h2>4. Kết quả ứng viên đã khóa</h2><section>{pd.DataFrame(table).to_html(index=False)}</section>
<p><img alt="Đường tích lũy R ngoài mẫu năm 2026" src="data:image/png;base64,{image_b64}"></p>
<p>CI95: bootstrap khối trượt 5 ngày giao dịch, 5.000 lần, có cả ngày 0 lệnh, seed cố định.
Khoảng này chỉ đo bất định có điều kiện của ứng viên đã chọn, <b>không hiệu chỉnh đầy đủ việc thử {len(search)} cấu hình</b>.
Bốn ứng viên cùng xem trên test nên cũng có rủi ro multiple comparisons. Không dùng xác suất bootstrap như xác suất chiến lược sẽ có lãi tương lai.</p>
<h2>5. Stress test và độ nhạy (chỉ chẩn đoán, không chọn lại)</h2><section>{''.join(cards)}</section>
<h2>6. Kết quả theo tháng</h2><section>{monthly.round(3).to_html(index=False)}</section>
<h2>7. Giới hạn và bước triển khai</h2><ol>
<li>Đã có TMA_Core.mqh và kiểm chứng toán học khi checksum khớp như phần cập nhật. Còn cần export buffer MT5
để kiểm tra môi trường runtime, indexing và dữ liệu nến tương ứng; không đánh đồng kiểm chứng C++ với chạy terminal MT5.</li>
<li>Ảnh hỗ trợ Point=0.001, contract size=100 XAU và chart Bid của symbol hiện tại. Còn cần commission,
timezone, ý nghĩa spread M1 (min/average/last), tick Ask và lịch sử thay đổi đặc tả symbol.</li>
<li>2026 chỉ là một giai đoạn ngoài mẫu, không phải nhiều lần walk-forward. Dữ liệu test đã mở; thay đổi luật sau đó cần dữ liệu tương lai mới.
Stress hàng xóm không phải bằng chứng độc lập, các chiến lược có thể tương quan cao; không cộng lợi nhuận các nhóm như một portfolio.</li>
<li>Chưa tính thanh khoản, requote, latency thực, spread tick cực trị, margin, rounding lot hoặc lỗi broker.
M1 OHLC không xác định đường đi trong nến. Không có lịch tin tức và không thử bộ lọc tin.</li>
<li>Ưu tiên demo/forward test ít nhất 8–12 tuần, ghi cả lệnh bị bỏ, đối chiếu giá khớp, rồi mới cân nhắc rủi ro nhỏ.
Không kết luận “đã tìm được lợi thế” chỉ vì một PF vượt 1.</li></ol>
<h2>8. Tái lập và tệp kết quả</h2><p><code>python -m pip install -r requirements.txt</code><br>
<code>python -m unittest -v test_research.py</code><br>
<code>python research.py --output results</code><br>
<code>python verify_results.py</code> (cần g++ hỗ trợ C++17; tệp tạm được tạo rồi xóa trong workspace)<br>
<code>python research.py --report-only --output results</code> (chỉ dựng lại báo cáo, không backtest/chọn lại)</p>
<p>audit.json: dữ liệu/giả định/checksum; search_train_validation.csv: toàn bộ phép thử; locked_candidates.json: cấu hình khóa;
finalists.json: kết quả tổng hợp; robustness.csv: stress/hàng xóm; monthly.csv và annual.csv: phân kỳ;
trades_*: nhật ký từng lệnh; test_daily_cumulative_r.csv: equity đã đóng;
tma_core_verification.json: checksum, sai số, kiểm tra prefix và chạy lại cấu hình đã khóa.</p>
<p class="muted">SMC swing logic: dựa trên mã trong repo, ghi nguồn LuxAlgo Smart Money Concepts, CC BY-NC-SA 4.0.
Phần chuyển thể SMC giữ giấy phép CC BY-NC-SA 4.0, không dùng thương mại khi chưa có quyền phù hợp.
Không sửa các indicator MQL5 gốc.</p></main></html>"""
    (output/"report.html").write_text(body, encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", default=str(ROOT/"results"))
    parser.add_argument("--report-only", action="store_true")
    args = parser.parse_args()
    out = inside_workspace(args.output)
    if args.report_only:
        audit = json.loads((out/"audit.json").read_text())
        audit.update(research_metadata())
        (out/"audit.json").write_text(json.dumps(audit, indent=2), encoding="utf-8")
        make_report(out, pd.read_csv(out/"search_train_validation.csv"),
                    json.loads((out/"finalists.json").read_text()),
                    pd.read_csv(out/"robustness.csv"), pd.read_csv(out/"monthly.csv"), audit)
    else:
        run_research(out)
