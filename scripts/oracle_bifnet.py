#!/usr/bin/env python3
"""
R6 external oracle and CLI regression suite for bifnet.

Cross-checks the built Native bifnet CLI against MIT-licensed pgmpy on:
  1. All 7 standard bnlearn/classic networks:
     burglary, asia, cancer, earthquake, sachs, child, alarm
  2. 30 fixed-seed random larger discrete Bayesian networks (12-25 nodes)
     for posterior marginals (jt & ve, < 1e-10), MPE joint probability (< 1e-10),
     d-separation boolean outcomes (100%), and Markov blankets (100%).
  3. All examples/ files, exit codes (0/1/2), verify pass/tamper rejection,
     same-file protection (direct, symlink, hardlink against model & --report),
     atomic output, and SIGPIPE broken-pipe exit code 2.
"""

from __future__ import annotations

import gzip
import json
import math
import os
import random
import shutil
import subprocess
import sys
import tempfile
import warnings
from pathlib import Path

warnings.filterwarnings("ignore", category=FutureWarning)

import numpy as np
import pgmpy
from pgmpy.inference import VariableElimination
from pgmpy.readwrite import BIFReader

REPO_ROOT = Path(__file__).resolve().parent.parent


def find_bifnet_binary() -> Path:
    candidates = [
        REPO_ROOT / "_build" / "native" / "debug" / "build" / "cmd" / "main" / "main.exe",
        REPO_ROOT / "_build" / "native" / "release" / "build" / "cmd" / "main" / "main.exe",
        REPO_ROOT / "target" / "native" / "debug" / "build" / "cmd" / "main" / "main.exe",
        REPO_ROOT / "target" / "native" / "release" / "build" / "cmd" / "main" / "main.exe",
    ]
    for c in candidates:
        if c.is_file():
            return c
    raise RuntimeError(
        "bifnet native binary not found. Run `moon build --target native --deny-warn` first."
    )


def run_cli(binary: Path, args: list[str]) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [str(binary), *args],
        cwd=str(REPO_ROOT),
        capture_output=True,
        text=True,
        check=False,
    )


def pgmpy_joint_prob(model, assignment: dict[str, str]) -> float:
    log_p = 0.0
    for cpd in model.get_cpds():
        var = cpd.variable
        evidence_vars = list(cpd.variables[1:])
        state_idx = cpd.state_names[var].index(assignment[var])
        indices = [state_idx]
        for p in evidence_vars:
            indices.append(cpd.state_names[p].index(assignment[p]))
        prob = float(cpd.values[tuple(indices)])
        if prob <= 0.0:
            return 0.0
        log_p += math.log(prob)
    return math.exp(log_p)


def pgmpy_log_joint_prob(model, assignment: dict[str, str]) -> float:
    log_p = 0.0
    for cpd in model.get_cpds():
        var = cpd.variable
        evidence_vars = list(cpd.variables[1:])
        state_idx = cpd.state_names[var].index(assignment[var])
        indices = [state_idx]
        for p in evidence_vars:
            indices.append(cpd.state_names[p].index(assignment[p]))
        prob = float(cpd.values[tuple(indices)])
        if prob <= 0.0:
            return float("-inf")
        log_p += math.log(prob)
    return log_p


def format_evidence_arg(ev: dict[str, str]) -> str:
    return json.dumps(ev, sort_keys=True)


