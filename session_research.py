#!/usr/bin/env python3
"""Exploratory session/hour study: fixed XAUUSD price target of 5 USD/oz.

Preserves all earlier results. 2026 has already been inspected in prior research;
its results here are temporal replication, NOT a fresh blind holdout.
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import io
import itertools
import json
from dataclasses import asdict
from html import escape

import numpy as np
import pandas as pd
from numba import njit

from research import Config, FAMILIES, Market, ROOT, SPLITS, inside_workspace

TARGET = 5.
HORIZONS = (30, 60, 120, 240)
STOPS = (3., 5., 8.)
HOLDS = (60, 120, 240)
# Neutral clock windows, not unverified London/New York timezone labels.
WINDOWS = [("all", tuple(range(24)))]
WINDOWS += [(f"h{h:02d}", (h,)) for h in range(24)]
WINDOWS += [(f"s{h:02d}-{h+4:02d}", tuple(range(h, h+4))) for h in range(0, 24, 4)]
TRADE_COLS = ["entry_i", "exit_i", "side", "entry", "exit", "pnl_price",
              "reason", "ambiguous", "swap_proxy", "holding_minutes"]
EVENT_COLS = ["entry_i", "side", "horizon", "complete", "raw_hit", "executable_hit",
              "opposite_raw_hit", "mfe", "mae", "minutes_to_raw_hit"]


def signal_configs():
    for family, tf, htf in itertools.product(FAMILIES, (1, 3, 5, 15, 30, 60), (0, 60)):
        if htf and htf <= tf:
            continue
        yield Config(family, tf, htf, "all", 1., 1.)


@njit(cache=True)
def segment_ends(ts):
    out = np.empty(len(ts), np.int64)
    end = len(ts)-1
    for i in range(len(ts)-1, -1, -1):
        if i == len(ts)-1 or ts[i+1]-ts[i] != 60:
            end = i
        out[i] = end
    return out


@njit(cache=True)
def event_study(ohlc, spread, signal, entries, segment_end, lo, hi, horizons, slip=.03):
    """Independent overlapping signals: no SL, no summed P&L, no gap interpolation.

    Horizon H uses M1 ranges i..i+H-1. Incomplete windows are explicitly censored.
    raw_hit is the user's pure Bid price move criterion. executable_hit adds the
    entry spread/slippage and correct exit quote, but not exit slip/commission.
    """
    out = np.empty((len(entries)*len(horizons), 10), np.float64)
    n = 0
    for i in entries:
        if i < lo or i >= hi:
            continue
        side = signal[i]
        raw_entry = ohlc[i, 0]
        fill = raw_entry+(spread[i] if side == 1 else 0.)+side*slip
        for horizon in horizons:
            end = min(i+horizon-1, segment_end[i], hi-1)
            complete = int(end == i+horizon-1)
            raw_hit, exec_hit, opposite_hit, first_hit = 0, 0, 0, -1
            mfe, mae = 0., 0.
            for j in range(i, end+1):
                fav = ohlc[j, 1]-raw_entry if side == 1 else raw_entry-ohlc[j, 2]
                adv = raw_entry-ohlc[j, 2] if side == 1 else ohlc[j, 1]-raw_entry
                executable = ohlc[j, 1]-fill if side == 1 else fill-(ohlc[j, 2]+spread[j])
                mfe, mae = max(mfe, fav), max(mae, adv)
                if fav >= TARGET:
                    raw_hit = 1
                    if first_hit < 0:
                        first_hit = j-i
                if adv >= TARGET:
                    opposite_hit = 1
                if executable >= TARGET:
                    exec_hit = 1
            out[n, 0], out[n, 1], out[n, 2] = i, side, horizon
            out[n, 3], out[n, 4], out[n, 5] = complete, raw_hit, exec_hit
            out[n, 6], out[n, 7], out[n, 8], out[n, 9] = opposite_hit, mfe, mae, first_hit
            n += 1
    return out[:n]


@njit(cache=True)
def execute_tp5(ohlc, spread, ts, minute_of_day, weekday, signal, entries,
                lo, hi, hour_mask, stop, hold, commission=.07, slip=.03):
    """One position; fixed TP +5 from actual fill; fixed SL in USD/oz.

    Scheduled guard: flat at first observed quote >=20:45, no entries 20:45..23:04.
    An unexpected missing minute exits at the NEXT available open, not stale close.
    If gap >30min, long swap snapshot is charged conservatively (Wed x3);
    this is only a proxy because historical swap and timestamp zone are unknown.
    """
    out = np.empty((len(entries), 10), np.float64)
    n, occupied_until = 0, lo-1
    for i in entries:
        if i < lo or i >= hi or i <= occupied_until:
            continue
        clock = minute_of_day[i]
        if not (hour_mask & (1 << (clock//60))):
            continue
        if 1245 <= clock < 1385:  # 20:45 <= clock < 23:05
            continue
        if spread[i]+2*slip+commission > .3*stop:
            continue
        side = signal[i]
        entry = ohlc[i, 0]+(spread[i] if side == 1 else 0.)+side*slip
        sl, tp = entry-side*stop, entry+side*TARGET
        exit_price, reason, ambiguous, swap = 0., 0, 0, 0.
        j = i
        while j < hi:
            add = spread[j] if side == -1 else 0.
            op, high, low, close = ohlc[j, 0]+add, ohlc[j, 1]+add, ohlc[j, 2]+add, ohlc[j, 3]+add
            gap = j > i and ts[j]-ts[j-1] != 60
            if gap and ts[j]-ts[j-1] > 1800 and side == 1:
                swap = .4683*(3 if weekday[j-1] == 2 else 1)
            if (side == 1 and op <= sl) or (side == -1 and op >= sl):
                exit_price, reason = op-side*slip, 1
                break
            if (side == 1 and op >= tp) or (side == -1 and op <= tp):
                exit_price, reason = tp-side*slip, 2
                break
            if gap:
                exit_price, reason = op-side*slip, 5
                break
            if ts[j]-ts[i] >= hold*60:
                exit_price, reason = op-side*slip, 3
                break
            if j > i and 1245 <= minute_of_day[j] < 1385:
                exit_price, reason = op-side*slip, 4
                break
            hit_sl = low <= sl if side == 1 else high >= sl
            hit_tp = high >= tp if side == 1 else low <= tp
            if hit_sl:
                exit_price, reason, ambiguous = sl-side*slip, 1, int(hit_tp)
                break
            if hit_tp:
                exit_price, reason = tp-side*slip, 2
                break
            if j == hi-1:
                exit_price, reason = close-side*slip, 6
                break
            j += 1
        pnl = side*(exit_price-entry)-commission-swap
        out[n, 0], out[n, 1], out[n, 2] = i, j, side
        out[n, 3], out[n, 4], out[n, 5] = entry, exit_price, pnl
        out[n, 6], out[n, 7], out[n, 8] = reason, ambiguous, swap
        out[n, 9] = (ts[j]-ts[i])/60.
        n += 1
        occupied_until = j
    return out[:n]


def trade_metrics(a, stop):
    p = a[:, 5] if len(a) else np.empty(0)
    eq = np.r_[0., p.cumsum()]
    loss = -p[p < 0].sum()
    return {"n": len(a), "net_price": float(p.sum()),
            "mean_price": float(p.mean()) if len(p) else 0.,
            "net_r": float(p.sum()/stop),
            "pf": float(p[p > 0].sum()/loss) if loss else (999. if len(p) else 0.),
            "max_dd_price": float((np.maximum.accumulate(eq)-eq).max()),
            "win_rate": float((p > 0).mean()) if len(p) else 0.,
            "tp_rate": float((a[:, 6] == 2).mean()) if len(a) else 0.,
            "ambiguous": int(a[:, 7].sum()) if len(a) else 0,
            "swap_proxy": float(a[:, 8].sum()) if len(a) else 0.}


def aggregate_events(frame, cfg, split, kind, labels):
    rows = []
    for label, hours in labels:
        group = frame[frame.hour.isin(hours)]
        for side_label, side_group in [("both", group), ("buy", group[group.side == 1]), ("sell", group[group.side == -1])]:
            for horizon, g in side_group.groupby("horizon"):
                complete = g[g.complete == 1]
                n = len(complete)
                rows.append({"signal": cfg.key, "family": cfg.family, "tf": cfg.tf, "htf": cfg.htf,
                             "split": split, "kind": kind, "window": label, "side": side_label,
                             "horizon": int(horizon), "n_all": len(g), "n_complete": n,
                             "n_censored": len(g)-n,
                             "raw_hit_rate": float(complete.raw_hit.mean()) if n else np.nan,
                             "executable_hit_rate": float(complete.executable_hit.mean()) if n else np.nan,
                             "opposite_raw_hit_rate": float(complete.opposite_raw_hit.mean()) if n else np.nan,
                             "directional_excess": float((complete.raw_hit-complete.opposite_raw_hit).mean()) if n else np.nan,
                             "median_mfe": float(complete.mfe.median()) if n else np.nan,
                             "median_mae": float(complete.mae.median()) if n else np.nan,
                             "median_minutes_hit": float(complete.loc[complete.raw_hit == 1, "minutes_to_raw_hit"].median()) if n else np.nan})
    return rows


def daily_bootstrap(market, trades, split, stop):
    start, end = SPLITS[split]
    dates = market.idx[(market.idx >= start) & (market.idx < end)].normalize().unique()
    daily = pd.Series(0., index=dates)
    if len(trades):
        exits = market.idx[trades[:, 1].astype(int)].normalize()
        daily = pd.Series(trades[:, 5]/stop, index=exits).groupby(level=0).sum().reindex(dates, fill_value=0.)
    a = daily.to_numpy()
    rng = np.random.default_rng(20261221)
    starts = rng.integers(0, len(a), size=(5000, (len(a)+4)//5))
    samples = a[(starts[:, :, None]+np.arange(5)) % len(a)].reshape(5000, -1)[:, :len(a)]
    totals = samples.sum(axis=1)
    return {"net_r_ci95": np.quantile(totals, [.025, .975]).tolist(),
            "prob_resampled_net_le_zero": float((totals <= 0).mean()),
            "note": "5-day block bootstrap, no multiplicity correction; not an independent holdout."}, daily


def run(output):
    output.mkdir(parents=True, exist_ok=True)
    market = Market(ROOT/"XAUUSD_M1.csv.gz")
    minute = market.hour*60+market.minute
    weekday = market.idx.day_of_week.to_numpy(np.int64)
    ends = segment_ends(market.ts)
    bounds = {s: tuple(int(market.idx.searchsorted(pd.Timestamp(v))) for v in period) for s, period in SPLITS.items()}
    configs = list(signal_configs())
    plan = {"data_sha256": market.audit["data_sha256"], "target_price_usd_per_oz": TARGET,
            "signal_configs": [asdict(c) for c in configs], "event_horizons": HORIZONS,
            "stops_usd_per_oz": STOPS, "holds_minutes": HOLDS,
            "windows": WINDOWS, "timezone": "CSV clock; timezone unverified",
            "commission_roundtrip_price": .07, "slippage_per_side": .03, "point": .001,
            "guard": "Flat first quote >=20:45, block entries20:45..23:04; unexpected gaps next-open exit",
            "selection": "train>=100, validation>=75, both PF>1.05, both positive; max min(net/(DD+1)), one/family; fallback exploratory",
            "2026_is_fresh_holdout": False,
            "event_study": "Overlapping independent signals, complete contiguous windows only in rate denominator; no SL",
            "swap": "Only unexpected gap >30m charged long0.4683 USD/oz, Wedx3; historical swap unknown"}
    (output/"plan.json").write_text(json.dumps(plan, indent=2), encoding="utf-8")
    event_rows, search_rows = [], []
    print(f"Signal configs={len(configs)}, trade configurations={len(configs)*len(WINDOWS)*len(STOPS)*len(HOLDS)}", flush=True)
    for k, cfg in enumerate(configs):
        signal, _ = market.signals(cfg)
        entries = np.flatnonzero(signal)
        for split, (lo, hi) in bounds.items():
            ev = event_study(market.ohlc, market.spread*.001, signal, entries, ends,
                             lo, hi, np.array(HORIZONS, np.int64))
            frame = pd.DataFrame(ev, columns=EVENT_COLS)
            frame["hour"] = market.hour[ev[:, 0].astype(int)]
            event_rows += aggregate_events(frame, cfg, split, "hour", WINDOWS[1:25])
            event_rows += aggregate_events(frame, cfg, split, "session", [WINDOWS[0]]+WINDOWS[25:])
        for window, hours in WINDOWS:
            mask = sum(1 << h for h in hours)
            for stop, hold in itertools.product(STOPS, HOLDS):
                row = {"signal": cfg.key, **asdict(cfg), "window": window,
                       "stop_price": stop, "hold": hold, "hour_mask": mask}
                for split in ("train", "validation"):
                    lo, hi = bounds[split]
                    trades = execute_tp5(market.ohlc, market.spread*.001, market.ts, minute, weekday,
                                         signal, entries, lo, hi, mask, stop, hold)
                    row.update({f"{split}_{a}": b for a, b in trade_metrics(trades, stop).items()})
                search_rows.append(row)
        print(f"  {k+1}/{len(configs)} {cfg.key}: {len(entries)} signals", flush=True)
    events = pd.DataFrame(event_rows)
    events.to_csv(output/"event_rates.csv.gz", index=False)
    search = pd.DataFrame(search_rows)
    search["eligible"] = ((search.train_n >= 100) & (search.validation_n >= 75) &
                          (search.train_pf > 1.05) & (search.validation_pf > 1.05) &
                          (search.train_net_price > 0) & (search.validation_net_price > 0))
    search["score"] = np.minimum(search.train_net_price/(search.train_max_dd_price+1.),
                                  search.validation_net_price/(search.validation_max_dd_price+1.))
    search.to_csv(output/"search_train_validation.csv.gz", index=False)
    winners = []
    for family in FAMILIES:
        subset = search[(search.family == family) & search.eligible]
        passed = len(subset) > 0
        if not passed:
            subset = search[(search.family == family) & (search.train_n >= 100) & (search.validation_n >= 75)]
        if len(subset):
            row = subset.sort_values(["score", "signal", "window", "stop_price", "hold"],
                                     ascending=[False, True, True, True, True]).iloc[0]
            winners.append({"family": family, "signal": row.signal, "window": row.window,
                            "stop_price": float(row.stop_price), "hold": int(row.hold),
                            "hour_mask": int(row.hour_mask), "passed_gate": passed,
                            "score": float(row.score)})
    lock = {"selection": plan["selection"], "candidates": winners,
            "test_year_is_exploratory_replication": True}
    (output/"locked_candidates.json").write_text(json.dumps(lock, indent=2), encoding="utf-8")
    print("LOCKED", json.dumps(lock), flush=True)
    final, stresses, curves, annual = [], [], {}, []
    for w in winners:
        cfg = next(c for c in configs if c.key == w["signal"])
        sig, _ = market.signals(cfg)
        entries = np.flatnonzero(sig)
        item = dict(w)
        for split, (lo, hi) in bounds.items():
            a = execute_tp5(market.ohlc, market.spread*.001, market.ts, minute, weekday,
                            sig, entries, lo, hi, w["hour_mask"], w["stop_price"], w["hold"])
            item[split] = trade_metrics(a, w["stop_price"])
            frame = pd.DataFrame(a, columns=TRADE_COLS)
            frame["entry_time"] = market.idx[a[:, 0].astype(int)]
            frame["exit_time"] = market.idx[a[:, 1].astype(int)]
            frame.to_csv(output/f"trades_{cfg.family}_{split}.csv", index=False)
            for year, group in frame.groupby(frame.exit_time.dt.year):
                annual.append({"family": cfg.family, "year": int(year),
                               **trade_metrics(group[TRADE_COLS].to_numpy(), w["stop_price"])})
            if split == "test":
                item["bootstrap"], daily = daily_bootstrap(market, a, split, w["stop_price"])
                curves[cfg.family] = daily.cumsum()
                item["buy"] = trade_metrics(a[a[:, 2] == 1], w["stop_price"])
                item["sell"] = trade_metrics(a[a[:, 2] == -1], w["stop_price"])
                item["net_without_best_5"] = float(a[:, 5].sum()-np.sort(a[:, 5])[-5:].sum())
                item["gap_exits"] = int((a[:, 6] == 5).sum())
        for split in ("validation", "test"):
            lo, hi = bounds[split]
            for label, mult, slip, com in [("base", 1., .03, .07), ("spread_x2", 2., .03, .07),
                                            ("spread_x5", 5., .03, .07), ("slippage_0.10", 1., .1, .07),
                                            ("commission_0.14", 1., .03, .14)]:
                a = execute_tp5(market.ohlc, market.spread*.001*mult, market.ts, minute, weekday,
                                sig, entries, lo, hi, w["hour_mask"], w["stop_price"], w["hold"], com, slip)
                stresses.append({"family": cfg.family, "split": split, "scenario": label,
                                 **trade_metrics(a, w["stop_price"])})
        final.append(item)
        print(f"FINAL {cfg.family} {w['window']} SL{w['stop_price']} H{w['hold']}: {item['test']}", flush=True)
    pd.DataFrame(stresses).to_csv(output/"stress.csv", index=False)
    pd.DataFrame(annual).to_csv(output/"annual.csv", index=False)
    pd.DataFrame(curves).to_csv(output/"daily_cumulative_r.csv", index_label="date")
    (output/"finalists.json").write_text(json.dumps(final, indent=2), encoding="utf-8")
    # A fixed-parameter hourly table for all years: diagnostic, never used to reselect.
    diagnostic = []
    for cfg in configs:
        sig, _ = market.signals(cfg)
        entries = np.flatnonzero(sig)
        for window, hours in WINDOWS:
            for split, (lo, hi) in bounds.items():
                a = execute_tp5(market.ohlc, market.spread*.001, market.ts, minute, weekday,
                                sig, entries, lo, hi, sum(1 << h for h in hours), 5., 120)
                diagnostic.append({"signal": cfg.key, "family": cfg.family, "tf": cfg.tf, "htf": cfg.htf,
                                   "window": window, "split": split, **trade_metrics(a, 5.)})
    pd.DataFrame(diagnostic).to_csv(output/"fixed_sl5_hold120_by_window.csv", index=False)
    verify_outputs(output)
    make_report(output)
    print("Saved", output, flush=True)


def verify_outputs(output):
    """Independent vectorized replay of every published candidate trade."""
    market = Market(ROOT/"XAUUSD_M1.csv.gz")
    configs = list(signal_configs())
    candidates = json.loads((output/"finalists.json").read_text())
    clock = market.hour*60+market.minute
    checked = []
    for candidate in candidates:
        cfg = next(c for c in configs if c.key == candidate["signal"])
        signal, _ = market.signals(cfg)
        for split, period in SPLITS.items():
            frame = pd.read_csv(output/f"trades_{cfg.family}_{split}.csv", parse_dates=["entry_time", "exit_time"])
            split_last = int(market.idx.searchsorted(pd.Timestamp(period[1])))-1
            previous = -1
            for row in frame.itertuples():
                a, b, side = int(row.entry_i), int(row.exit_i), int(row.side)
                assert previous < a <= b
                previous = b
                assert row.entry_time == market.idx[a] and row.exit_time == market.idx[b]
                assert pd.Timestamp(period[0]) <= row.entry_time <= row.exit_time < pd.Timestamp(period[1])
                assert side == signal[a]
                assert candidate["hour_mask"] & (1 << int(market.hour[a]))
                assert not 1245 <= clock[a] < 1385
                assert market.spread[a]*.001+.13 <= .3*candidate["stop_price"]
                entry = market.ohlc[a, 0]+(market.spread[a]*.001 if side == 1 else 0)+side*.03
                assert abs(entry-row.entry) < 1e-8
                sl, tp = entry-side*candidate["stop_price"], entry+side*TARGET
                quotes = market.ohlc[a:b+1].copy()
                if side == -1:
                    quotes += market.spread[a:b+1, None]*.001
                op, high, low, close = quotes.T
                gap = np.r_[False, np.diff(market.ts[a:b+1]) != 60]
                stop_open = op <= sl if side == 1 else op >= sl
                tp_open = op >= tp if side == 1 else op <= tp
                stop = low <= sl if side == 1 else high >= sl
                target = high >= tp if side == 1 else low <= tp
                timed = market.ts[a:b+1]-market.ts[a] >= candidate["hold"]*60
                cut = (clock[a:b+1] >= 1245) & (clock[a:b+1] < 1385)
                terminal = np.zeros(b-a+1, bool)
                terminal[-1] = b == split_last
                events = np.flatnonzero(stop_open | tp_open | gap | timed | cut | stop | target | terminal)
                assert len(events) and events[0] == b-a
                k, ambiguity = b-a, 0
                if stop_open[k]:
                    expected, reason = op[k]-side*.03, 1
                elif tp_open[k]:
                    expected, reason = tp-side*.03, 2
                elif gap[k]:
                    expected, reason = op[k]-side*.03, 5
                elif timed[k]:
                    expected, reason = op[k]-side*.03, 3
                elif cut[k]:
                    expected, reason = op[k]-side*.03, 4
                elif stop[k]:
                    expected, reason, ambiguity = sl-side*.03, 1, int(target[k])
                elif target[k]:
                    expected, reason = tp-side*.03, 2
                else:
                    expected, reason = close[k]-side*.03, 6
                swap = 0.
                if gap[k] and market.ts[b]-market.ts[b-1] > 1800 and side == 1:
                    swap = .4683*(3 if market.idx[b-1].day_of_week == 2 else 1)
                assert abs(row.exit-expected) < 1e-8
                assert row.reason == reason and row.ambiguous == ambiguity
                assert abs(row.swap_proxy-swap) < 1e-8
                assert abs(row.pnl_price-(side*(expected-entry)-.07-swap)) < 1e-8
            assert len(frame) == candidate[split]["n"]
            assert abs(frame.pnl_price.sum()-candidate[split]["net_price"]) < 1e-8
            checked.append({"family": cfg.family, "split": split, "trades": len(frame)})
    events = pd.read_csv(output/"event_rates.csv.gz")
    assert ((events.n_complete+events.n_censored) == events.n_all).all()
    for col in ("raw_hit_rate", "executable_hit_rate", "opposite_raw_hit_rate"):
        assert events[col].dropna().between(0, 1).all()
    np.testing.assert_allclose(events.directional_excess,
                               events.raw_hit_rate-events.opposite_raw_hit_rate,
                               rtol=0, atol=1e-12, equal_nan=True)
    keys = ["signal", "split", "side", "horizon"]
    hourly = events[events.kind == "hour"].groupby(keys)[["n_all", "n_complete"]].sum().sort_index()
    total = events[(events.kind == "session") & (events.window == "all")].set_index(keys)[["n_all", "n_complete"]].sort_index()
    pd.testing.assert_frame_equal(hourly, total, check_dtype=False)
    # Spot-check raw event mechanics independently with direct NumPy slices.
    ends = segment_ends(market.ts)
    event_spots = 0
    for cfg in configs:
        signal, _ = market.signals(cfg)
        available = np.flatnonzero(signal)
        chosen = available[np.linspace(0, len(available)-1, min(8, len(available)), dtype=int)]
        for i in chosen:
            result_rows = event_study(market.ohlc, market.spread*.001, signal, np.array([i]),
                                      ends, 0, len(market.idx), np.array(HORIZONS, np.int64))
            for r, horizon in zip(result_rows, HORIZONS):
                end = min(i+horizon-1, ends[i], len(market.idx)-1)
                op = market.ohlc[i, 0]
                high, low = market.ohlc[i:end+1, 1], market.ohlc[i:end+1, 2]
                fav = high-op if signal[i] == 1 else op-low
                adv = op-low if signal[i] == 1 else high-op
                assert r[3] == int(end == i+horizon-1)
                assert r[4] == int(np.max(fav) >= TARGET)
                assert r[6] == int(np.max(adv) >= TARGET)
                assert abs(r[7]-max(0., np.max(fav))) < 1e-9
                assert abs(r[8]-max(0., np.max(adv))) < 1e-9
                event_spots += 1
    result = {"status": "passed", "checks": checked,
              "independent_event_spot_checks": event_spots,
              "independently_replayed_trades": sum(x["trades"] for x in checked),
              "event_rate_rows_verified": len(events),
              "plan_sha256": hashlib.sha256((output/"plan.json").read_bytes()).hexdigest(),
              "limitations": "Verifies implementation, not statistical independence, MT5 runtime or broker realism."}
    (output/"verification.json").write_text(json.dumps(result, indent=2), encoding="utf-8")
    print(json.dumps(result, indent=2))


def make_report(output):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    plan = json.loads((output/"plan.json").read_text())
    final = json.loads((output/"finalists.json").read_text())
    events = pd.read_csv(output/"event_rates.csv.gz")
    search = pd.read_csv(output/"search_train_validation.csv.gz")
    stress = pd.read_csv(output/"stress.csv")
    figures = []
    # Equal-mix descriptive charts on one M15/H1 signal specification per family.
    for measure in ("raw_hit_rate", "directional_excess"):
        fig, axes = plt.subplots(2, 2, figsize=(13, 7), sharex=True, sharey=True)
        for ax, family in zip(axes.flat, FAMILIES):
            e = events[(events.family == family) & (events.tf == 15) & (events.htf == 60) &
                       (events.kind == "hour") & (events.side == "both") & (events.horizon == 120)]
            for split in SPLITS:
                g = e[e.split == split].copy()
                g["hour"] = g.window.str[1:].astype(int)
                g = g.sort_values("hour")
                # Mask sparse bins; zero is not an adequate replacement for missing data.
                y = g[measure].where(g.n_complete >= 20)*100
                ax.plot(g.hour, y, marker=".", label=split)
            ax.set(title=f"{family} M15/H1, horizon120", ylabel="percentage points" if measure == "directional_excess" else "% signals reaching +5")
            ax.grid(alpha=.2)
            ax.set_xticks(range(0, 24, 2))
        axes.flat[0].legend()
        fig.suptitle("CSV clock — "+measure+" (bins with N<20 omitted)")
        fig.tight_layout()
        b = io.BytesIO()
        fig.savefig(b, format="png", dpi=130)
        plt.close(fig)
        figures.append(base64.b64encode(b.getvalue()).decode())
    summary, details = [], []
    for f in final:
        row = {"family": f["family"], "signal": f["signal"], "window": f["window"],
               "SL USD/oz": f["stop_price"], "hold min": f["hold"], "gate": f["passed_gate"]}
        for split in SPLITS:
            for key in ("n", "tp_rate", "pf", "net_r", "max_dd_price"):
                row[f"{split}_{key}"] = round(f[split][key], 4)
        row["2026 netR CI95"] = str(np.round(f["bootstrap"]["net_r_ci95"], 2).tolist())
        summary.append(row)
        matched = events[(events.signal == f["signal"]) & (events.window == f["window"]) &
                         (events.side == "both") & (events.horizon == f["hold"])]
        details.append(f"<h3>{escape(f['family'])}: {escape(f['signal'])}, {escape(f['window'])}</h3>"
                       f"<p>BUY net={f['buy']['net_price']:.2f} USD/oz; SELL net={f['sell']['net_price']:.2f} USD/oz. "
                       f"Bỏ 5 lệnh tốt nhất: {f['net_without_best_5']:.2f} USD/oz. Gap exits: {f['gap_exits']}.</p>"
                       + matched.round(4).to_html(index=False)
                       + stress[stress.family == f["family"]].round(4).to_html(index=False))
    # Compact CSV extracts are convenient for spreadsheet users.
    overview = events[(events.window == "all") & (events.side == "both")]
    overview.to_csv(output/"timeframe_hit_summary.csv", index=False)
    focus = events[((events.tf == 15) & (events.htf == 60) & events.family.isin(["tma", "dual"])) &
                   (events.side == "both") & (events.horizon == 120)]
    focus.to_csv(output/"hourly_session_focus.csv", index=False)
    positive_ci = sum(f["bootstrap"]["net_r_ci95"][0] > 0 for f in final)
    result_note = (f"Trong {len(final)} ứng viên khóa từ train/validation, có {positive_ci} ứng viên "
                   "có CI95 netR năm2026 nằm hoàn toàn trên0. Đây vẫn không phải kiểm định độc lập sau khi thử nhiều cấu hình.")
    if positive_ci == 0:
        result_note += " <b>Chưa có bằng chứng đủ vững để gọi một giờ/phiên là có lợi thế xác nhận.</b>"
    result_note += ("<p>Với TP5 và SL8, nếu chỉ thoát TP hoặc SL, lợi nhuận ròng cơ sở là +4.90 hoặc −8.10 USD/oz; "
                    "tỷ lệ TP hòa vốn khoảng62.31%. Vì vậy tỷ lệ thắng63–64% vẫn chỉ đem lại lợi thế rất mỏng. "
                    "Với SL5, ngưỡng tương ứng khoảng51%. Thoát theo thời gian sẽ làm công thức nhị phân này không còn đủ.</p>")
    # Readable 4-hour event table. Other families/TFs/individual hours are in CSV.
    e = events[(events.tf == 15) & (events.htf == 60) & (events.kind == "session") &
               (events.side == "both") & (events.horizon == 120)]
    readable = e[["family", "window", "split", "n_complete", "n_censored", "raw_hit_rate",
                  "executable_hit_rate", "opposite_raw_hit_rate", "directional_excess"]].copy()
    html = f'''<!doctype html><html lang="vi"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>XAUUSD TP giá 5 USD — phân tích giờ và phiên</title><style>
body{{font:16px/1.6 system-ui;background:#101722;color:#dde8f4;margin:0}}main{{max-width:1400px;margin:auto;padding:30px}}
h1,h2,h3{{line-height:1.3;color:#7fe1c5}}section{{overflow:auto}}table{{border-collapse:collapse;font-size:12px;white-space:nowrap;width:100%}}
th,td{{padding:7px;border-bottom:1px solid #35475b;text-align:right}}th{{background:#243449}}img{{width:100%;background:white}}code{{color:#8ed0ff}}
.warn{{padding:18px;background:#30291e;border-left:4px solid #eabe70}}a{{color:#8ed0ff}}</style><main>
<h1>XAUUSD: giá đi thuận chiều 5 USD theo giờ/phiên</h1><p>Cập nhật 21/12/2026 • Phân tích khám phá, không phải tín hiệu giao dịch.</p>
<div class="warn"><b>2026 đã được xem ở nghiên cứu trước, không còn là mẫu test mù.</b>
Kết quả giờ/phiên mới là giả thuyết cần forward-test. Không đồng nhất tỷ lệ chạm +5 cao với lợi thế hay lợi nhuận sau SL/phí.
Timestamp CSV chưa xác nhận timezone/DST: không gọi các cửa sổ dưới đây là London/New York chính thức.</div>
<h2>Kết luận ngắn</h2><p>{result_note}</p>
<p>Tỷ lệ chạm5 tăng đáng kể từ giai đoạn2023–2024 sang2026, nhưng tỷ lệ giá đi ngược5 cũng tăng.
Không được quy toàn bộ chênh lệch theo năm cho chất lượng indicator hoặc ưu thế phiên. Xem directional_excess và số mẫu.</p>
<h2>1. Thiết kế và định nghĩa</h2><ul>
<li>TP người dùng yêu cầu: giá XAUUSD chênh thuận chiều <b>5 USD/oz</b>, không phải 5 USD tài khoản.
Lot=100 oz: chênh giá 5 tương đương 500 USD/lot hoặc 5 USD/0.01 lot, trước phí.</li>
<li><b>Event study:</b> mỗi tín hiệu được theo dõi độc lập trong 30/60/120/240 phút, không có SL; có thể chồng lấn.
BUY: Bid high ≥ Bid open vào +5; SELL: Bid low ≤ Bid open vào −5. Nến đầu vào tính từ open M1 kế tiếp nến tín hiệu đã đóng.
Cột executable_hit_rate dùng giá khớp có spread/slippage vào và Bid/Ask thoát; chưa trừ phí thoát/commission.</li>
<li>Chỉ các cửa sổ đủ M1 liên tục mới vào mẫu số tỷ lệ chạm. Cửa sổ thiếu phút, qua gap hoặc hết split được ghi censored, không nội suy và không ngầm tính thành thất bại.
Điều này có selection bias quanh maintenance; xem n_complete và n_censored.</li>
<li>opposite_raw_hit_rate = tỷ lệ giá cũng có thể đi 5 USD theo chiều ngược lại từ cùng mốc Bid.
Directional excess = tỷ lệ thuận − tỷ lệ ngược; không phải đối chứng ngẫu nhiên độc lập, nhưng giúp nhận ra tỷ lệ chạm cao chỉ do biến động lớn.</li>
<li>{len(plan['signal_configs'])} cấu hình tín hiệu: TMA, Dual EMA, EMA channel, TMA+SMC50; M1/M3/M5/M15/M30/H1;
không lọc HTF hoặc lọc H1 nếu H1 lớn hơn khung tín hiệu. Giữ nguyên định nghĩa pullback từ nghiên cứu trước.</li>
<li>24 giờ riêng, 6 nhóm 4 giờ 00–04/04–08/08–12/12–16/16–20/20–24 và cả ngày.
Các phiên 4h là cửa sổ theo clock file, không chuyển đổi timezone giả định.</li></ul>
<h2>2. Backtest thực thi TP cố định</h2><ul>
<li>TP=5 từ giá khớp; SL cố định 3/5/8 USD/oz; hold 60/120/240 phút. Một lệnh tại một thời điểm cho từng cấu hình riêng;
không cộng các cấu hình/phiên thành một portfolio. SL/TP cả hai trong M1 → SL trước. Gap stop tại open bất lợi, gap TP bị chặn tại TP.</li>
<li>Point=0.001, chart Bid, contract100 XAU theo ảnh; spread lịch sử, commission0.07 USD/oz/vòng, slippage0.03 USD/oz mỗi chiều vẫn giả định.
TP khớp có thêm trượt giá thoát bất lợi, nên lệnh TP net cơ sở xấp xỉ 4.90 USD/oz, không phải đúng 5 net.</li>
<li>Guard chung đặt trước: flat tại quote đầu tiên từ 20:45; cấm vào 20:45–23:04 theo clock file, vì maintenance lịch sử thay đổi khoảng20:57/21:57.
Cửa sổ20–24 vì vậy chỉ có phần giờ được phép. Nếu bất ngờ thiếu phút, thoát ở open kế tiếp; không thoát hồi tố trước gap.</li>
<li>Swap chỉ có proxy nếu gap bất ngờ trên30 phút: long−0.4683 USD/oz (thứ Tư×3), short0 theo ảnh hiện tại.
Chưa xác minh timezone, lịch sử swap, ngày lễ; không coi đây là mô phỏng rollover broker hoàn chỉnh.</li>
<li>Bỏ lệnh nếu spread+2×slip+commission >30% SL. Không áp dụng ATR SL. R=P&amp;L/SL cố định; DD tính trên lệnh đã đóng, chưa gồm floating DD.</li>
<li>{len(search):,} tổ hợp được xét trên train (trước2025) và validation(2025). Cổng: N≥100/75, PF cả hai>1.05, net dương cả hai.
Có {int(search.eligible.sum())} tổ hợp qua cổng; một ứng viên/nhóm theo min(net/(DD+1)). Nếu không có thì fallback ghi gate=False.
Sau khóa mới chạy đối chiếu2026 cho ứng viên; bảng event2026 vẫn chỉ mô tả.</li>
<li>Đã thử nhiều cửa sổ/SL/horizon, các mẫu tương quan. CI bootstrap khối5 ngày,5.000 lần, chưa hiệu chỉnh multiple testing.
Không kết luận lợi thế xác nhận chỉ vì PF hoặc hit rate cao; kiểm tra tính nhất quán qua năm và demo tương lai.</li></ul>
<h2>3. Tỷ lệ chạm theo giờ — cấu hình minh họa M15/H1, horizon120</h2>
<img alt="Tỷ lệ giá chạm5 theo từng giờ" src="data:image/png;base64,{figures[0]}">
<img alt="Chênh tỷ lệ thuận và ngược" src="data:image/png;base64,{figures[1]}">
<p>Không vẽ bin có dưới20 cửa sổ hoàn chỉnh. Những khoảng trống không có nghĩa tỷ lệ0%. Số liệu đầy đủ trong event_rates.csv.gz.</p>
<h2>4. Bảng phiên 4 giờ — M15/H1, horizon120</h2><section>{readable.round(4).to_html(index=False)}</section>
<h2>5. Ứng viên khóa từ train/validation, TP=5</h2><section>{pd.DataFrame(summary).to_html(index=False)}</section>
<h2>6. Kiểm tra chi phí và phân rã BUY/SELL</h2><section>{''.join(details)}</section>
<h2>7. Tệp và tái lập</h2><p><code>python -m unittest -v test_session_research.py</code><br>
<code>python session_research.py --output session_results</code></p>
<p>plan.json: phạm vi đã đặt trước; event_rates.csv.gz: tỷ lệ theo giờ/phiên, khung, chiều và năm;
search_train_validation.csv.gz: toàn bộ phép thử thực thi; locked_candidates.json: cấu hình khóa;
fixed_sl5_hold120_by_window.csv: đối chiếu giờ/phiên với cùng SL5/hold120, không được dùng để chọn lại trên2026;
hourly_session_focus.csv: bảng dễ đọc cho TMA/Dual M15/H1, horizon120; timeframe_hit_summary.csv: tổng quan các khung;
finalists.json, stress.csv, annual.csv, trades_*: kết quả và nhật ký từng lệnh;
verification.json: đối soát độc lập từng lệnh, cơ chế event và tổng số mẫu theo giờ.</p>
<p>Core TMA đã kiểm tra toán học ở vòng trước; chưa xuất buffer runtime MT5. Không sửa các indicator MQL5 gốc.
SMC adaptation từ repo/LuxAlgo CC BY-NC-SA4.0: phần chuyển thể giữ điều kiện phi thương mại/chia sẻ tương tự.</p></main></html>'''
    (output/"report.html").write_text(html, encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", default=str(ROOT/"session_results"))
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--report-only", action="store_true")
    mode.add_argument("--verify-only", action="store_true")
    args = parser.parse_args()
    output = inside_workspace(args.output)
    if args.verify_only:
        verify_outputs(output)
    elif args.report_only:
        make_report(output)
    else:
        run(output)