def pgmpy_exact_mpe_joint(model, evidence: dict[str, str]) -> float:
    """Compute exact global MPE joint probability max_{x ~ E} P(x) via pgmpy.

    Reduces every CPD by `evidence`, multiplies 0-variable reduced scalars directly,
    and runs pgmpy `VariableElimination.max_marginal` on each connected component of
    the remaining unobserved factor graph (preventing pgmpy from dropping 0-variable
    scalar factors when conditioning disconnects the Markov graph).
    """
    import networkx as nx
    from pgmpy.models import DiscreteMarkovNetwork

    scalar_prod = 1.0
    reduced_factors = []
    for cpd in model.get_cpds():
        fac = cpd.to_factor()
        ev_items = [(v, evidence[v]) for v in fac.variables if v in evidence]
        if ev_items:
            fac = fac.reduce(ev_items, inplace=False)
        if len(fac.variables) == 0:
            scalar_prod *= float(fac.values)
        else:
            reduced_factors.append(fac)

    if scalar_prod == 0.0:
        return 0.0
    if not reduced_factors:
        return scalar_prod

    g = nx.Graph()
    for fac in reduced_factors:
        vars_f = list(fac.variables)
        for v in vars_f:
            g.add_node(v)
        for i in range(len(vars_f)):
            for j in range(i + 1, len(vars_f)):
                g.add_edge(vars_f[i], vars_f[j])

    total = scalar_prod
    for comp_nodes in nx.connected_components(g):
        comp_set = set(comp_nodes)
        comp_facs = [f for f in reduced_factors if f.variables[0] in comp_set]
        if len(comp_set) == 1:
            # Single isolated unobserved variable: multiply all its unary factors and take max
            v = next(iter(comp_set))
            prod_vals = None
            for f in comp_facs:
                vals = np.asarray(f.values, dtype=float)
                prod_vals = vals.copy() if prod_vals is None else prod_vals * vals
            total *= float(np.max(prod_vals))
        else:
            mm = DiscreteMarkovNetwork()
            mm.add_nodes_from(comp_set)
            for f in comp_facs:
                vars_f = list(f.variables)
                for i in range(len(vars_f)):
                    for j in range(i + 1, len(vars_f)):
                        mm.add_edge(vars_f[i], vars_f[j])
                mm.add_factors(f.copy())
            rep = sorted(comp_set)[0]
            ve_mm = VariableElimination(mm)
            comp_max = float(
                ve_mm.max_marginal(variables=[rep], show_progress=False)
            )
            total *= comp_max
    return total


def check_network_against_pgmpy(
    binary: Path,
    name: str,
    bif_path: Path,
    evidence: dict[str, str],
    dsep_queries: list[tuple[list[str], list[str], list[str]]],
    mb_vars: list[str],
    tol: float = 1e-10,
) -> tuple[float, float]:
    model = BIFReader(str(bif_path)).get_model()

    # 1. validate
    val_res = run_cli(binary, ["validate", str(bif_path), "--json"])
    if val_res.returncode != 0:
        raise AssertionError(f"[{name}] validate failed ({val_res.returncode}): {val_res.stderr}")
    val_data = json.loads(val_res.stdout)
    assert val_data["valid"] is True
    assert val_data["nodes"] == len(model.nodes()), f"[{name}] node count mismatch"
    assert val_data["edges"] == len(model.edges()), f"[{name}] edge count mismatch"

    # 2. infer (jt & ve) vs pgmpy VariableElimination on the unpruned Markov model
    # (preserves raw unrenormalized CPTs like sachs/alarm where rows sum to 1 +/- 1e-7,
    #  and avoids pgmpy's full-joint blowup on 20-37 node networks).
    mm_oracle = model.to_markov_model()
    ve_oracle = VariableElimination(mm_oracle)
    unobs_vars = [v for v in model.nodes() if v not in evidence]
    pg_marginals = {}
    for var in unobs_vars:
        pg_marginals[var] = ve_oracle.query(
            variables=[var],
            evidence=evidence if evidence else None,
            show_progress=False,
        ).normalize(inplace=False)

    ev_args = ["--evidence", format_evidence_arg(evidence)] if evidence else []
    jt_res = run_cli(binary, ["infer", str(bif_path), "--method", "jt", "--json", *ev_args])
    ve_res = run_cli(binary, ["infer", str(bif_path), "--method", "ve", "--json", *ev_args])
    if jt_res.returncode != 0:
        raise AssertionError(f"[{name}] infer jt failed: {jt_res.stderr}")
    if ve_res.returncode != 0:
        raise AssertionError(f"[{name}] infer ve failed: {ve_res.stderr}")

    jt_data = json.loads(jt_res.stdout)
    ve_data = json.loads(ve_res.stdout)

    jt_map = {m["variable"]: m for m in jt_data["marginals"]}
    ve_map = {m["variable"]: m for m in ve_data["marginals"]}

    max_pg_err = 0.0
    max_jt_ve_err = abs(jt_data["evidence_prob"] - ve_data["evidence_prob"])
    assert max_jt_ve_err < 1e-12, f"[{name}] jt vs ve P(E) diff={max_jt_ve_err}"

    for var in model.nodes():
        jm = jt_map[var]
        vm = ve_map[var]
        assert jm["states"] == vm["states"]
        for s_idx, (jp, vp) in enumerate(zip(jm["probs"], vm["probs"])):
            diff_jv = abs(jp - vp)
            if diff_jv > max_jt_ve_err:
                max_jt_ve_err = diff_jv
            assert diff_jv < 1e-12, f"[{name}] jt vs ve diff on {var}[{s_idx}]: {diff_jv}"

        if var in pg_marginals:
            fac = pg_marginals[var]
            pg_states = fac.state_names[var]
            pg_vals = fac.values
            for s_idx, st in enumerate(jm["states"]):
                pg_idx = pg_states.index(st)
                err = abs(jm["probs"][s_idx] - float(pg_vals[pg_idx]))
                if err > max_pg_err:
                    max_pg_err = err
                assert err < tol, (
                    f"[{name}] marginal mismatch on {var}={st}: "
                    f"bifnet={jm['probs'][s_idx]} vs pgmpy={float(pg_vals[pg_idx])} (err={err})"
                )
        else:
            obs_state = evidence[var]
            for s_idx, st in enumerate(jm["states"]):
                expected = 1.0 if st == obs_state else 0.0
                assert abs(jm["probs"][s_idx] - expected) < 1e-12

    # 3. MPE vs pgmpy exact max-product VE joint probability
    mpe_res = run_cli(binary, ["mpe", str(bif_path), "--json", *ev_args])
    if mpe_res.returncode != 0:
        raise AssertionError(f"[{name}] mpe failed: {mpe_res.stderr}")
    mpe_data = json.loads(mpe_res.stdout)
    bif_assign = mpe_data["assignment"]
    for k, v in evidence.items():
        assert bif_assign[k] == v, f"[{name}] MPE violated evidence on {k}"
    bif_log_joint = pgmpy_log_joint_prob(model, bif_assign)
    bif_joint = math.exp(bif_log_joint)
    assert abs(mpe_data["joint_prob"] - bif_joint) < tol, (
        f"[{name}] MPE joint_prob mismatch: {mpe_data['joint_prob']} vs {bif_joint}"
    )

    pg_joint = pgmpy_exact_mpe_joint(model, evidence)
    prob_diff = abs(bif_joint - pg_joint)
    rel_diff = prob_diff / max(1e-300, pg_joint)
    assert prob_diff < tol and rel_diff < 1e-9, (
        f"[{name}] MPE optimality mismatch: bifnet={bif_joint} vs pgmpy={pg_joint} "
        f"(abs={prob_diff:.2e}, rel={rel_diff:.2e})"
    )

    # 4. d-separation queries vs pgmpy is_dconnected
    for xs, ys, zs in dsep_queries:
        args = ["dsep", str(bif_path), "--x", ",".join(xs), "--y", ",".join(ys), "--json"]
        if zs:
            args.extend(["--given", ",".join(zs)])
        ds_res = run_cli(binary, args)
        assert ds_res.returncode in (0, 1), f"[{name}] dsep bad exit {ds_res.returncode}: {ds_res.stderr}"
        ds_data = json.loads(ds_res.stdout)
        bif_indep = ds_data["independent"]
        assert ds_res.returncode == (0 if bif_indep else 1)

        # pgmpy is_dconnected is pairwise: X _|_ Y | Z iff no (x in X, y in Y) is d-connected given Z
        pg_connected = False
        for x in xs:
            for y in ys:
                if model.is_dconnected(x, y, observed=zs):
                    pg_connected = True
                    break
            if pg_connected:
                break
        pg_indep = not pg_connected
        assert bif_indep == pg_indep, (
            f"[{name}] dsep mismatch for X={xs}, Y={ys}, Z={zs}: "
            f"bifnet={bif_indep} vs pgmpy={pg_indep}"
        )

        # Independently verify dsep report via bifnet verify
        with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as tf:
            tf.write(ds_res.stdout)
            tf_path = Path(tf.name)
        try:
            ver = run_cli(binary, ["verify", str(bif_path), "--report", str(tf_path), "--json"])
            assert ver.returncode == 0, f"[{name}] verify dsep failed: {ver.stdout} {ver.stderr}"
        finally:
            tf_path.unlink(missing_ok=True)

    # 5. Markov blanket vs pgmpy get_markov_blanket
    for v in mb_vars:
        mb_res = run_cli(binary, ["dsep", str(bif_path), "--markov-blanket", v, "--json"])
        assert mb_res.returncode == 0, f"[{name}] markov-blanket failed: {mb_res.stderr}"
        mb_data = json.loads(mb_res.stdout)
        expected_mb = sorted(model.get_markov_blanket(v))
        assert mb_data["markov_blanket"] == expected_mb, (
            f"[{name}] MB({v}) mismatch: {mb_data['markov_blanket']} vs {expected_mb}"
        )

    return max_pg_err, max_jt_ve_err


def sample_consistent_evidence(
    model, rng: random.Random, count: int
) -> dict[str, str]:
    """Forward ancestral sample to guarantee strictly positive P(E) > 0."""
    # Topological sort using Kahn's algorithm on model edges
    nodes = list(model.nodes())
    in_deg = {v: len(list(model.get_parents(v))) for v in nodes}
    ready = sorted([v for v in nodes if in_deg[v] == 0])
    topo: list[str] = []
    while ready:
        u = ready.pop(0)
        topo.append(u)
        for ch in model.get_children(u):
            in_deg[ch] -= 1
            if in_deg[ch] == 0:
                ready.append(ch)
                ready.sort()

    sample: dict[str, str] = {}
    for v in topo:
        cpd = model.get_cpds(v)
        parents = list(cpd.variables[1:])
        idx = [slice(None)]
        for p in parents:
            idx.append(cpd.state_names[p].index(sample[p]))
        probs = np.asarray(cpd.values[tuple(idx)], dtype=float)
        probs = np.maximum(probs, 0.0)
        probs = probs / probs.sum()
        r = rng.random()
        cum = 0.0
        chosen = len(probs) - 1
        for i, p in enumerate(probs):
            cum += float(p)
            if r <= cum and p > 0.0:
                chosen = i
                break
        if probs[chosen] == 0.0:
            chosen = int(np.argmax(probs))
        sample[v] = cpd.state_names[v][chosen]

    chosen_vars = rng.sample(nodes, min(count, len(nodes)))
    return {v: sample[v] for v in chosen_vars}


def generate_random_large_bif(rng: random.Random, idx: int) -> str:
    """Generate a random discrete BN with 12-25 nodes, 2-3 states, bounded treewidth."""
    n = rng.randint(12, 25)
    cards = [3 if rng.random() < 0.25 else 2 for _ in range(n)]
    lines = [f"network rand_large_{idx} {{", "}"]
    for i in range(n):
        states = ", ".join(f"s{s}" for s in range(cards[i]))
        lines.append(f"variable X{i} {{")
        lines.append(f"  type discrete [ {cards[i]} ] {{ {states} }};")
        lines.append("}")

    for i in range(n):
        # Connect to parents within a bounded window [max(0, i-4) .. i-1] (max 2-3 parents)
        # so treewidth stays tractable (<= 5) for fast exact inference in both pgmpy and bifnet.
        window = list(range(max(0, i - 4), i))
        max_p = min(len(window), 2 if cards[i] == 3 else 3)
        num_p = rng.randint(0, max_p) if window else 0
        parents = sorted(rng.sample(window, num_p))
        if not parents:
            weights = [0.1 + rng.random() for _ in range(cards[i])]
            total = sum(weights)
            probs = [w / total for w in weights]
            probs[-1] = max(0.0, 1.0 - sum(probs[:-1]))
            p_str = ", ".join(f"{p:.10f}" for p in probs)
            lines.append(f"probability ( X{i} ) {{")
            lines.append(f"  table {p_str};")
            lines.append("}")
        else:
            p_list = ", ".join(f"X{p}" for p in parents)
            lines.append(f"probability ( X{i} | {p_list} ) {{")
            combos = 1
            for p in parents:
                combos *= cards[p]
            for c_idx in range(combos):
                rem = c_idx
                tuple_states = [""] * len(parents)
                for pos in range(len(parents) - 1, -1, -1):
                    card = cards[parents[pos]]
                    tuple_states[pos] = f"s{rem % card}"
                    rem //= card
                if rng.random() < 0.12:
                    win = rng.randrange(cards[i])
                    probs = [1.0 if s == win else 0.0 for s in range(cards[i])]
                else:
                    weights = [0.05 + rng.random() for _ in range(cards[i])]
                    total = sum(weights)
                    probs = [w / total for w in weights]
                    probs[-1] = max(0.0, 1.0 - sum(probs[:-1]))
                p_str = ", ".join(f"{p:.10f}" for p in probs)
                lines.append(f"  ({', '.join(tuple_states)}) {p_str};")
            lines.append("}")
    return "\n".join(lines) + "\n"


def run_standard_bnlearn_suite(binary: Path, tmp_dir: Path) -> None:
    print("== 1. Standard bnlearn / classic networks (7 models) ==")
    pgmpy_examples = Path(pgmpy.__file__).resolve().parent / "utils" / "example_models"
    rng = random.Random(2026121301)

    standard_specs = [
        ("burglary", REPO_ROOT / "examples" / "burglary.bif", False, {"J": "T", "M": "T"}),
        ("asia", pgmpy_examples / "asia.bif.gz", True, {"smoke": "yes", "dysp": "yes"}),
        ("cancer", pgmpy_examples / "cancer.bif.gz", True, {"Xray": "positive", "Dyspnoea": "True"}),
        ("earthquake", pgmpy_examples / "earthquake.bif.gz", True, {"JohnCalls": "True", "MaryCalls": "True"}),
        ("sachs", pgmpy_examples / "sachs.bif.gz", True, {"Akt": "HIGH", "Erk": "LOW"}),
        ("child", pgmpy_examples / "child.bif.gz", True, {"ChestXray": "Asy/Patch", "CO2": "High", "LowerBodyO2": "<5"}),
        ("alarm", pgmpy_examples / "alarm.bif.gz", True, {"HISTORY": "TRUE", "CVP": "HIGH", "HRBP": "HIGH", "BP": "LOW"}),
    ]

    overall_max_pg = 0.0
    overall_max_jv = 0.0
    for name, src_path, is_gz, ev in standard_specs:
        if is_gz:
            bif_path = tmp_dir / f"{name}.bif"
            with gzip.open(src_path, "rt", encoding="utf-8") as fin:
                bif_path.write_text(fin.read(), encoding="utf-8")
        else:
            bif_path = src_path

        model = BIFReader(str(bif_path)).get_model()
        nodes = sorted(model.nodes())
        # Build 4 deterministic dsep queries + 2 MB queries per network
        dsep_queries: list[tuple[list[str], list[str], list[str]]] = []
        for _ in range(4):
            x = [rng.choice(nodes)]
            y = [rng.choice(nodes)]
            z = rng.sample(nodes, rng.randint(0, min(3, len(nodes))))
            dsep_queries.append((x, y, z))
        mb_vars = rng.sample(nodes, min(2, len(nodes)))

        # Also test with empty evidence on burglary & asia
        ev_sets = [ev]
        if name in ("burglary", "asia", "child"):
            ev_sets.append({})
        for ev_case in ev_sets:
            pg_err, jv_err = check_network_against_pgmpy(
                binary, name, bif_path, ev_case, dsep_queries, mb_vars
            )
            overall_max_pg = max(overall_max_pg, pg_err)
            overall_max_jv = max(overall_max_jv, jv_err)
        print(
            f"  [PASS] {name:11s} ({len(nodes):2d} nodes, {len(model.edges()):2d} edges) "
            f"max|bifnet-pgmpy|={pg_err:.2e}, max|jt-ve|={jv_err:.2e}"
        )

    print(
        f"  Standard suite summary: 7/7 PASS, max|bifnet-pgmpy|={overall_max_pg:.2e}, "
        f"max|jt-ve|={overall_max_jv:.2e}"
    )


def run_random_large_suite(binary: Path, tmp_dir: Path) -> None:
    print("== 2. Random larger discrete BNs (30 models, 12-25 nodes) ==")
    rng = random.Random(2026121302)
    max_pg = 0.0
    max_jv = 0.0
    total_dsep = 0

    for i in range(30):
        bif_text = generate_random_large_bif(rng, i)
        bif_path = tmp_dir / f"rand_large_{i}.bif"
        bif_path.write_text(bif_text, encoding="utf-8")
        model = BIFReader(str(bif_path)).get_model()
        nodes = sorted(model.nodes())
        ev = sample_consistent_evidence(model, rng, rng.randint(1, 4))

        dsep_queries: list[tuple[list[str], list[str], list[str]]] = []
        for _ in range(3):
            x = rng.sample(nodes, rng.randint(1, 2))
            y = rng.sample(nodes, rng.randint(1, 2))
            z = rng.sample(nodes, rng.randint(0, 3))
            dsep_queries.append((x, y, z))
            total_dsep += 1
        mb_vars = [rng.choice(nodes)]

        pg_err, jv_err = check_network_against_pgmpy(
            binary, f"rand_{i}({len(nodes)}n)", bif_path, ev, dsep_queries, mb_vars
        )
        max_pg = max(max_pg, pg_err)
        max_jv = max(max_jv, jv_err)

    print(
        f"  [PASS] 30/30 random larger BNs (12-25 nodes, {total_dsep} d-sep queries): "
        f"max|bifnet-pgmpy|={max_pg:.2e}, max|jt-ve|={max_jv:.2e}"
    )


def run_cli_regressions(binary: Path, tmp_dir: Path) -> None:
    print("== 3. CLI examples, exit codes (0/1/2), verify, same-file, and SIGPIPE ==")

    # Example 1: validate burglary.bif & burglary.json & asia.bif & diamond.bif -> 0
    for ex in ["burglary.bif", "burglary.json", "asia.bif", "diamond.bif"]:
        r = run_cli(binary, ["validate", str(REPO_ROOT / "examples" / ex), "--json"])
        assert r.returncode == 0, f"validate {ex} failed: {r.stderr}"
        assert json.loads(r.stdout)["valid"] is True

    # Example 2: validate cyclic_invalid.bif -> 2
    r_cyc = run_cli(binary, ["validate", str(REPO_ROOT / "examples" / "cyclic_invalid.bif")])
    assert r_cyc.returncode == 2, f"expected exit 2 for cycle, got {r_cyc.returncode}"
    assert "cycle" in r_cyc.stderr.lower()

    # Example 3: dsep independent (0) vs d-connected (1) + markov blanket (0)
    r_ind = run_cli(binary, ["dsep", "examples/burglary.bif", "--x", "B", "--y", "E", "--json"])
    assert r_ind.returncode == 0 and json.loads(r_ind.stdout)["independent"] is True

    r_dep = run_cli(
        binary,
        ["dsep", "examples/burglary.bif", "--x", "B", "--y", "E", "--given", "J", "--json"],
    )
    assert r_dep.returncode == 1
    dep_json = json.loads(r_dep.stdout)
    assert dep_json["independent"] is False
    assert dep_json["witness"]["trail"] == "B -> A <- E"

    r_mb = run_cli(binary, ["dsep", "examples/burglary.bif", "--markov-blanket", "A", "--json"])
    assert r_mb.returncode == 0
    assert json.loads(r_mb.stdout)["markov_blanket"] == ["B", "E", "J", "M"]

    # Example 4: infer --out + verify pass (0) + tampered verify fail (1)
    inf_out = tmp_dir / "burglary_infer.json"
    r_inf = run_cli(
        binary,
        [
            "infer",
            "examples/burglary.bif",
            "--query",
            "B,E,A",
            "--evidence",
            "J=T,M=T",
            "--method",
            "jt",
            "--json",
            "--out",
            str(inf_out),
        ],
    )
    assert r_inf.returncode == 0, f"infer --out failed: {r_inf.stderr}"
    assert inf_out.is_file()
    # Ensure no stray .bifnet-* temp files left behind
    assert not list(tmp_dir.glob(".bifnet-*"))

    r_ver = run_cli(binary, ["verify", "examples/burglary.bif", "--report", str(inf_out), "--json"])
    assert r_ver.returncode == 0 and json.loads(r_ver.stdout)["passed"] is True

    # Tamper posterior probability -> verify must exit 1
    tampered = json.loads(inf_out.read_text(encoding="utf-8"))
    tampered["marginals"][0]["probs"][0] += 0.02
    tampered["marginals"][0]["probs"][1] -= 0.02
    tampered_path = tmp_dir / "tampered_infer.json"
    tampered_path.write_text(json.dumps(tampered), encoding="utf-8")
    r_bad = run_cli(binary, ["verify", "examples/burglary.bif", "--report", str(tampered_path), "--json"])
    assert r_bad.returncode == 1 and json.loads(r_bad.stdout)["passed"] is False

    # MPE --out + verify pass (0) + tampered MPE fail (1)
    mpe_out = tmp_dir / "burglary_mpe.json"
    r_mpe = run_cli(
        binary,
        ["mpe", "examples/burglary.bif", "--evidence", "J=T,M=T", "--json", "--out", str(mpe_out)],
    )
    assert r_mpe.returncode == 0
    r_mpe_ver = run_cli(binary, ["verify", "examples/burglary.bif", "--report", str(mpe_out), "--json"])
    assert r_mpe_ver.returncode == 0 and json.loads(r_mpe_ver.stdout)["passed"] is True

    tampered_mpe = json.loads(mpe_out.read_text(encoding="utf-8"))
    tampered_mpe["assignment"]["B"] = "T"
    tampered_mpe_path = tmp_dir / "tampered_mpe.json"
    tampered_mpe_path.write_text(json.dumps(tampered_mpe), encoding="utf-8")
    r_mpe_bad = run_cli(
        binary, ["verify", "examples/burglary.bif", "--report", str(tampered_mpe_path), "--json"]
    )
    assert r_mpe_bad.returncode == 1 and json.loads(r_mpe_bad.stdout)["passed"] is False

    # Impossible evidence -> exit 1 (no NaN / Infinity)
    det_path = tmp_dir / "det.bif"
    det_path.write_text(
        "network det {}\n"
        "variable X { type discrete [ 2 ] { a, b }; }\n"
        "probability ( X ) { table 0.0, 1.0; }\n",
        encoding="utf-8",
    )
    r_imp = run_cli(binary, ["infer", str(det_path), "--evidence", "X=a"])
    assert r_imp.returncode == 1
    assert "nan" not in r_imp.stdout.lower() and "inf" not in r_imp.stdout.lower()
    r_imp_mpe = run_cli(binary, ["mpe", str(det_path), "--evidence", "X=a"])
    assert r_imp_mpe.returncode == 1

    # Treewidth guardrail -> exit 1
    r_tw = run_cli(binary, ["infer", "examples/asia.bif", "--max-table-size", "4"])
    assert r_tw.returncode == 1

    # Invalid arguments / conflicting evidence / unknown state -> exit 2
    assert run_cli(binary, ["infer", "examples/burglary.bif", "--evidence", "B=T,B=F"]).returncode == 2
    assert run_cli(binary, ["infer", "examples/burglary.bif", "--evidence", "B=Maybe"]).returncode == 2
    assert run_cli(binary, ["infer", "examples/burglary.bif", "--evidence", "Ghost=T"]).returncode == 2
    assert run_cli(binary, ["infer", "examples/burglary.bif", "--method", "bogus"]).returncode == 2
    assert run_cli(binary, ["nonexistent_subcommand"]).returncode == 2

    # Same-file protection: direct path, symlink, and hardlink aliasing input model AND --report
    model_copy = tmp_dir / "model_copy.bif"
    shutil.copyfile(REPO_ROOT / "examples" / "burglary.bif", model_copy)
    orig_model_bytes = model_copy.read_bytes()

    symlink_model = tmp_dir / "model_symlink.bif"
    symlink_model.symlink_to(model_copy)
    hardlink_model = tmp_dir / "model_hardlink.bif"
    os.link(model_copy, hardlink_model)

    for alias in [model_copy, symlink_model, hardlink_model]:
        r_same = run_cli(binary, ["infer", str(model_copy), "--json", "--out", str(alias)])
        assert r_same.returncode == 2, f"expected exit 2 for same-file alias {alias}, got {r_same.returncode}"
        assert model_copy.read_bytes() == orig_model_bytes, "input model was modified!"

    # Also protect --report from --out aliasing (direct + symlink + hardlink)
    orig_report_bytes = inf_out.read_bytes()
    symlink_rep = tmp_dir / "rep_symlink.json"
    symlink_rep.symlink_to(inf_out)
    hardlink_rep = tmp_dir / "rep_hardlink.json"
    os.link(inf_out, hardlink_rep)
    for alias in [inf_out, symlink_rep, hardlink_rep]:
        r_same_rep = run_cli(
            binary,
            ["verify", str(model_copy), "--report", str(inf_out), "--json", "--out", str(alias)],
        )
        assert r_same_rep.returncode == 2, f"expected exit 2 for --report alias {alias}"
        assert inf_out.read_bytes() == orig_report_bytes, "report file was modified!"

    # SIGPIPE broken-pipe regression -> exit 2 cleanly (never exit 0 or signal -13)
    r_fd, w_fd = os.pipe()
    os.close(r_fd)
    try:
        proc = subprocess.run(
            [str(binary), "infer", "examples/burglary.bif", "--json"],
            cwd=str(REPO_ROOT),
            stdout=w_fd,
            stderr=subprocess.PIPE,
            text=True,
            check=False,
        )
    finally:
        os.close(w_fd)
    assert proc.returncode == 2, f"expected SIGPIPE exit code 2, got {proc.returncode}"

    print("  [PASS] All CLI examples, exit codes (0/1/2), verify, same-file (direct/symlink/hardlink), and SIGPIPE (exit 2)")


def main() -> int:
    binary = find_bifnet_binary()
    print(f"Using bifnet binary: {binary}")
    with tempfile.TemporaryDirectory(prefix="bifnet-oracle-") as td:
        tmp_dir = Path(td)
        run_standard_bnlearn_suite(binary, tmp_dir)
        run_random_large_suite(binary, tmp_dir)
        run_cli_regressions(binary, tmp_dir)
    print("\nALL R6 ORACLE & CLI REGRESSION CHECKS PASSED!")
    return 0


if __name__ == "__main__":
    sys.exit(main())
